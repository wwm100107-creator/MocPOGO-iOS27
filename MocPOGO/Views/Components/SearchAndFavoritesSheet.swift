import SwiftUI
import MapKit
import CoreLocation

struct SearchAndFavoritesSheet: View {
    @Bindable var engine: LocationSimulationEngine
    var onSelectCoordinate: (CLLocationCoordinate2D) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var manualLat: String = ""
    @State private var manualLon: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Cầu nối GPS Toàn hệ thống (Wi-Fi Bridge)") {
                    Toggle("Đồng bộ GPS toàn iPhone", isOn: $engine.bridgeEnabled)
                        .tint(.cyan)

                    HStack(spacing: 8) {
                        Image(systemName: "network")
                            .foregroundStyle(.cyan)
                        TextField("IP Windows (VD: 192.168.1.10:8765)", text: $engine.bridgeHost)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Kiểm tra") {
                            Task { await engine.pingBridge() }
                        }
                        .buttonStyle(.bordered)
                        .tint(.cyan)
                    }

                    HStack {
                        Circle()
                            .fill(engine.isBridgeReachable ? .green : .orange)
                            .frame(width: 8, height: 8)
                        Text(engine.bridgeStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Khôi phục GPS thật") {
                            Task { await engine.restoreRealSystemGPS() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                    }
                }

                Section("Nhập tọa độ trực tiếp (Lat, Lon)") {
                    HStack(spacing: 10) {
                        TextField("Latitude (VD: 21.0285)", text: $manualLat)
                            .keyboardType(.numbersAndPunctuation)
                        TextField("Longitude (VD: 105.8544)", text: $manualLon)
                            .keyboardType(.numbersAndPunctuation)
                        Button("Đến") {
                            if let lat = Double(manualLat),
                               let lon = Double(manualLon),
                               (-90...90).contains(lat),
                               (-180...180).contains(lon) {
                                let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
                                onSelectCoordinate(coord)
                                dismiss()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                    }
                }

                Section("Tìm kiếm địa điểm") {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                        TextField("Tìm thành phố, công viên, tọa độ...", text: $engine.searchQuery)
                            .onSubmit {
                                Task { await engine.performSearch() }
                            }
                        if !engine.searchQuery.isEmpty {
                            Button {
                                engine.searchQuery = ""
                                engine.searchResults = []
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    ForEach(engine.searchResults, id: \.self) { item in
                        Button {
                            let coord = item.placemark.coordinate
                            onSelectCoordinate(coord)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name ?? "Địa điểm")
                                    .font(.subheadline.weight(.semibold))
                                Text(item.placemark.title ?? "")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Hotspots & Địa điểm đã lưu") {
                    ForEach(engine.favoriteSpots) { spot in
                        Button {
                            onSelectCoordinate(spot.coordinate)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(spot.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(String(format: "%.5f, %.5f", spot.latitude, spot.longitude))
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "location.north.circle.fill")
                                    .foregroundStyle(.cyan)
                                    .font(.title3)
                            }
                        }
                    }
                    .onDelete { offsets in
                        engine.favoriteSpots.remove(atOffsets: offsets)
                    }
                }
            }
            .navigationTitle("Địa điểm & Tọa độ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Lưu vị trí hiện tại") {
                        engine.toggleFavoriteCurrentSpot()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(.ultraThinMaterial)
    }
}
