import SwiftUI

struct JoystickControlView: View {
    @Binding var headingDegrees: Double
    @Binding var intensity: Double
    @Binding var isLocked: Bool

    @State private var knobOffset: CGSize = .zero
    private let outerRadius: CGFloat = 68
    private let knobRadius: CGFloat = 24

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: outerRadius * 2, height: outerRadius * 2)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                AngularGradient(
                                    colors: [.cyan, .indigo, .mint, .cyan],
                                    center: .center
                                ),
                                lineWidth: 2.2
                            )
                    }

                // Cardinal labels
                Group {
                    Text("N").offset(y: -outerRadius + 11)
                    Text("S").offset(y: outerRadius - 11)
                    Text("E").offset(x: outerRadius - 11)
                    Text("W").offset(x: -outerRadius + 11)
                }
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)

                // Crosshair rings
                Circle()
                    .stroke(.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .frame(width: outerRadius, height: outerRadius)

                // Draggable thumbstick
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.cyan, .blue.opacity(0.85)],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: knobRadius * 1.4
                        )
                    )
                    .frame(width: knobRadius * 2, height: knobRadius * 2)
                    .overlay {
                        Image(systemName: isLocked ? "lock.fill" : "location.north.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .rotationEffect(.degrees(headingDegrees))
                    }
                    .shadow(color: .cyan.opacity(0.55), radius: 10)
                    .offset(knobOffset)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                updateVector(translation: value.translation)
                            }
                            .onEnded { _ in
                                guard !isLocked else { return }
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                                    knobOffset = .zero
                                    intensity = 0
                                }
                            }
                    )
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Joystick 360 độ")
            .accessibilityValue("Hướng \(Int(headingDegrees)) độ, cường độ \(Int(intensity * 100)) phần trăm")

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("\(Int(headingDegrees))°", systemImage: "safari.fill")
                        .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                        .foregroundStyle(.cyan)
                    Spacer()
                    Text("\(Int(intensity * 100))%")
                        .font(.system(.caption, design: .monospaced, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.cyan.opacity(0.18), in: Capsule())
                }

                Toggle(isOn: $isLocked) {
                    Label("Khóa hướng tự đi", systemImage: "lock.rotation")
                        .font(.footnote.weight(.medium))
                }
                .toggleStyle(.switch)
                .tint(.cyan)
                .onChange(of: isLocked) { _, newValue in
                    if !newValue {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                            knobOffset = .zero
                            intensity = 0
                        }
                    } else if intensity < 0.15 {
                        intensity = 0.85
                    }
                }

                HStack(spacing: 8) {
                    ForEach([("Bắc", 0.0), ("Đông", 90.0), ("Nam", 180.0), ("Tây", 270.0)], id: \.0) { item in
                        Button(item.0) {
                            headingDegrees = item.1
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.1), in: Capsule())
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func updateVector(translation: CGSize) {
        let maxTravel = outerRadius - knobRadius + 4
        let dx = translation.width
        let dy = translation.height
        let distance = hypot(dx, dy)
        let clampedDist = min(distance, maxTravel)

        let angleRad = atan2(dx, -dy) // 0° = North (+Y up on screen is -dy)
        let normalizedDeg = (angleRad * 180.0 / .pi + 360.0).truncatingRemainder(dividingBy: 360.0)

        if distance > 0 {
            let scale = clampedDist / distance
            knobOffset = CGSize(width: dx * scale, height: dy * scale)
        } else {
            knobOffset = .zero
        }

        headingDegrees = normalizedDeg
        intensity = min(1.0, clampedDist / maxTravel)
    }
}
