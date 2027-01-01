import SwiftUI

struct LiquidGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 28
    var tintColor: Color = .cyan

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        tintColor.opacity(0.14),
                                        Color.indigo.opacity(0.08),
                                        Color.clear
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(0.45),
                                        tintColor.opacity(0.35),
                                        .white.opacity(0.08)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.2
                            )
                    }
                    .shadow(color: .black.opacity(0.28), radius: 22, x: 0, y: 12)
            }
    }
}

extension View {
    func iOS27LiquidGlass(cornerRadius: CGFloat = 28, tint: Color = .cyan) -> some View {
        modifier(LiquidGlassCardModifier(cornerRadius: cornerRadius, tintColor: tint))
    }
}
