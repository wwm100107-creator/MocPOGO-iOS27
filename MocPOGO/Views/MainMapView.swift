import SwiftUI
import MapKit
import CoreLocation

struct MainMapView: View {
    @State private var engine = LocationSimulationEngine()
    @State private var cameraPosition: MapCameraPosition = .region(
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 21.028511, longitude: 105.854444),
            span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
        )
    )
    @State private var showSearchSheet = false

    var body: some View {
        ZStack {
            // MARK: - Interactive Map Layer
            MapReader { proxy in
                Map(position: $cameraPosition) {
                    // Simulated Avatar Annotation
                    Annotation("Vị trí ảo", coordinate: engine.currentCoordinate) {
                        ZStack {
                            Circle()
                                .fill(.cyan.opacity(0.22))
                                .frame(width: 54, height: 54)

                            Image(systemName: "location.north.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(10)
                                .background(
                                    LinearGradient(
                                        colors: [.cyan, .indigo],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    in: Circle()
                                )
                                .overlay(Circle().stroke(.white, lineWidth: 2))
                                .rotationEffect(.degrees(engine.headingDegrees))
                                .shadow(color: .cyan.opacity(0.65), radius: 10)
                        }
                    }

                    // Target Pin for Teleport / Two-Spot
                    if let target = engine.targetCoordinate,
                       engine.mode == .teleport || engine.mode == .twoSpot {
                        Annotation("Đích đến", coordinate: target) {
                            VStack(spacing: 2) {
                                Image(systemName: "mappin.circle.fill")
                                    .font(.system(size: 30))
                                    .foregroundStyle(.pink, .white)
                                    .shadow(radius: 6)
                                Text("Target")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                        }
                    }

                    // Multi-Spot Numbered Waypoints
                    if engine.mode == .multiSpot {
                        ForEach(Array(engine.waypoints.enumerated()), id: \.element.id) { idx, wp in
                            Annotation(wp.name, coordinate: wp.coordinate) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(.indigo, in: Circle())
                                    .overlay(Circle().stroke(.white, lineWidth: 1.5))
                                    .shadow(radius: 4)
                            }
                        }
                    }

                    // Active Route Polyline
                    if engine.activePolylineCoordinates.count >= 2 {
                        MapPolyline(coordinates: engine.activePolylineCoordinates)
                            .stroke(
                                LinearGradient(
                                    colors: [.cyan, .indigo, .pink],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round)
                            )
                    }
                }
                .mapStyle(.standard(elevation: .realistic, emphasis: .automatic))
                .onTapGesture { screenPoint in
                    if let coordinate = proxy.convert(screenPoint, from: .local) {
                        withAnimation(.snappy) {
                            engine.handleMapTap(at: coordinate)
                        }
                    }
                }
            }
            .ignoresSafeArea()

            // MARK: - iOS 27 Liquid Glass Overlay HUD
            VStack(spacing: 12) {
                topStatusBar
                modeSelectorCapsule
                Spacer()
                bottomControlDeck
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSearchSheet) {
            SearchAndFavoritesSheet(engine: engine) { selectedCoord in
                engine.handleMapTap(at: selectedCoord)
                centerCamera(on: selectedCoord)
            }
        }
        .onAppear {
            engine.requestDeviceLocationPermission()
        }
    }

    // MARK: - Top HUD

    private var topStatusBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(engine.isSimulatingRoute || engine.joystickIntensity > 0 ? .green : .cyan)
                        .frame(width: 8, height: 8)
                    Text("MocPOGO · iOS 27 Spatial")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.cyan)
                }
                Text(
                    String(
                        format: "%.5f° N, %.5f° E",
                        engine.currentCoordinate.latitude,
                        engine.currentCoordinate.longitude
                    )
                )
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
            }

            Spacer()

            if engine.cooldownRemainingSeconds > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                    Text(formatDuration(engine.cooldownRemainingSeconds))
                }
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.orange.opacity(0.16), in: Capsule())
            }

            Button {
                showSearchSheet = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Tìm kiếm tọa độ và địa điểm")

            ShareLink(
                item: engine.currentGPXDocument(),
                preview: SharePreview("MocPOGO Route.gpx")
            ) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Xuất tệp GPX")

            Button {
                centerCamera(on: engine.currentCoordinate)
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(.cyan.opacity(0.22), in: Circle())
            }
            .accessibilityLabel("Căn giữa vị trí hiện tại")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .iOS27LiquidGlass(cornerRadius: 24)
    }

    // MARK: - Mode Switcher

    private var modeSelectorCapsule: some View {
        HStack(spacing: 6) {
            ForEach(SimulationMode.allCases) { item in
                let isSelected = engine.mode == item
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                        engine.mode = item
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.icon)
                            .font(.system(size: 13, weight: .semibold))
                        Text(item.rawValue)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [.cyan.opacity(0.85), .indigo.opacity(0.85)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                        }
                    }
                    .foregroundStyle(isSelected ? .white : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .iOS27LiquidGlass(cornerRadius: 30)
    }

    // MARK: - Bottom Control Deck

    private var bottomControlDeck: some View {
        VStack(spacing: 14) {
            speedAndTransportBar

            Divider().overlay(.white.opacity(0.12))

            switch engine.mode {
            case .teleport:
                teleportControls
            case .twoSpot, .multiSpot:
                routeControls
            case .joystick:
                JoystickControlView(
                    headingDegrees: $engine.headingDegrees,
                    intensity: $engine.joystickIntensity,
                    isLocked: $engine.isJoystickLocked
                )
            }
        }
        .padding(16)
        .iOS27LiquidGlass(cornerRadius: 30)
    }

    private var speedAndTransportBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(TransportProfile.allCases) { profile in
                    let active = engine.transportProfile == profile
                    Button {
                        engine.transportProfile = profile
                    } label: {
                        Label(profile.rawValue, systemImage: profile.icon)
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(active ? Color.cyan.opacity(0.28) : Color.white.opacity(0.08), in: Capsule())
                            .foregroundStyle(active ? .cyan : .secondary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Text(String(format: "%.1f m/s (%.0f km/h)", engine.speedMps, engine.speedMps * 3.6))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(.cyan)
            }

            HStack(spacing: 10) {
                Image(systemName: "tortoise.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Slider(value: $engine.speedMps, in: 0.5...30.0, step: 0.2)
                    .tint(.cyan)
                Image(systemName: "hare.fill")
                    .font(.caption)
                    .foregroundStyle(.cyan)
            }
        }
    }

    private var teleportControls: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let target = engine.targetCoordinate {
                    let distKm = CooldownCalculator.distanceKilometers(from: engine.currentCoordinate, to: target)
                    let cdSec = CooldownCalculator.recommendedCooldownSeconds(distanceKm: distKm)
                    Text(String(format: "Mục tiêu: %.4f, %.4f", target.latitude, target.longitude))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    Text(String(format: "Khoảng cách: %.2f km · Cooldown: %d phút", distKm, cdSec / 60))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Chạm vào bất kỳ điểm nào trên bản đồ để chọn đích Teleport")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button {
                withAnimation(.spring) {
                    engine.teleportNow()
                    centerCamera(on: engine.currentCoordinate)
                }
            } label: {
                Label("Dịch chuyển", systemImage: "bolt.horizontal.circle.fill")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(
                        LinearGradient(colors: [.cyan, .indigo], startPoint: .leading, endPoint: .trailing),
                        in: Capsule()
                    )
                    .foregroundStyle(.white)
            }
            .disabled(engine.targetCoordinate == nil)
            .opacity(engine.targetCoordinate == nil ? 0.45 : 1.0)
        }
    }

    private var routeControls: some View {
        VStack(spacing: 10) {
            HStack {
                if engine.mode == .multiSpot {
                    Text("Số điểm trạm: \(engine.waypoints.count)")
                        .font(.caption.weight(.semibold))
                } else {
                    Text(engine.targetCoordinate == nil ? "Chạm bản đồ để chọn điểm đến" : "Đã sẵn sàng lộ trình 2 điểm")
                        .font(.caption.weight(.semibold))
                }
                Spacer()
                Text(String(format: "Còn lại: %.0f m", engine.remainingDistanceMeters))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(.cyan)
            }

            ProgressView(value: engine.routeProgress)
                .tint(.cyan)

            HStack(spacing: 10) {
                Button(role: .destructive) {
                    engine.clearWaypoints()
                } label: {
                    Label("Xóa tuyến", systemImage: "trash")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.red.opacity(0.18), in: Capsule())
                }
                .buttonStyle(.plain)

                Toggle("Dao động tốc độ tự nhiên", isOn: $engine.realisticSpeedVariance)
                    .font(.caption2)
                    .toggleStyle(.button)
                    .tint(.indigo)

                Spacer()

                if engine.isSimulatingRoute {
                    Button {
                        engine.togglePauseRoute()
                    } label: {
                        Image(systemName: engine.isPaused ? "play.fill" : "pause.fill")
                            .frame(width: 38, height: 38)
                            .background(.orange.opacity(0.25), in: Circle())
                    }

                    Button {
                        engine.stopRouteSimulation()
                    } label: {
                        Image(systemName: "stop.fill")
                            .frame(width: 38, height: 38)
                            .background(.red.opacity(0.25), in: Circle())
                    }
                } else {
                    Button {
                        engine.startRouteSimulation()
                    } label: {
                        Label("Bắt đầu đi", systemImage: "play.circle.fill")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(
                                LinearGradient(colors: [.cyan, .indigo], startPoint: .leading, endPoint: .trailing),
                                in: Capsule()
                            )
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func centerCamera(on coordinate: CLLocationCoordinate2D) {
        withAnimation(.easeInOut(duration: 0.45)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
                )
            )
        }
    }

    private func formatDuration(_ totalSeconds: Int) -> String {
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
