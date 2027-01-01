import Foundation
import CoreLocation
import MapKit
import Observation

@Observable
@MainActor
final class LocationSimulationEngine: NSObject, CLLocationManagerDelegate {
    var mode: SimulationMode = .teleport
    var transportProfile: TransportProfile = .walk {
        didSet { speedMps = transportProfile.defaultSpeedMps }
    }

    var currentCoordinate = CLLocationCoordinate2D(latitude: 21.028511, longitude: 105.854444) {
        didSet {
            if bridgeEnabled {
                pushCoordinateToBridge(currentCoordinate)
            }
        }
    }
    var targetCoordinate: CLLocationCoordinate2D?
    var waypoints: [Waypoint] = []
    var activePolylineCoordinates: [CLLocationCoordinate2D] = []

    var bridgeEnabled: Bool = UserDefaults.standard.bool(forKey: "mocpogo.bridgeEnabled") {
        didSet {
            UserDefaults.standard.set(bridgeEnabled, forKey: "mocpogo.bridgeEnabled")
            if bridgeEnabled {
                Task { await pingBridge() }
                pushCoordinateToBridge(currentCoordinate)
            }
        }
    }
    var bridgeHost: String = UserDefaults.standard.string(forKey: "mocpogo.bridgeHost") ?? "192.168.1.100:8765" {
        didSet {
            UserDefaults.standard.set(bridgeHost, forKey: "mocpogo.bridgeHost")
        }
    }
    var isBridgeReachable: Bool = false
    var bridgeStatusMessage: String = "Chưa kết nối"
    private var lastBridgePushTime: TimeInterval = 0

    var speedMps: Double = 1.8
    var realisticSpeedVariance: Bool = true
    var headingDegrees: Double = 0.0
    var joystickIntensity: Double = 0.0
    var isJoystickLocked: Bool = false

    var isSimulatingRoute: Bool = false
    var isPaused: Bool = false
    var routeProgress: Double = 0.0
    var remainingDistanceMeters: Double = 0.0

    var cooldownRemainingSeconds: Int = 0
    var lastJumpDistanceKm: Double = 0.0

    var searchQuery: String = ""
    var searchResults: [MKMapItem] = []
    var favoriteSpots: [Waypoint] = [
        Waypoint(name: "Hồ Hoàn Kiếm, Hà Nội", coordinate: .init(latitude: 21.028511, longitude: 105.854444)),
        Waypoint(name: "Bến Bạch Đằng, TP.HCM", coordinate: .init(latitude: 10.775659, longitude: 106.706639)),
        Waypoint(name: "Shibuya Crossing, Tokyo", coordinate: .init(latitude: 35.659494, longitude: 139.700556)),
        Waypoint(name: "Pier 39, San Francisco", coordinate: .init(latitude: 37.808673, longitude: -122.409821)),
        Waypoint(name: "Central Park, New York", coordinate: .init(latitude: 40.781219, longitude: -73.966513))
    ]

    private let locationManager = CLLocationManager()
    private var routeTask: Task<Void, Never>?
    private var joystickTask: Task<Void, Never>?
    private var cooldownTask: Task<Void, Never>?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        startJoystickRunLoop()
    }

    func requestDeviceLocationPermission() {
        locationManager.requestWhenInUseAuthorization()
    }

    // MARK: - Map Tap Handling

    func handleMapTap(at coordinate: CLLocationCoordinate2D) {
        switch mode {
        case .teleport, .twoSpot:
            targetCoordinate = coordinate
            if mode == .twoSpot {
                Task { await buildTwoSpotRoute(to: coordinate) }
            }
        case .multiSpot:
            let index = waypoints.count + 1
            waypoints.append(Waypoint(name: "Điểm #\(index)", coordinate: coordinate))
            rebuildMultiSpotPolyline()
        case .joystick:
            headingDegrees = currentCoordinate.bearing(to: coordinate)
        }
    }

    // MARK: - Teleport

    func teleportNow(to destination: CLLocationCoordinate2D? = nil) {
        guard let target = destination ?? targetCoordinate else { return }
        stopRouteSimulation()

        let distKm = CooldownCalculator.distanceKilometers(from: currentCoordinate, to: target)
        lastJumpDistanceKm = distKm
        let cooldown = CooldownCalculator.recommendedCooldownSeconds(distanceKm: distKm)
        if cooldown > 0 {
            startCooldown(seconds: cooldown)
        }

        headingDegrees = currentCoordinate.bearing(to: target)
        currentCoordinate = target
        targetCoordinate = target
    }

    private func startCooldown(seconds: Int) {
        cooldownTask?.cancel()
        cooldownRemainingSeconds = seconds
        cooldownTask = Task {
            while !Task.isCancelled && cooldownRemainingSeconds > 0 {
                try? await Task.sleep(for: .seconds(1))
                if !Task.isCancelled {
                    cooldownRemainingSeconds = max(0, cooldownRemainingSeconds - 1)
                }
            }
        }
    }

    // MARK: - Two-Spot & Multi-Spot Routes

    func buildTwoSpotRoute(to destination: CLLocationCoordinate2D) async {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: currentCoordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = transportProfile == .drive ? .automobile : .walking

        if let response = try? await MKDirections(request: request).calculate(),
           let route = response.routes.first {
            let count = route.polyline.pointCount
            var coords = Array(repeating: kCLLocationCoordinate2DInvalid, count: count)
            route.polyline.getCoordinates(&coords, range: NSRange(location: 0, length: count))
            activePolylineCoordinates = coords
            remainingDistanceMeters = route.distance
        } else {
            activePolylineCoordinates = [currentCoordinate, destination]
            remainingDistanceMeters = currentCoordinate.distanceMeters(to: destination)
        }
    }

    func rebuildMultiSpotPolyline() {
        guard !waypoints.isEmpty else {
            activePolylineCoordinates = []
            remainingDistanceMeters = 0
            return
        }
        let coords = [currentCoordinate] + waypoints.map(\.coordinate)
        activePolylineCoordinates = coords
        var total = 0.0
        for i in 0..<(coords.count - 1) {
            total += coords[i].distanceMeters(to: coords[i + 1])
        }
        remainingDistanceMeters = total
    }

    func clearWaypoints() {
        stopRouteSimulation()
        waypoints.removeAll()
        activePolylineCoordinates.removeAll()
        targetCoordinate = nil
        remainingDistanceMeters = 0
        routeProgress = 0
    }

    func startRouteSimulation() {
        routeTask?.cancel()
        if mode == .twoSpot, activePolylineCoordinates.isEmpty, let target = targetCoordinate {
            activePolylineCoordinates = [currentCoordinate, target]
        } else if mode == .multiSpot {
            rebuildMultiSpotPolyline()
        }

        let path = activePolylineCoordinates
        guard path.count >= 2 else { return }

        isSimulatingRoute = true
        isPaused = false
        routeProgress = 0.0

        routeTask = Task {
            let totalDistance = zip(path, path.dropFirst()).reduce(0.0) {
                $0 + $1.0.distanceMeters(to: $1.1)
            }
            guard totalDistance > 0.1 else {
                isSimulatingRoute = false
                return
            }

            var traveledTotal = 0.0
            let tickSeconds = 0.1

            for segmentIndex in 0..<(path.count - 1) {
                let start = path[segmentIndex]
                let end = path[segmentIndex + 1]
                let segmentDist = start.distanceMeters(to: end)
                guard segmentDist > 0.05 else { continue }

                var segmentTraveled = 0.0
                headingDegrees = start.bearing(to: end)

                while segmentTraveled < segmentDist && !Task.isCancelled {
                    if isPaused {
                        try? await Task.sleep(for: .milliseconds(150))
                        continue
                    }

                    let jitter = realisticSpeedVariance ? Double.random(in: 0.92...1.08) : 1.0
                    let step = speedMps * jitter * tickSeconds
                    segmentTraveled = min(segmentDist, segmentTraveled + step)
                    traveledTotal = min(totalDistance, traveledTotal + step)

                    let fraction = segmentTraveled / segmentDist
                    let lat = start.latitude + (end.latitude - start.latitude) * fraction
                    let lon = start.longitude + (end.longitude - start.longitude) * fraction
                    currentCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)

                    remainingDistanceMeters = max(0, totalDistance - traveledTotal)
                    routeProgress = min(1.0, traveledTotal / totalDistance)

                    try? await Task.sleep(for: .milliseconds(100))
                }
            }

            if !Task.isCancelled {
                isSimulatingRoute = false
                routeProgress = 1.0
                remainingDistanceMeters = 0
            }
        }
    }

    func togglePauseRoute() {
        isPaused.toggle()
    }

    func stopRouteSimulation() {
        routeTask?.cancel()
        routeTask = nil
        isSimulatingRoute = false
        isPaused = false
    }

    // MARK: - 360° Joystick Loop

    private func startJoystickRunLoop() {
        joystickTask = Task {
            let tickSeconds = 0.1
            while !Task.isCancelled {
                if mode == .joystick && joystickIntensity > 0.02 {
                    let effectiveSpeed = speedMps * joystickIntensity
                    let stepMeters = effectiveSpeed * tickSeconds
                    currentCoordinate = currentCoordinate.moved(
                        distanceMeters: stepMeters,
                        bearingDegrees: headingDegrees
                    )
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    // MARK: - Location Search & GPX

    func performSearch() async {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        if let response = try? await MKLocalSearch(request: request).start() {
            searchResults = response.mapItems
        }
    }

    func toggleFavoriteCurrentSpot(customName: String? = nil) {
        let label = customName ?? String(
            format: "Pin (%.4f, %.4f)",
            currentCoordinate.latitude,
            currentCoordinate.longitude
        )
        favoriteSpots.insert(Waypoint(name: label, coordinate: currentCoordinate), at: 0)
    }

    func currentGPXDocument() -> String {
        let coords = activePolylineCoordinates.isEmpty
            ? [currentCoordinate]
            : activePolylineCoordinates
        return GPXBuilder.exportGPX(name: "MocPOGO-iOS27-Route", coordinates: coords)
    }

    // MARK: - Windows Wi-Fi Developer Bridge

    private func normalizedBridgeBaseURL() -> String {
        let trimmed = bridgeHost.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        return "http://\(trimmed)"
    }

    func pingBridge() async {
        guard let url = URL(string: "\(normalizedBridgeBaseURL())/api/ping") else {
            isBridgeReachable = false
            bridgeStatusMessage = "Địa chỉ IP không hợp lệ"
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3.0
        do {
            let (_, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                isBridgeReachable = true
                bridgeStatusMessage = "Đã kết nối Windows Bridge (\(bridgeHost))"
            } else {
                isBridgeReachable = false
                bridgeStatusMessage = "Bridge phản hồi lỗi"
            }
        } catch {
            isBridgeReachable = false
            bridgeStatusMessage = "Không tìm thấy Bridge tại \(bridgeHost)"
        }
    }

    func pushCoordinateToBridge(_ coordinate: CLLocationCoordinate2D) {
        let now = Date().timeIntervalSince1970
        guard now - lastBridgePushTime >= 0.18 else { return }
        lastBridgePushTime = now

        guard let url = URL(string: "\(normalizedBridgeBaseURL())/api/location") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 2.5
        let payload: [String: Double] = [
            "lat": coordinate.latitude,
            "lon": coordinate.longitude
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        let request = req
        Task.detached {
            _ = try? await URLSession.shared.data(for: request)
        }
    }

    func restoreRealSystemGPS() async {
        guard let url = URL(string: "\(normalizedBridgeBaseURL())/api/clear") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 3.0
        _ = try? await URLSession.shared.data(for: req)
        bridgeStatusMessage = "Đã khôi phục GPS thật trên iPhone"
    }
}
