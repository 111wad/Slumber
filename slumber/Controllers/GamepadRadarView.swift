import SwiftUI

struct GamepadRadarView: View {
    let manager: GamepadManager
    let profileStore: ControllerProfileStore
    let theme: SlumberTheme
    let backLabel: String
    let onBack: () -> Void

    @State private var cameraPreset: Gamepad3DCameraPreset = .autoFocus
    @State private var autoFocusLabel: String?
    @Environment(\.slumberTopSafeInset) private var topSafeInset

    var body: some View {
        ZStack {
            // Fills the window. The backdrop is in `ContentView`.
            Color.clear

            VStack(spacing: 16) {
                headerSection

                // Main interactive 3D controller viewer
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [theme.surfaceCardTop, theme.surfaceCardBottom],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .strokeBorder(theme.borderSubtle, lineWidth: 1)
                        )

                    Gamepad3DLiveView(
                        manager: manager,
                        theme: theme,
                        cameraPreset: cameraPreset,
                        subject: Gamepad3DSubject(
                            model: manager.activeController?.identity.model,
                            buttons: manager.activeController?.identity.buttons ?? []
                        ),
                        onAutoFocusLabelChanged: { label in
                            withAnimation(.easeOut(duration: 0.18)) {
                                autoFocusLabel = label
                            }
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))

                    // Floating badge at the upper left showing which button is in focus
                    VStack {
                        HStack {
                            if let autoFocusLabel {
                                HStack(spacing: 7) {
                                    Image(systemName: "scope")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(theme.activeBadgeForeground)
                                    Text(autoFocusLabel)
                                        .font(.system(size: 12.5, weight: .bold, design: .default))
                                        .foregroundStyle(theme.activeBadgeForeground)
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .background(theme.activeBadgeBackground, in: Capsule())
                                .shadow(color: theme.focusGlow, radius: 10, y: 3)
                                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                            }
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(16)

                    // 3D camera angle selector
                    HStack(spacing: 8) {
                        ForEach(Gamepad3DCameraPreset.allCases) { preset in
                            let selected = cameraPreset == preset
                            Button {
                                cameraPreset = preset
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: preset.systemImage)
                                        .font(.system(size: 11.5, weight: .bold))
                                    Text(preset.label)
                                        .font(.system(size: 11.5, weight: .bold, design: .default))
                                }
                                .foregroundStyle(selected ? theme.activeBadgeForeground : theme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    selected ? theme.activeBadgeBackground : theme.backgroundBase.opacity(0.75),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(selected ? Color.clear : theme.borderSubtle, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)

                    VStack {
                        Spacer()
                        RadarTelemetryRow(manager: manager, theme: theme)
                            .padding(16)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 340, maxHeight: .infinity)

                // Active profile + diagnostics + latest button presses
                HStack(spacing: 16) {
                    profileTelemetryCard
                    RadarEventLog(manager: manager, theme: theme)
                }
                .frame(height: 118)

                footerBar
            }
            .padding(.horizontal, 44)
            .padding(.top, max(22, topSafeInset + 8))
            .padding(.bottom, 22)
        }
        .background {
            RadarShoulderShortcut(manager: manager) { cameraPreset = cameraPreset.next }
        }
    }

    private var headerSection: some View {
        HStack(spacing: 16) {
            Button(action: onBack) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text(backLabel)
                        .font(.system(size: 14, weight: .semibold, design: .default))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(theme.surfacePill, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(tr("3D Controller Viewer", "Visor 3D de Mandos"))
                    .font(.system(size: 26, weight: .bold, design: .default))
                    .foregroundStyle(theme.textPrimary)

                if let controller = manager.activeController {
                    let count = controller.identity.buttons.count
                    Text(tr("Connected: \(controller.name) · \(count) buttons detected", "Conectado: \(controller.name) · \(count) botones detectados"))
                        .font(.system(size: 13, weight: .semibold, design: .default))
                        .foregroundStyle(theme.connectedIndicator)
                } else {
                    Text(tr("No controller connected · Turn on your controller via Bluetooth or 2.4G", "Ningún mando conectado · Enciende tu mando en Bluetooth o 2.4G"))
                        .font(.system(size: 13, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                }
            }

            Spacer()

            if let battery = manager.activeController?.battery {
                HStack(spacing: 6) {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(
                            battery.isLow
                                ? theme.disconnectedIndicator
                                : (battery.isCharging ? theme.connectedIndicator : theme.accentPrimary)
                        )
                    Text("\(battery.percentage)%")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.textPrimary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.surfacePill, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
            }

            Label(tr("Background active", "Segundo plano activo"), systemImage: "antenna.radiowaves.left.and.right")
                .font(.system(size: 12, weight: .semibold, design: .default))
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(theme.surfacePill, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
        }
    }

    private var profileTelemetryCard: some View {
        let profile = profileStore.activeProfile
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(tr("ACTIVE CONTROLLER PROFILE", "PERFIL ACTIVO DEL MANDO"))
                    .font(.system(size: 10.5, weight: .bold, design: .default))
                    .tracking(1.2)
                    .foregroundStyle(theme.textMuted)
                Spacer()
                Text(profile.displayName)
                    .font(.system(size: 12, weight: .bold, design: .default))
                    .foregroundStyle(theme.accentPrimary)
            }

            HStack(spacing: 12) {
                Text(tr("Deadzone: \(profile.deadzone.displayName)", "Zona muerta: \(profile.deadzone.displayName)"))
                    .font(.system(size: 12, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                Text("·")
                    .foregroundStyle(theme.textMuted)
                Text(tr("Pointer: \(profile.rescueCursorSpeed.displayName)", "Puntero: \(profile.rescueCursorSpeed.displayName)"))
                    .font(.system(size: 12, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
            }

            Text(profile.notes)
                .font(.system(size: 11.5, weight: .medium, design: .default))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(2)

            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.borderSubtle, lineWidth: 1)
        )
    }

    private var footerBar: some View {
        HStack(spacing: 18) {
            RadarHoldToGoBack(manager: manager, theme: theme, onBack: onBack)
            ConsoleKeycapHint([.button(.lb), .text("+"), .button(.rb)], label: tr("Change 3D angle", "Cambiar ángulo 3D"), theme: theme)
            ConsoleKeycapHint(key: "Esc", label: tr("Back with keyboard", "Volver con teclado"), theme: theme)

            Spacer()

            Text(tr("Press any button for auto mini-zoom · Controller settings on previous screen", "Pulsa cualquier botón para hacer mini zoom automático · Ajustes del mando en la pantalla anterior"))
                .font(.system(size: 12, weight: .medium, design: .default))
                .foregroundStyle(theme.textMuted)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(theme.surfacePanel, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }
}

// The parts that follow the controller read its state on their own: it changes with every stick movement, and the whole screen would be
// redrawn with it.

/// Both shoulder buttons change the angle.
private struct RadarShoulderShortcut: View {
    let manager: GamepadManager
    let action: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: manager.state.leftShoulder && manager.state.rightShoulder) { _, bothPressed in
                if bothPressed { action() }
            }
    }
}

/// Holding the back button leaves the viewer: a short press only shows it on the controller.
private struct RadarHoldToGoBack: View {
    let manager: GamepadManager
    let theme: SlumberTheme
    let onBack: () -> Void

    @State private var progress: Double = 0

    var body: some View {
        HStack(spacing: 18) {
            ConsoleKeycapHint([.text(tr("Hold", "Mantén")), .button(.b)], label: tr("Back with controller", "Volver con mando"), theme: theme)

            if progress > 0 {
                ProgressView(value: progress, total: 1.0)
                    .tint(theme.accentPrimary)
                    .frame(width: 90)
            }
        }
        .task(id: manager.state.buttonB) {
            guard manager.state.buttonB else {
                withAnimation(.easeOut(duration: 0.15)) {
                    progress = 0
                }
                return
            }

            let totalSteps = 18
            for step in 1...totalSteps {
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled || !manager.state.buttonB {
                    progress = 0
                    return
                }
                progress = Double(step) / Double(totalSteps)
            }
            progress = 0
            onBack()
        }
    }
}

private struct RadarEventLog: View {
    let manager: GamepadManager
    let theme: SlumberTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tr("LIVE INPUT LOG", "ÚLTIMAS PULSACIONES EN VIVO"))
                .font(.system(size: 10.5, weight: .bold, design: .default))
                .tracking(1.2)
                .foregroundStyle(theme.textMuted)

            if manager.eventLog.isEmpty {
                Text(tr("Press any button, move sticks, or pull triggers to animate the 3D controller…", "Pulsa cualquier botón, mueve sticks o aprieta gatillos para animar el mando 3D…"))
                    .font(.system(size: 12.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
            } else {
                ForEach(Array(manager.eventLog.prefix(3).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(theme.borderSubtle, lineWidth: 1)
        )
    }
}

/// Sticks, triggers and extra buttons, under the 3D controller.
private struct RadarTelemetryRow: View {
    let manager: GamepadManager
    let theme: SlumberTheme

    var body: some View {
        let state = manager.state
        HStack(spacing: 14) {
            analogPill(title: "LS", text: String(format: "%.2f, %.2f", state.leftX, state.leftY), active: abs(state.leftX) > 0.15 || abs(state.leftY) > 0.15 || state.leftStickClick)
            analogPill(title: "RS", text: String(format: "%.2f, %.2f", state.rightX, state.rightY), active: abs(state.rightX) > 0.15 || abs(state.rightY) > 0.15 || state.rightStickClick)
            analogPill(title: buttonName(.lt), text: "\(Int(state.leftTrigger * 100))%", active: state.leftTrigger > 0.08)
            analogPill(title: buttonName(.rt), text: "\(Int(state.rightTrigger * 100))%", active: state.rightTrigger > 0.08)
            Spacer()
            miniStatusPill("L4", active: state.buttonL4)
            miniStatusPill("R4", active: state.buttonR4)
            miniStatusPill("PL", active: state.buttonPL)
            miniStatusPill("PR", active: state.buttonPR)
            miniStatusPill("Sq", active: state.buttonShare)
        }
    }

    private func analogPill(title: String, text: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .heavy, design: .default))
                .foregroundStyle(active ? theme.activeBadgeForeground : theme.accentPrimary)
            Text(text)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(active ? theme.activeBadgeForeground : theme.textPrimary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            active ? theme.activeBadgeBackground : theme.backgroundBase.opacity(0.76),
            in: Capsule()
        )
        .overlay(Capsule().strokeBorder(active ? Color.clear : theme.borderSubtle, lineWidth: 1))
    }

    private func miniStatusPill(_ label: String, active: Bool) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .bold, design: .default))
            .foregroundStyle(active ? theme.activeBadgeForeground : theme.textMuted)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                active ? theme.activeBadgeBackground : theme.backgroundBase.opacity(0.68),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(active ? Color.clear : theme.borderSubtle, lineWidth: 1))
    }
}
