import SwiftUI

enum ControllerSettingsFocusItem: Equatable, Hashable, Sendable {
    case openGamepad3D
    case cycleDeadzone
    case cycleRescueCursorSpeed
    case toggleCaptureHomeButton
}

struct ControllerSettingsView: View {
    @Bindable var settings: AppSettingsStore
    let gamepadManager: GamepadManager
    let profileStore: ControllerProfileStore
    @Binding var focusedItem: ControllerSettingsFocusItem
    let backLabel: String
    let onOpenGamepad3D: () -> Void
    let onBack: () -> Void

    private var theme: SlumberTheme {
        settings.theme
    }

    var body: some View {
        ZStack {
            SlumberBackdrop(theme: theme)

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 52)
                    .padding(.top, 28)
                    .padding(.bottom, 18)

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 24) {
                            connectedHeroCard
                            profileSettingsSection
                            systemCaptureSection
                            shortcutsInfoCard
                        }
                        .padding(.horizontal, 52)
                        .padding(.vertical, 8)
                    }
                    .onChange(of: focusedItem) { _, target in
                        withAnimation(.easeOut(duration: 0.22)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }

                Spacer(minLength: 10)

                footerBar
                    .padding(.horizontal, 52)
                    .padding(.bottom, 24)
            }
        }
        .onAppear {
            gamepadManager.refreshActiveBattery()
        }
    }

    private var header: some View {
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
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text("Ajustes de Mandos")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                Text("Visor 3D en vivo, perfil por modelo, sensibilidad y comportamiento del mando")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            if let battery = gamepadManager.activeControllerBattery, !gamepadManager.connectedControllers.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(
                            battery.isLow
                                ? theme.disconnectedIndicator
                                : (battery.isCharging ? theme.connectedIndicator : theme.accentPrimary)
                        )
                    Text("Batería \(battery.percentage)%")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(theme.surfacePill, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
            }
        }
    }

    private var connectedHeroCard: some View {
        let isConnected = !gamepadManager.connectedControllers.isEmpty
        let isFocused = focusedItem == .openGamepad3D
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        return HStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isFocused
                                ? [theme.accentPrimary, theme.accentSecondary]
                                : [theme.surfacePill, theme.surfaceCardBottom],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 68, height: 68)

                Image(systemName: "cube.transparent.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.accentPrimary)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(isConnected ? theme.connectedIndicator : theme.disconnectedIndicator)
                        .frame(width: 8, height: 8)

                    Text(isConnected ? gamepadManager.activeControllerName : "Sin mando conectado")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(theme.textPrimary)
                }

                Text(
                    isConnected
                        ? "\(gamepadManager.activeProfileSummary) · Abre el Visor 3D para probar botones con zoom automático"
                        : "Enciende tu mando por Bluetooth o 2.4G · Puedes abrir el Visor 3D igualmente"
                )
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(2)
            }

            Spacer(minLength: 12)

            HStack(spacing: 8) {
                Text("Visor 3D")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(isFocused ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
        }
        .padding(22)
        .background(
            LinearGradient(
                colors: isFocused
                    ? [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom]
                    : [theme.surfaceCardTop, theme.surfaceCardBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: shape
        )
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isFocused ? 2.6 : 1
            )
        )
        .shadow(
            color: isFocused ? theme.focusGlow : Color.black.opacity(0.22),
            radius: isFocused ? 18 : 8,
            y: isFocused ? 7 : 4
        )
        .scaleEffect(isFocused ? 1.012 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.82), value: isFocused)
        .contentShape(shape)
        .id(ControllerSettingsFocusItem.openGamepad3D)
        .onHover { hovering in
            if hovering { focusedItem = .openGamepad3D }
        }
        .onTapGesture {
            focusedItem = .openGamepad3D
            onOpenGamepad3D()
        }
    }

    private var profileSettingsSection: some View {
        let activeProfile = profileStore.activeProfile
        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Perfil activo · \(activeProfile.modelName)", systemImage: "slider.horizontal.3")

            row(
                title: "Zona muerta de sticks",
                subtitle: "Ajusta la sensibilidad para evitar drift (\(profileStore.profiles.count) perfil(es) guardado(s)) · \(activeProfile.notes)",
                systemImage: "dial.medium.fill",
                focusTarget: .cycleDeadzone,
                action: {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        profileStore.cycleActiveDeadzone()
                    }
                }
            ) {
                actionCapsule(
                    title: activeProfile.deadzone.displayName,
                    isFocused: focusedItem == .cycleDeadzone
                )
            }
            .id(ControllerSettingsFocusItem.cycleDeadzone)

            row(
                title: "Velocidad del puntero de rescate (stick derecho)",
                subtitle: "Controla la rapidez del cursor virtual al usar el stick derecho en Infuse o Plex HTPC",
                systemImage: "cursorarrow.motionlines",
                focusTarget: .cycleRescueCursorSpeed,
                action: {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        profileStore.cycleActiveRescueCursorSpeed()
                    }
                }
            ) {
                actionCapsule(
                    title: activeProfile.rescueCursorSpeed.displayName,
                    isFocused: focusedItem == .cycleRescueCursorSpeed
                )
            }
            .id(ControllerSettingsFocusItem.cycleRescueCursorSpeed)
        }
    }

    private var systemCaptureSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Comportamiento en macOS", systemImage: "house.circle.fill")

            row(
                title: "Capturar botón Home en Slumber",
                subtitle: "Solicita a macOS ceder Home a Slumber (desactívalo también en Ajustes del Sistema → Mandos si Apple Games lo abre)",
                systemImage: "house.circle.fill",
                focusTarget: .toggleCaptureHomeButton,
                action: {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.captureHomeButton.toggle()
                    }
                }
            ) {
                consoleTogglePill(isOn: settings.captureHomeButton)
            }
            .id(ControllerSettingsFocusItem.toggleCaptureHomeButton)
        }
    }

    private var shortcutsInfoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Atajos globales y próximas funciones", systemImage: "sparkles")

            VStack(alignment: .leading, spacing: 8) {
                shortcutLine(combo: "Mantener View (-) + Menú (+)", description: "Volver al Hub de Slumber desde cualquier app externa")
                shortcutLine(combo: "View (-) + Y", description: "Alternar pantalla completa nativa de la app activa")
                shortcutLine(combo: "Stick derecho + RSB / RT", description: "Puntero de rescate y clic izquierdo dentro de Infuse o Plex HTPC")
                shortcutLine(combo: "Próximamente", description: "Remapeo personalizado (subir/bajar volumen y brillo) + catálogo de modelos y colores 3D")
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.borderSubtle, lineWidth: 1)
            )
        }
    }

    private func shortcutLine(combo: String, description: String) -> some View {
        HStack(spacing: 12) {
            Text(combo)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(theme.accentPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(theme.surfacePill, in: Capsule())

            Text(description)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(theme.textSecondary)

            Spacer()
        }
    }

    private func row<Trailing: View>(
        title: String,
        subtitle: String,
        systemImage: String,
        focusTarget: ControllerSettingsFocusItem,
        action: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let isFocused = focusedItem == focusTarget
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isFocused ? theme.activeBadgeBackground : theme.surfacePill)
                    .frame(width: 42, height: 42)

                Image(systemName: systemImage)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(theme.textPrimary)

                Text(subtitle)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            trailing()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(
            LinearGradient(
                colors: isFocused
                    ? [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom]
                    : [theme.surfaceCardTop, theme.surfaceCardBottom],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: shape
        )
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: isFocused ? theme.focusRingColors : [theme.borderSubtle, theme.borderSubtle],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: isFocused ? 2.2 : 1
            )
        )
        .shadow(
            color: isFocused ? theme.focusGlow : .clear,
            radius: isFocused ? 14 : 0,
            y: isFocused ? 5 : 0
        )
        .scaleEffect(isFocused ? 1.008 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.84), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { focusedItem = focusTarget }
        }
        .onTapGesture {
            focusedItem = focusTarget
            action()
        }
    }

    private func actionCapsule(title: String, isFocused: Bool) -> some View {
        Text(title)
            .font(.system(size: 12.5, weight: .bold, design: .rounded))
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(isFocused ? theme.activeBadgeBackground : theme.surfacePill, in: Capsule())
    }

    private func consoleTogglePill(isOn: Bool) -> some View {
        HStack(spacing: 8) {
            Text(isOn ? "Activado" : "Desactivado")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(isOn ? theme.textPrimary : theme.textMuted)

            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? theme.activeBadgeBackground : theme.surfacePill)
                    .frame(width: 48, height: 26)
                    .overlay(
                        Capsule()
                            .strokeBorder(isOn ? Color.clear : theme.borderSubtle, lineWidth: 1)
                    )

                Circle()
                    .fill(isOn ? theme.activeBadgeForeground : theme.textSecondary)
                    .frame(width: 20, height: 20)
                    .padding(3)
            }
        }
    }

    private func sectionTitle(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.accentSecondary)

            Text(title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .tracking(1.1)
                .textCase(.uppercase)
                .foregroundStyle(theme.textSecondary)
        }
    }

    private var footerBar: some View {
        HStack(spacing: 22) {
            ConsoleKeycapHint(key: "↑↓←→", label: "Navegar / Cambiar", theme: theme)
            ConsoleKeycapHint(key: "A", label: "Seleccionar", theme: theme, emphasized: true)
            ConsoleKeycapHint(key: "B", label: backLabel, theme: theme)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(theme.surfacePanel, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }
}
