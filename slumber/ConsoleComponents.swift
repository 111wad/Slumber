import SwiftUI

struct SlumberBackdrop: View {
    let theme: SlumberTheme
    var focusedAccentGlow: Color? = nil

    var body: some View {
        ZStack {
            theme.backgroundBase

            // Atmósfera superior izquierda
            RadialGradient(
                colors: [theme.backgroundLayerTop, .clear],
                center: .topLeading,
                startRadius: 40,
                endRadius: 720
            )

            // Bruma lateral media
            RadialGradient(
                colors: [theme.backgroundLayerMid, .clear],
                center: .trailing,
                startRadius: 30,
                endRadius: 680
            )

            // Resplandor inferior suave que acompaña a la paleta activa
            RadialGradient(
                colors: [focusedAccentGlow ?? theme.backgroundLayerBottom, .clear],
                center: .bottom,
                startRadius: 20,
                endRadius: 640
            )

            // Viñeta sutil para dar profundidad tipo pantalla de salón
            LinearGradient(
                colors: [
                    Color.black.opacity(0.18),
                    .clear,
                    Color.black.opacity(0.28),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: theme.palette)
    }
}

struct ConsoleKeycapHint: View {
    let key: String
    let label: String
    let theme: SlumberTheme
    var emphasized: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            Text(key)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(emphasized ? theme.activeBadgeForeground : theme.textPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    emphasized ? theme.activeBadgeBackground : theme.surfacePill,
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            emphasized ? Color.clear : theme.borderSubtle,
                            lineWidth: 1
                        )
                )

            Text(label)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
        }
    }
}

struct PaletteDotsPreview: View {
    let palette: SlumberPalette
    var dotSize: CGFloat = 10

    var body: some View {
        HStack(spacing: -3) {
            ForEach(palette.swatches.prefix(5)) { swatch in
                Circle()
                    .fill(swatch.color)
                    .frame(width: dotSize, height: dotSize)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.35), lineWidth: 0.8)
                    )
            }
        }
    }
}
