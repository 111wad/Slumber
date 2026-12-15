import SwiftUI

struct GamepadRadarView: View {
    let manager: GamepadManager
    let theme: SlumberTheme
    let backLabel: String
    let onBack: () -> Void

    @State private var holdBackProgress: Double = 0

    var body: some View {
        ZStack {
            SlumberBackdrop(theme: theme)

            VStack(spacing: 18) {
                headerSection

                VStack(spacing: 18) {
                    shouldersAndTriggersSection

                    HStack(spacing: 32) {
                        dpadView
                        sticksSection
                        faceButtonsView
                    }

                    systemButtonsSection

                    backPaddlesSection
                }
                .padding(24)
                .frame(maxWidth: 920)
                .background(
                    LinearGradient(
                        colors: [theme.surfaceCardTop, theme.surfaceCardBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(theme.borderSubtle, lineWidth: 1)
                )

                extrasDiscoveryBar
                    .frame(maxWidth: 920)

                eventLogSection
                    .frame(maxWidth: 920)

                Spacer(minLength: 4)

                footerBar
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 24)
        }
        .task(id: manager.state.buttonB) {
            guard manager.state.buttonB else {
                withAnimation(.easeOut(duration: 0.15)) {
                    holdBackProgress = 0
                }
                return
            }

            let totalSteps = 18
            for step in 1...totalSteps {
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled || !manager.state.buttonB {
                    holdBackProgress = 0
                    return
                }
                holdBackProgress = Double(step) / Double(totalSteps)
            }
            holdBackProgress = 0
            onBack()
        }
    }

    private var headerSection: some View {
        HStack(spacing: 16) {
            Button(action: onBack) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text(backLabel)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(theme.surfacePill, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(theme.borderSubtle, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text("Radar de mandos")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                if manager.connectedControllers.isEmpty {
                    Text("Ningún mando conectado. Enciende tu mando en modo Bluetooth o 2.4G.")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                } else {
                    ForEach(manager.connectedControllers) { controller in
                        Text("Conectado: \(controller.name) (\(controller.category))")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(theme.connectedIndicator)
                    }
                }
            }

            Spacer()

            Label("Segundo plano activo", systemImage: "antenna.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(theme.surfacePill, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(theme.borderSubtle, lineWidth: 1)
                )
        }
    }

    private var dpadView: some View {
        VStack(spacing: 6) {
            Text("Cruceta")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textSecondary)

            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("↑", active: manager.state.dpadUp)
                    Color.clear.frame(width: 44, height: 44)
                }
                GridRow {
                    buttonBadge("←", active: manager.state.dpadLeft)
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("→", active: manager.state.dpadRight)
                }
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("↓", active: manager.state.dpadDown)
                    Color.clear.frame(width: 44, height: 44)
                }
            }
        }
    }

    private var faceButtonsView: some View {
        VStack(spacing: 6) {
            Text("Botones")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textSecondary)

            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("Y", active: manager.state.buttonY)
                    Color.clear.frame(width: 44, height: 44)
                }
                GridRow {
                    buttonBadge("X", active: manager.state.buttonX)
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("B", active: manager.state.buttonB)
                }
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    buttonBadge("A", active: manager.state.buttonA)
                    Color.clear.frame(width: 44, height: 44)
                }
            }
        }
    }

    private var sticksSection: some View {
        HStack(spacing: 22) {
            stickPad(
                title: "LS / LSB",
                x: manager.state.leftX,
                y: manager.state.leftY,
                clicked: manager.state.leftStickClick
            )
            stickPad(
                title: "RS / RSB",
                x: manager.state.rightX,
                y: manager.state.rightY,
                clicked: manager.state.rightStickClick
            )
        }
    }

    private var shouldersAndTriggersSection: some View {
        HStack(spacing: 12) {
            buttonBadge("LB", active: manager.state.leftShoulder, width: 58, height: 40)
            buttonBadge("L4", active: manager.state.buttonL4, width: 54, height: 40)
            triggerBar(title: "LT", value: manager.state.leftTrigger)

            Spacer()

            triggerBar(title: "RT", value: manager.state.rightTrigger)
            buttonBadge("R4", active: manager.state.buttonR4, width: 54, height: 40)
            buttonBadge("RB", active: manager.state.rightShoulder, width: 58, height: 40)
        }
    }

    private var systemButtonsSection: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                buttonBadge("View (-)", active: manager.state.buttonOptions, width: 90, height: 38)
                buttonBadge("Square", active: manager.state.buttonShare, width: 82, height: 38)
                buttonBadge("Home", active: manager.state.buttonHome, width: 78, height: 38)
                buttonBadge("Menú (+)", active: manager.state.buttonMenu, width: 92, height: 38)
            }
            HStack(spacing: 10) {
                buttonBadge("Profile (HW)", active: manager.state.buttonProfile, width: 112, height: 34)
                buttonBadge("Star (LEDs)", active: false, width: 108, height: 34)
            }
        }
    }

    private var backPaddlesSection: some View {
        HStack(spacing: 16) {
            buttonBadge("PL (Trasero Izq)", active: manager.state.buttonPL, width: 158, height: 38)
            buttonBadge("PR (Trasero Der)", active: manager.state.buttonPR, width: 158, height: 38)
        }
    }

    private var extrasDiscoveryBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "cpu")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.accentSecondary)

            VStack(alignment: .leading, spacing: 2) {
                Text(manager.activeProfileSummary)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                if manager.detectedExtraInputs.isEmpty {
                    Text("Extras reportados por macOS: ninguno adicional en este modo (Square/L4/R4/PL/PR/Profile dependen del firmware/modo del mando).")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                } else {
                    Text("Extras detectados por macOS: \(manager.detectedExtraInputs.joined(separator: " · "))")
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(theme.textSecondary)
                }
            }

            Spacer()

            Text(manager.captureHomeButton ? "Home: Slumber" : "Home: Apple Games")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textMuted)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(theme.borderSubtle, lineWidth: 1)
        )
    }

    private var eventLogSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ÚLTIMAS PULSACIONES")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(1.3)
                .foregroundStyle(theme.textMuted)

            if manager.eventLog.isEmpty {
                Text("Pulsa cualquier botón del mando para ver eventos aquí…")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(Array(manager.eventLog.prefix(4).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(theme.borderSubtle, lineWidth: 1)
        )
    }

    private var footerBar: some View {
        HStack(spacing: 20) {
            ConsoleKeycapHint(key: "Mantén B", label: "Volver con mando", theme: theme)

            if holdBackProgress > 0 {
                ProgressView(value: holdBackProgress, total: 1.0)
                    .tint(theme.accentPrimary)
                    .frame(width: 90)
            }

            ConsoleKeycapHint(key: "Esc", label: "Volver con teclado", theme: theme)

            Spacer()

            Text("Home: modo juego macOS · Todos los botones libres")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textMuted)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 11)
        .background(theme.surfacePanel, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(theme.borderSubtle, lineWidth: 1)
        )
    }

    private func buttonBadge(
        _ label: String,
        active: Bool,
        width: CGFloat = 44,
        height: CGFloat = 44
    ) -> some View {
        Text(label)
            .font(.system(size: 12.5, weight: .bold, design: .rounded))
            .frame(width: width, height: height)
            .background(
                active ? theme.activeBadgeBackground : theme.surfacePill,
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .foregroundStyle(active ? theme.activeBadgeForeground : theme.textPrimary)
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        active ? theme.accentPrimary : theme.borderSubtle,
                        lineWidth: active ? 2 : 1
                    )
            )
            .shadow(color: active ? theme.focusGlow : .clear, radius: 10)
    }

    private func triggerBar(title: String, value: Float) -> some View {
        VStack(spacing: 5) {
            Text("\(title): \(Int(value * 100))%")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.textSecondary)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(theme.surfacePill)
                    .frame(width: 110, height: 8)

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [theme.accentSecondary, theme.accentPrimary],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(0, CGFloat(value) * 110), height: 8)
            }
        }
    }

    private func stickPad(title: String, x: Float, y: Float, clicked: Bool) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textSecondary)

            ZStack {
                Circle()
                    .fill(theme.surfacePanel)
                    .frame(width: 88, height: 88)

                Circle()
                    .stroke(
                        clicked ? theme.accentPrimary : theme.borderElevated,
                        lineWidth: clicked ? 3 : 1.5
                    )
                    .frame(width: 88, height: 88)

                Circle()
                    .fill(theme.activeBadgeBackground)
                    .frame(width: 16, height: 16)
                    .shadow(color: theme.focusGlow, radius: 8)
                    .offset(x: CGFloat(x) * 32, y: CGFloat(-y) * 32)
            }

            Text(String(format: "X: %.2f  Y: %.2f", x, y))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.textMuted)
        }
    }
}
