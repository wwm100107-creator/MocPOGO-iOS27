import Foundation
import CoreLocation

enum SimulationMode: String, CaseIterable, Identifiable {
    case teleport = "Teleport"
    case twoSpot = "Two-Spot"
    case multiSpot = "Multi-Spot"
    case joystick = "Joystick"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .teleport: "location.fill.viewfinder"
        case .twoSpot: "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .multiSpot: "map.fill"
        case .joystick: "gamecontroller.fill"
        }
    }
}

enum TransportProfile: String, CaseIterable, Identifiable {
    case walk = "Đi bộ"
    case cycle = "Xe đạp"
    case drive = "Lái xe"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .walk: "figure.walk"
        case .cycle: "bicycle"
        case .drive: "car.fill"
        }
    }

    var defaultSpeedMps: Double {
        switch self {
        case .walk: 1.8
        case .cycle: 5.5
        case .drive: 16.5
        }
    }
}

struct Waypoint: Identifiable, Equatable, Codable {
    let id: UUID
    var name: String
    var latitude: Double
    var longitude: Double
    var createdAt: Date

    var coordinate: CLLocationCoordinate2D {
        get { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
        set {
            latitude = newValue.latitude
            longitude = newValue.longitude
        }
    }

    init(
        id: UUID = UUID(),
        name: String,
        coordinate: CLLocationCoordinate2D,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.createdAt = createdAt
    }
}

enum CooldownCalculator {
    static func distanceKilometers(
        from a: CLLocationCoordinate2D,
        to b: CLLocationCoordinate2D
    ) -> Double {
        let locA = CLLocation(latitude: a.latitude, longitude: a.longitude)
        let locB = CLLocation(latitude: b.latitude, longitude: b.longitude)
        return locA.distance(from: locB) / 1000.0
    }

    /// Standard MocPOGO cooldown table (in seconds) based on jump distance in km.
    static func recommendedCooldownSeconds(distanceKm: Double) -> Int {
        let table: [(maxKm: Double, minutes: Int)] = [
            (1, 1), (5, 2), (10, 6), (25, 11), (50, 18),
            (100, 30), (250, 45), (500, 60), (750, 78),
            (1000, 90), (1500, 120)
        ]
        if distanceKm < 0.5 { return 0 }
        for row in table where distanceKm <= row.maxKm {
            return row.minutes * 60
        }
        return 120 * 60
    }
}

enum GPXBuilder {
    static func exportGPX(name: String, coordinates: [CLLocationCoordinate2D]) -> String {
        let points = coordinates.map {
            String(format: "    <wpt lat=\"%.6f\" lon=\"%.6f\"/>", $0.latitude, $0.longitude)
        }.joined(separator: "\n")

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="MocPOGO-iOS27">
          <metadata><name>\(name)</name></metadata>
        \(points)
        </gpx>
        """
    }
}

extension CLLocationCoordinate2D: @retroactive Equatable {
    public static func == (lhs: Self, rhs: Self) -> Bool {
        abs(lhs.latitude - rhs.latitude) < 1e-7 &&
        abs(lhs.longitude - rhs.longitude) < 1e-7
    }

    func moved(distanceMeters: Double, bearingDegrees: Double) -> CLLocationCoordinate2D {
        let earthRadius = 6_378_137.0
        let angularDistance = distanceMeters / earthRadius
        let bearingRad = bearingDegrees * .pi / 180.0
        let lat1 = latitude * .pi / 180.0
        let lon1 = longitude * .pi / 180.0

        let sinLat2 = sin(lat1) * cos(angularDistance) +
            cos(lat1) * sin(angularDistance) * cos(bearingRad)
        let lat2 = asin(max(-1.0, min(1.0, sinLat2)))

        let y = sin(bearingRad) * sin(angularDistance) * cos(lat1)
        let x = cos(angularDistance) - sin(lat1) * sin(lat2)
        let lon2 = lon1 + atan2(y, x)

        return CLLocationCoordinate2D(
            latitude: lat2 * 180.0 / .pi,
            longitude: lon2 * 180.0 / .pi
        )
    }

    func bearing(to destination: CLLocationCoordinate2D) -> Double {
        let lat1 = latitude * .pi / 180.0
        let lon1 = longitude * .pi / 180.0
        let lat2 = destination.latitude * .pi / 180.0
        let lon2 = destination.longitude * .pi / 180.0
        let dLon = lon2 - lon1

        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let radians = atan2(y, x)
        return (radians * 180.0 / .pi + 360.0).truncatingRemainder(dividingBy: 360.0)
    }

    func distanceMeters(to other: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
    }
}
