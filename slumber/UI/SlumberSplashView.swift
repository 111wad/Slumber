import SwiftUI

/// Short 60/120 Hz launch splash using Slumber's official AppIcon artwork.
/// Automatically respects Reduce Motion and can be skipped immediately with any click or gamepad press.
struct SlumberSplashView: View {
    let theme: SlumberTheme
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var logoAppeared = false
    @State private var textAppeared = false
    @State private var sheenOffset: CGFloat = -150
    @State private var didFinish = false

    var body: some View {
        let iconShape = RoundedRectangle(cornerRadius: 29, style: .continuous)

        ZStack {
            theme.backgroundBase
                .ignoresSafeArea(.all, edges: .all)

            RadialGradient(
                colors: [
                    theme.accentPrimary.opacity(logoAppeared ? (theme.isLight ? 0.22 : 0.24) : 0.04),
                    Color(hex: 0xE5A32E, opacity: logoAppeared ? 0.12 : 0.0),
                    .clear,
                ],
                center: .center,
                startRadius: 16,
                endRadius: 380
            )
            .ignoresSafeArea(.all, edges: .all)

            VStack(spacing: 18) {
                ZStack {
                    Image("SlumberLogo")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 124, height: 124)
                        .clipShape(iconShape)
                        .overlay {
                            if !reduceMotion {
                                LinearGradient(
                                    colors: [
                                        .clear,
                                        Color.white.opacity(0.28),
                                        Color(hex: 0xFFE7A3, opacity: 0.20),
                                        .clear,
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                                .frame(width: 74, height: 180)
                                .rotationEffect(.degrees(22))
                                .offset(x: sheenOffset)
                                .blendMode(.screen)
                                .clipShape(iconShape)
                            }
                        }
                        .overlay(
                            iconShape.strokeBorder(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(theme.isLight ? 0.65 : 0.34),
                                        theme.accentPrimary.opacity(0.45),
                                        Color.white.opacity(0.08),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.25
                            )
                        )
                        .shadow(
                            color: Color.black.opacity(theme.isLight ? 0.18 : 0.55),
                            radius: 24,
                            y: 12
                        )
                }
                .scaleEffect(reduceMotion ? 1.0 : (logoAppeared ? 1.0 : 0.85))
                .opacity(logoAppeared ? 1.0 : 0.0)

                VStack(spacing: 5) {
                    Text("Slumber")
                        .font(theme.titleFont(size: 30, weight: .semibold))
                        .tracking(theme.titleDesign == .serif ? 0.0 : -0.6)
                        .foregroundStyle(theme.textPrimary)

                    Text(tr("Console Media Hub", "Media Hub de consola"))
                        .font(.system(size: 13, weight: .medium, design: .default))
                        .tracking(0.3)
                        .foregroundStyle(theme.textSecondary)
                }
                .opacity(textAppeared ? 1.0 : 0.0)
                .offset(y: reduceMotion ? 0 : (textAppeared ? 0 : 7))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            completeNow()
        }
        .task {
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.18)) {
                    logoAppeared = true
                    textAppeared = true
                }
                try? await Task.sleep(for: .milliseconds(360))
                completeNow()
                return
            }

            withAnimation(.spring(response: 0.44, dampingFraction: 0.78)) {
                logoAppeared = true
            }
            withAnimation(.easeOut(duration: 0.34).delay(0.10)) {
                textAppeared = true
            }
            withAnimation(.easeInOut(duration: 0.58).delay(0.12)) {
                sheenOffset = 155
            }

            try? await Task.sleep(for: .milliseconds(860))
            guard !Task.isCancelled else { return }
            completeNow()
        }
    }

    private func completeNow() {
        guard !didFinish else { return }
        didFinish = true
        onFinish()
    }
}
