import SwiftUI

enum SettingsFocusItem: Equatable, Hashable, Sendable {
    case cycleLanguage
    case palette(SlumberPalette)
    case toggleAnimatedBackdrops
    case cycleDisplayMode
    case toggleLaunchFullScreen
    case toggleForceExternalFullScreen
    case toggleFullScreenNow
    case requestAccessibility
    case openControllerSettings
    case cycleControllerLayout
    case cycleSteamHomeButton
    case restartControllerDetection
    case openQuickStartGuide
    case chooseInstallDirectory
    case resetInstallDirectory
    case syncToICloud
    case importFromICloud
    case exportManualJSON
    case importManualJSON
    case revealICloudFolder
    case cycleUpdateFrequency
    case checkForUpdatesNow
    case installUpdate

    static func paletteItem(for palette: SlumberPalette) -> SettingsFocusItem {
        .palette(palette)
    }
}

struct SettingsView: View {
    static let paletteColumnCount: Int = 2
    @Bindable var settings: AppSettingsStore
    let displayModeManager: DisplayModeManager
    let accessibilityControl: AccessibilityControlService
    let gamepadManager: GamepadManager
    let profileStore: ControllerProfileStore
    let packageManager: PackageManagerService
    let updateService: SlumberUpdateService
    let isFullScreen: Bool
    let toastMessage: String?
    @Binding var focusedItem: SettingsFocusItem
    let onToggleFullScreen: () -> Void
    let onOpenControllerSettings: () -> Void
    let onOpenQuickStartGuide: () -> Void
    let onShowToast: (String) -> Void
    let onBack: () -> Void
    @Environment(\.slumberTopSafeInset) private var topSafeInset

    private var theme: SlumberTheme {
        settings.theme
    }

    private var activeDisplayMode: ActiveDisplayMode {
        displayModeManager.resolvedMode(for: settings.displayModePreference)
    }

    var body: some View {
        ZStack {
            SlumberBackdrop(theme: theme)

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 52)
                    .padding(.top, max(28, topSafeInset + 8))
                    .padding(.bottom, 18)

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 26) {
                            languageSection
                            paletteSection
                            windowSection
                            controllerSection
                            storageSection
                            cloudSyncSection
                            updatesSection
                        }
                        .frame(maxWidth: 980, alignment: .leading)
                        .padding(.horizontal, 44)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: focusedItem) { _, target in
                        withAnimation(.easeOut(duration: 0.22)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }

                Spacer(minLength: 10)

                if let toastMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(theme.accentPrimary)
                        Text(toastMessage)
                            .font(.system(size: 13.5, weight: .semibold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(theme.surfaceCardFocusedTop, in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.accentPrimary.opacity(0.55), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.32), radius: 12, y: 4)
                    .padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                footerBar
                    .padding(.horizontal, 52)
                    .padding(.bottom, 24)
            }
        }
        .onAppear {
            accessibilityControl.refreshPermissionStatus()
            displayModeManager.refreshDisplayState()
            profileStore.refreshICloudStatus()
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Button(action: onBack) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                    Text(tr("Back to Hub", "Volver al Hub"))
                        .font(.system(size: 14, weight: .semibold, design: .default))
                }
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .slumberMacOSPillSurface(theme: theme)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(tr("General Settings", "Ajustes generales"))
                    .font(theme.titleFont(size: 30, weight: .medium))
                    .tracking(-0.6)
                    .foregroundStyle(theme.textPrimary)

                Text(
                    tr(
                        "Language, themes, display mode, permissions, and controllers · Per-app options for Plex or YouTube open with \(buttonName(.view)) on each tile",
                        "Idioma, paletas, modo de pantalla, permisos y mandos · Los ajustes propios de Plex o YouTube están con \(buttonName(.view)) sobre cada app"
                    )
                )
                    .font(.system(size: 13, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            if let release = updateService.availableRelease {
                Button {
                    focusedItem = .installUpdate
                } label: {
                    Label(tr("\(release.version) available", "\(release.version) disponible"), systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 12.5, weight: .bold, design: .default))
                        .foregroundStyle(theme.activeBadgeForeground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .slumberMacOSPillSurface(theme: theme, isEmphasized: true)
                }
                .buttonStyle(.plain)
                .fixedSize()
            }

            versionBadge
        }
    }

    /// Slumber version at the top right (raised on every commit by `.githooks/pre-commit`).
    private var versionBadge: some View {
        HStack(spacing: 8) {
            if SlumberVersion.isBeta {
                Text("BETA")
                    .font(.system(size: 10, weight: .heavy, design: .default))
                    .tracking(0.8)
                    .foregroundStyle(theme.activeBadgeForeground)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(theme.activeBadgeBackground, in: Capsule())
            }
            Text("Slumber \(SlumberVersion.marketing)")
                .font(.system(size: 13, weight: .bold, design: .default))
                .foregroundStyle(theme.textPrimary)
            Text(tr("build \(SlumberVersion.build)", "compilación \(SlumberVersion.build)"))
                .font(.system(size: 11.5, weight: .medium, design: .default))
                .foregroundStyle(theme.textMuted)
        }
        .padding(.leading, SlumberVersion.isBeta ? 8 : 14)
        .padding(.trailing, 14)
        .padding(.vertical, 7)
        .slumberMacOSPillSurface(theme: theme)
        .fixedSize()
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Language / Idioma", "Idioma / Language"), systemImage: "globe")

            VStack(spacing: 2) {
                settingsRow(
                    title: tr("Interface Language", "Idioma de la interfaz"),
                    subtitle: tr(
                        "English is the default language · Switch live between English and Español without restarting",
                        "Inglés por defecto · Cambia en vivo entre English y Español sin reiniciar"
                    ),
                    systemImage: "character.bubble.fill",
                    focusTarget: .cycleLanguage,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.appLanguage = settings.appLanguage.next
                            displayModeManager.refreshDisplayState()
                            profileStore.refreshICloudStatus()
                        }
                    }
                ) {
                    HStack(spacing: 6) {
                        ForEach(AppLanguage.allCases) { lang in
                            let isSelected = settings.appLanguage == lang
                            Button {
                                focusedItem = .cycleLanguage
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                                    settings.appLanguage = lang
                                    displayModeManager.refreshDisplayState()
                                    profileStore.refreshICloudStatus()
                                }
                            } label: {
                                Text(lang.displayName)
                                    .font(.system(size: 12, weight: .semibold, design: .default))
                                    .foregroundStyle(isSelected ? theme.activeBadgeForeground : theme.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .slumberMacOSPillSurface(theme: theme, isEmphasized: isSelected)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .id(SettingsFocusItem.cycleLanguage)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var paletteSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(tr("Appearance · Themes & Interfaces", "Apariencia · Temas e interfaces"), systemImage: "paintpalette.fill")

            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: Self.paletteColumnCount),
                spacing: 16
            ) {
                ForEach(SlumberPalette.allCases) { palette in
                    let target = SettingsFocusItem.palette(palette)
                    paletteCard(for: palette, focusTarget: target)
                        .id(target)
                }
            }

            VStack(spacing: 2) {
                settingsRow(
                    title: tr("Animated Moving Backdrops", "Fondos animados en movimiento"),
                    subtitle: tr(
                        "Enables 3D waves and ribbons at native display refresh rate (60/120 Hz; auto-paused in background or with Reduce Motion)",
                        "Activa las ondas y cintas 3D a la tasa nativa de la pantalla (60/120 Hz; se pausan en segundo plano o con Reducir movimiento)"
                    ),
                    systemImage: "sparkles.tv.fill",
                    focusTarget: .toggleAnimatedBackdrops,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.animatedBackdropsEnabled.toggle()
                        }
                    }
                ) {
                    consoleTogglePill(isOn: settings.animatedBackdropsEnabled)
                }
                .id(SettingsFocusItem.toggleAnimatedBackdrops)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 20)
            .padding(.top, 2)
        }
    }

    private func paletteCard(for palette: SlumberPalette, focusTarget: SettingsFocusItem) -> some View {
        let previewTheme = palette.theme
        let isSelected = settings.selectedPalette == palette
        let isFocused = focusedItem == focusTarget
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let previewShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return VStack(alignment: .leading, spacing: 12) {
            // Live preview of the theme's procedural background and typography
            ZStack {
                SlumberBackdrop(theme: previewTheme, animate: false, isPreview: true)
                    .drawingGroup(opaque: true)

                VStack {
                    HStack {
                        Text(palette.styleBadge)
                            .font(.system(size: 10.5, weight: .bold, design: .default))
                            .foregroundStyle(previewTheme.activeBadgeForeground)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(previewTheme.activeBadgeBackground.opacity(0.92), in: Capsule())

                        Spacer()

                        if isSelected {
                            Label(tr("Active", "Activa"), systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .bold, design: .default))
                                .foregroundStyle(previewTheme.activeBadgeForeground)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(previewTheme.activeBadgeBackground, in: Capsule())
                        }
                    }

                    Spacer()

                    HStack(alignment: .lastTextBaseline) {
                        Text("Aa")
                            .font(previewTheme.titleFont(size: 24, weight: .bold))
                            .foregroundStyle(previewTheme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 2)
                            .background(previewTheme.surfacePanel.opacity(0.86), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Spacer()
                    }
                }
                .padding(10)
            }
            .frame(height: 86)
            .clipShape(previewShape)
            .overlay(previewShape.strokeBorder(previewTheme.borderSubtle, lineWidth: 1))

            VStack(alignment: .leading, spacing: 3) {
                Text(palette.displayName)
                    .font(previewTheme.titleFont(size: 18, weight: .bold))
                    .foregroundStyle(previewTheme.textPrimary)
                    .lineLimit(1)

                Text(palette.subtitle)
                    .font(.system(size: 11.5, weight: .medium, design: .default))
                    .foregroundStyle(previewTheme.textSecondary)
                    .lineLimit(2)
            }

            HStack(spacing: 4) {
                ForEach(palette.swatches) { swatch in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(swatch.color)
                        .frame(height: 16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(previewTheme.borderSubtle, lineWidth: 0.7)
                        )
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .slumberMacOSCardSurface(theme: previewTheme, cornerRadius: 22, isFocused: isFocused || isSelected)
        .scaleEffect(isFocused ? 1.008 : 1.0)
        .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { focusedItem = focusTarget }
        }
        .onTapGesture {
            focusedItem = focusTarget
            withAnimation(.easeInOut(duration: 0.35)) {
                settings.selectedPalette = palette
            }
        }
    }

    private var windowSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Display & Scaling", "Pantalla y escala"), systemImage: "display")

            VStack(spacing: 2) {
                settingsRow(
                    title: tr("Interface Mode (MacBook / TV)", "Modo de interfaz (MacBook / TV)"),
                    subtitle: "\(displayModeManager.activeScreenName) · \(displayModeManager.activeScreenDetail)",
                    systemImage: activeDisplayMode.systemImage,
                    focusTarget: .cycleDisplayMode,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.displayModePreference = settings.displayModePreference.next
                        }
                    }
                ) {
                    actionCapsule(
                        title: settings.displayModePreference.displayLabel(detectedMode: displayModeManager.detectedMode),
                        isFocused: focusedItem == .cycleDisplayMode
                    )
                }
                .id(SettingsFocusItem.cycleDisplayMode)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Launch Slumber in Full Screen", "Iniciar Slumber a pantalla completa"),
                    subtitle: tr("Opens the Hub directly in edge-to-edge console mode on startup", "Abre el Hub directamente en modo consola al arrancar"),
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    focusTarget: .toggleLaunchFullScreen,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.launchInFullScreen.toggle()
                        }
                    }
                ) {
                    consoleTogglePill(isOn: settings.launchInFullScreen)
                }
                .id(SettingsFocusItem.toggleLaunchFullScreen)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Force Full Screen When Launching Apps", "Forzar pantalla completa al abrir apps"),
                    subtitle: tr(
                        "Automatically switches Infuse, Plex HTPC, and custom apps to full screen (also toggleable via \(buttonName(.view)) + \(buttonName(.y)))",
                        "Pasa automáticamente a pantalla completa Infuse, Plex HTPC y tus apps (también con \(buttonName(.view)) + \(buttonName(.y)))"
                    ),
                    systemImage: "rectangle.inset.filled.and.person.filled",
                    focusTarget: .toggleForceExternalFullScreen,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.forceExternalAppsFullScreen.toggle()
                        }
                    }
                ) {
                    consoleTogglePill(isOn: settings.forceExternalAppsFullScreen)
                }
                .id(SettingsFocusItem.toggleForceExternalFullScreen)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: isFullScreen
                        ? tr("Exit Full Screen", "Salir de pantalla completa")
                        : tr("Enter Full Screen", "Entrar en pantalla completa"),
                    subtitle: isFullScreen
                        ? tr("Slumber is running in edge-to-edge full screen", "Slumber está en pantalla completa de borde a borde")
                        : tr("Slumber is running in windowed mode", "Slumber está en modo ventana"),
                    systemImage: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "viewfinder",
                    focusTarget: .toggleFullScreenNow,
                    action: onToggleFullScreen
                ) {
                    actionCapsule(
                        title: isFullScreen ? tr("Exit", "Salir") : tr("Enable", "Activar"),
                        isFocused: focusedItem == .toggleFullScreenNow
                    )
                }
                .id(SettingsFocusItem.toggleFullScreenNow)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var controllerSection: some View {
        let connected = gamepadManager.connectedControllers
        let controllerSubtitle: String
        if connected.isEmpty {
            controllerSubtitle = tr(
                "3D viewer, per-model profiles, deadzone, rescue cursor, and Home button · No controller connected",
                "Visor 3D, perfiles por modelo, zona muerta, puntero y botón Home · Sin mando conectado"
            )
        } else {
            let wiredWord = tr("wired", "cable")
            let summary = connected.map { c in
                if let b = c.battery { return "\(c.shortName) (\(b.percentage)%)" }
                if c.isWired { return "\(c.shortName) (\(wiredWord))" }
                return c.shortName
            }.joined(separator: " · ")
            controllerSubtitle = tr(
                "Connected (\(connected.count)): \(summary) · Deadzone \(profileStore.activeProfile.deadzone.displayName)",
                "Conectados (\(connected.count)): \(summary) · Perfil \(profileStore.activeProfile.deadzone.displayName)"
            )
        }

        let accessibilitySubtitle = accessibilityControl.isAccessibilityGranted
            ? tr(
                "Granted · Forced full screen, \(buttonName(.view)) + \(buttonName(.y)) shortcut, and Infuse controller + rescue cursor active",
                "Concedido · Pantalla completa forzada, atajo \(buttonName(.view)) + \(buttonName(.y)) y mando + puntero de rescate en Infuse activos"
            )
            : tr(
                "Pending · Required to force full screen on external apps and control Infuse with a gamepad",
                "Pendiente · Necesario para forzar pantalla completa en Infuse/apps externas y controlar Infuse con mando"
            )

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("System & Controllers", "Sistema y mandos"), systemImage: "gearshape.2.fill")

            VStack(spacing: 2) {
                settingsRow(
                    title: tr("macOS Accessibility Permission", "Permiso de Accesibilidad de macOS"),
                    subtitle: accessibilitySubtitle,
                    systemImage: accessibilityControl.isAccessibilityGranted ? "checkmark.shield.fill" : "hand.raised.fill",
                    focusTarget: .requestAccessibility,
                    action: {
                        accessibilityControl.requestAccessibilityPermission()
                    }
                ) {
                    actionCapsule(
                        title: accessibilityControl.isAccessibilityGranted ? tr("Granted", "Concedido") : tr("Enable", "Activar"),
                        isFocused: accessibilityControl.isAccessibilityGranted || focusedItem == .requestAccessibility
                    )
                }
                .id(SettingsFocusItem.requestAccessibility)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Controller Settings & 3D Viewer", "Ajustes de Mandos y Visor 3D"),
                    subtitle: controllerSubtitle,
                    systemImage: "gamecontroller.fill",
                    focusTarget: .openControllerSettings,
                    action: onOpenControllerSettings
                ) {
                    HStack(spacing: 6) {
                        Text(tr("Configure", "Configurar"))
                            .font(.system(size: 12, weight: .semibold, design: .default))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(
                        focusedItem == .openControllerSettings ? theme.activeBadgeForeground : theme.textPrimary
                    )
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .slumberMacOSPillSurface(theme: theme, isEmphasized: focusedItem == .openControllerSettings)
                }
                .id(SettingsFocusItem.openControllerSettings)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Button Layout", "Disposición de botones"),
                    subtitle: controllerLayoutSubtitle,
                    systemImage: ControllerLayoutStore.shared.style.isPlayStation ? "playstation.logo" : "xbox.logo",
                    focusTarget: .cycleControllerLayout,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.controllerLayout = settings.controllerLayout.next
                        }
                    }
                ) {
                    actionCapsule(
                        title: settings.controllerLayout.label,
                        isFocused: focusedItem == .cycleControllerLayout
                    )
                }
                .id(SettingsFocusItem.cycleControllerLayout)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Home Button in Steam", "Botón Home en Steam"),
                    subtitle: steamHomeButtonSubtitle,
                    systemImage: "house.circle.fill",
                    focusTarget: .cycleSteamHomeButton,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.steamHomeButtonBehavior = settings.steamHomeButtonBehavior.next
                        }
                    }
                ) {
                    actionCapsule(
                        title: settings.steamHomeButtonBehavior.label,
                        isFocused: focusedItem == .cycleSteamHomeButton
                    )
                }
                .id(SettingsFocusItem.cycleSteamHomeButton)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Restart Controller Detection", "Reiniciar detección del mando"),
                    subtitle: tr(
                        "Restarts Slumber's GameController callbacks, HID monitor, and a short wireless discovery.",
                        "Reinicia los callbacks GameController de Slumber, el monitor HID y una búsqueda inalámbrica breve."
                    ),
                    systemImage: "arrow.clockwise.circle.fill",
                    focusTarget: .restartControllerDetection,
                    action: {
                        Task {
                            let restarted = await gamepadManager.restartControllerDetection()
                            onShowToast(
                                restarted
                                    ? tr("Controller detection restarted.", "Detección del mando reiniciada.")
                                    : tr("Controller input is currently paused.", "La escucha del mando está pausada ahora mismo.")
                            )
                        }
                    }
                ) {
                    actionCapsule(
                        title: tr("Restart", "Reiniciar"),
                        isFocused: focusedItem == .restartControllerDetection
                    )
                }
                .id(SettingsFocusItem.restartControllerDetection)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Quick Start Guide", "Guía rápida"),
                    subtitle: tr(
                        "Language, the Home button, Accessibility, and your apps, step by step.",
                        "Idioma, botón Home, Accesibilidad y tus apps, paso a paso."
                    ),
                    systemImage: "sparkles",
                    focusTarget: .openQuickStartGuide,
                    action: onOpenQuickStartGuide
                ) {
                    actionCapsule(
                        title: tr("Open", "Abrir"),
                        isFocused: focusedItem == .openQuickStartGuide
                    )
                }
                .id(SettingsFocusItem.openQuickStartGuide)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var steamHomeButtonSubtitle: String {
        let home = buttonName(.home)
        guard settings.captureHomeButton else {
            return tr(
                "\(home) is left to macOS (Controllers → Home: macOS), so Slumber does not use it in Steam.",
                "\(home) queda para macOS (Mandos → Home: macOS), así que Slumber no lo usa en Steam."
            )
        }
        switch settings.steamHomeButtonBehavior {
        case .returnToSlumber:
            return tr(
                "\(home) always returns to the Hub, also with Steam in front or minimized.",
                "\(home) siempre vuelve al Hub, también con Steam delante o minimizado."
            )
        case .steamFirst:
            return tr(
                "A short press stays in Steam · hold \(home) to return · with Steam minimized it returns right away.",
                "Pulsación corta para Steam · mantén \(home) para volver · con Steam minimizado vuelve al momento."
            )
        }
    }

    /// "Automatic · DualSense detected: ✕ ○ □ △, L1/R1…" — shows the labels in use right in the row.
    private var controllerLayoutSubtitle: String {
        let layout = ControllerLayoutStore.shared
        let style = layout.style
        let face = [ControllerButton.a, .b, .x, .y].map { $0.name(for: style) }.joined(separator: " ")
        let shoulders = "\(ControllerButton.lb.name(for: style))/\(ControllerButton.rb.name(for: style))"
        let center = "\(ControllerButton.view.name(for: style)) · \(ControllerButton.menu.name(for: style))"
        let labels = "\(face) · \(shoulders) · \(center)"
        switch settings.controllerLayout {
        case .automatic:
            return tr(
                "Follows the controller in use (\(layout.detectedStyle.familyName) now) · \(labels)",
                "Sigue al mando que estés usando (ahora \(layout.detectedStyle.familyName)) · \(labels)"
            )
        case .xbox, .playStation:
            return tr(
                "Always \(style.familyName) labels in Slumber and its apps · \(labels)",
                "Siempre los botones de \(style.familyName) en Slumber y sus apps · \(labels)"
            )
        }
    }

    private var storageSection: some View {
        let status = packageManager.installDirectoryStatus
        let statusHint: String = if !status.isAvailable {
            tr(
                "\(status.path) · Drive disconnected. Connect the drive or reset to /Applications.",
                "\(status.path) · Unidad desconectada. Conecta el disco o restablece a /Applications."
            )
        } else if status.isIncompatibleFilesystem {
            tr(
                "\(status.path) · Warning: \(status.filesystemFormat ?? "FAT/exFAT") may break .app bundles; APFS or Mac OS Extended is recommended.",
                "\(status.path) · Aviso: \(status.filesystemFormat ?? "FAT/exFAT") puede romper apps .app; se recomienda APFS o Mac OS Plus."
            )
        } else {
            tr(
                "\(status.path) · Valid for .dmg/.zip apps (incl. external APFS drives). Infuse (App Store) and Steam games manage their own paths.",
                "\(status.path) · Válido para apps .dmg/.zip (incl. disco externo APFS). Infuse (App Store) y juegos de Steam gestionan su propia ruta."
            )
        }

        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Storage & Package Installation", "Almacenamiento e instalación de paquetes"), systemImage: "externaldrive.fill")

            VStack(spacing: 2) {
                settingsRow(
                    title: tr("App Installation Folder", "Carpeta de instalación de apps"),
                    subtitle: statusHint,
                    systemImage: status.isExternalVolume ? "externaldrive.connected.to.line.below.fill" : "folder.fill",
                    focusTarget: .chooseInstallDirectory,
                    action: {
                        if let result = packageManager.chooseInstallDirectoryWithPanel() {
                            if result.accepted {
                                settings.customPackageInstallDirectoryPath = result.selectedPath
                            }
                            onShowToast(result.message)
                        }
                    }
                ) {
                    actionCapsule(
                        title: status.badgeLabel,
                        isFocused: focusedItem == .chooseInstallDirectory
                    )
                }
                .id(SettingsFocusItem.chooseInstallDirectory)

                if settings.customPackageInstallDirectoryPath != nil {
                    SlumberHairlineDivider(theme: theme)

                    settingsRow(
                        title: tr("Use Default Folder (/Applications)", "Usar carpeta predeterminada (/Applications)"),
                        subtitle: tr(
                            "Installs new packages back into your Mac's /Applications folder",
                            "Vuelve a instalar los nuevos paquetes en la carpeta Aplicaciones del Mac"
                        ),
                        systemImage: "arrow.uturn.backward.circle.fill",
                        focusTarget: .resetInstallDirectory,
                        action: {
                            settings.customPackageInstallDirectoryPath = nil
                            if focusedItem == .resetInstallDirectory {
                                focusedItem = .chooseInstallDirectory
                            }
                            onShowToast(tr("Installation folder reset to /Applications.", "Carpeta de instalación restablecida a /Applications."))
                        }
                    ) {
                        actionCapsule(
                            title: tr("Reset", "Restablecer"),
                            isFocused: focusedItem == .resetInstallDirectory
                        )
                    }
                    .id(SettingsFocusItem.resetInstallDirectory)
                }
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var cloudSyncSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Full Backup (JSON) & Cloud", "Copia completa (JSON) y futura nube"), systemImage: "externaldrive.badge.icloud")

            VStack(spacing: 2) {
                settingsRow(
                    title: tr("Save Configuration to iCloud Drive", "Guardar configuración en iCloud Drive"),
                    subtitle: profileStore.lastSyncSummary,
                    systemImage: "icloud.and.arrow.up.fill",
                    focusTarget: .syncToICloud,
                    action: {
                        let message = profileStore.exportToICloudDrive(
                            settings: settings,
                            customApps: packageManager.customApps
                        )
                        onShowToast(message)
                    }
                ) {
                    actionCapsule(
                        title: profileStore.isICloudDriveAvailable ? tr("Save", "Guardar") : tr("Unavail.", "No disp."),
                        isFocused: focusedItem == .syncToICloud
                    )
                }
                .id(SettingsFocusItem.syncToICloud)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Restore from iCloud Drive", "Restaurar desde iCloud Drive"),
                    subtitle: tr(
                        "Imports themes, preferences, Dock order, covers, controller profiles, and custom apps from iCloud Drive/Slumber",
                        "Importa paletas, preferencias, orden del Dock, carátulas, perfiles de mando y apps propias desde iCloud Drive/Slumber"
                    ),
                    systemImage: "icloud.and.arrow.down.fill",
                    focusTarget: .importFromICloud,
                    action: {
                        let message = profileStore.importFromICloudDrive(
                            into: settings,
                            packageManager: packageManager
                        )
                        onShowToast(message)
                    }
                ) {
                    actionCapsule(
                        title: tr("Restore", "Restaurar"),
                        isFocused: focusedItem == .importFromICloud
                    )
                }
                .id(SettingsFocusItem.importFromICloud)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Export Full Configuration (JSON)", "Exportar toda la configuración (JSON)"),
                    subtitle: tr(
                        "Includes language, themes, display, Dock pins/order, light/dark covers, YouTube, controller profiles, macros, and custom apps (schema v4)",
                        "Incluye idioma, paletas, pantalla, orden y pines del Dock, carátulas claras/oscuras, YouTube, perfiles de mando, macros y apps propias (schema v4)"
                    ),
                    systemImage: "square.and.arrow.up.fill",
                    focusTarget: .exportManualJSON,
                    action: {
                        if let message = profileStore.exportJSONWithSavePanel(
                            settings: settings,
                            customApps: packageManager.customApps
                        ) {
                            onShowToast(message)
                        }
                    }
                ) {
                    actionCapsule(
                        title: tr("Export", "Exportar"),
                        isFocused: focusedItem == .exportManualJSON
                    )
                }
                .id(SettingsFocusItem.exportManualJSON)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Import Full Configuration (JSON)", "Importar configuración completa (JSON)"),
                    subtitle: tr(
                        "Restores a slumber-config.json file (compatible with v1–v4 backups; automatic cloud sync coming later)",
                        "Restaura un archivo slumber-config.json (compatible con copias v1–v4; la nube automática llegará más adelante)"
                    ),
                    systemImage: "square.and.arrow.down.fill",
                    focusTarget: .importManualJSON,
                    action: {
                        if let message = profileStore.importJSONWithOpenPanel(
                            into: settings,
                            packageManager: packageManager
                        ) {
                            onShowToast(message)
                        }
                    }
                ) {
                    actionCapsule(
                        title: tr("Import", "Importar"),
                        isFocused: focusedItem == .importManualJSON
                    )
                }
                .id(SettingsFocusItem.importManualJSON)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Open Slumber Folder in iCloud Drive", "Abrir carpeta Slumber en iCloud Drive"),
                    subtitle: tr("Reveals the sync folder in Finder", "Muestra la carpeta de sincronización en Finder"),
                    systemImage: "folder.fill",
                    focusTarget: .revealICloudFolder,
                    action: {
                        profileStore.revealICloudFolderInFinder()
                    }
                ) {
                    actionCapsule(
                        title: "Finder",
                        isFocused: focusedItem == .revealICloudFolder
                    )
                }
                .id(SettingsFocusItem.revealICloudFolder)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    // MARK: - Updates

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Updates", "Actualizaciones"), systemImage: "arrow.triangle.2.circlepath")

            VStack(spacing: 2) {
                settingsRow(
                    title: tr("Check for Updates Automatically", "Buscar actualizaciones automáticamente"),
                    subtitle: tr(
                        "Looks for new releases on \(SlumberUpdateService.repositoryLabel) · Last check: \(lastUpdateCheckText)",
                        "Busca nuevas versiones en \(SlumberUpdateService.repositoryLabel) · Última comprobación: \(lastUpdateCheckText)"
                    ),
                    systemImage: "clock.arrow.circlepath",
                    focusTarget: .cycleUpdateFrequency,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.updateCheckFrequency = settings.updateCheckFrequency.next
                        }
                    }
                ) {
                    actionCapsule(
                        title: settings.updateCheckFrequency.label,
                        isFocused: focusedItem == .cycleUpdateFrequency
                    )
                }
                .id(SettingsFocusItem.cycleUpdateFrequency)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Check for Updates Now", "Buscar actualizaciones ahora"),
                    subtitle: updateStatusText,
                    systemImage: "arrow.clockwise.circle.fill",
                    focusTarget: .checkForUpdatesNow,
                    action: {
                        Task { await updateService.checkForUpdates(userInitiated: true) }
                    }
                ) {
                    if updateService.status == .checking {
                        ProgressView().controlSize(.small)
                    } else {
                        actionCapsule(title: tr("Check", "Buscar"), isFocused: focusedItem == .checkForUpdatesNow)
                    }
                }
                .id(SettingsFocusItem.checkForUpdatesNow)

                if let release = updateService.availableRelease {
                    let installable = updateService.canInstall(release)
                    SlumberHairlineDivider(theme: theme)

                    settingsRow(
                        title: installable
                            ? tr("Install Slumber \(release.version)", "Instalar Slumber \(release.version)")
                            : tr("View Slumber \(release.version) on GitHub", "Ver Slumber \(release.version) en GitHub"),
                        subtitle: installDetailText(for: release, installable: installable),
                        systemImage: installable ? "arrow.down.app.fill" : "safari.fill",
                        focusTarget: .installUpdate,
                        action: {
                            Task { await updateService.installAvailableUpdate() }
                        }
                    ) {
                        switch updateService.status {
                        case .downloading(let progress):
                            ProgressView(value: progress)
                                .frame(width: 120)
                        case .installing:
                            ProgressView().controlSize(.small)
                        default:
                            actionCapsule(
                                title: installable ? tr("Install", "Instalar") : tr("Open", "Abrir"),
                                isFocused: focusedItem == .installUpdate
                            )
                        }
                    }
                    .id(SettingsFocusItem.installUpdate)
                }
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var lastUpdateCheckText: String {
        guard let date = updateService.lastCheckedAt else { return tr("never", "nunca") }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = settings.appLanguage.locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private var updateStatusText: String {
        let current = SlumberVersion.isBeta ? "Beta \(SlumberVersion.marketing)" : SlumberVersion.marketing
        switch updateService.status {
        case .idle:
            return tr("You have Slumber \(current)", "Tienes Slumber \(current)")
        case .checking:
            return tr("Checking GitHub…", "Consultando GitHub…")
        case .upToDate:
            return tr("Slumber \(current) is the latest version", "Slumber \(current) es la última versión")
        case .noReleases:
            return tr("No releases published on GitHub yet · You have \(current)", "Aún no hay versiones publicadas en GitHub · Tienes \(current)")
        case .available(let release):
            return tr("Slumber \(release.version) is available (you have \(current))", "Slumber \(release.version) está disponible (tienes \(current))")
        case .downloading, .installing:
            return updateService.downloadDetailText ?? tr("Updating…", "Actualizando…")
        case .failed(let message):
            return message
        }
    }

    private func installDetailText(for release: SlumberRelease, installable: Bool) -> String {
        switch updateService.status {
        case .downloading, .installing:
            return updateService.downloadDetailText ?? tr("Updating…", "Actualizando…")
        default:
            break
        }
        var parts: [String] = [release.name]
        if let summary = release.notesSummary, summary != release.name {
            parts.append(summary)
        }
        if installable, let size = release.asset?.sizeBytes {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
            parts.append(tr("Slumber restarts when done", "Slumber se reinicia al terminar"))
        } else if SlumberUpdateService.isDevelopmentBuild {
            parts.append(tr("This is an Xcode build: get the release from GitHub", "Es una compilación de Xcode: descarga la versión desde GitHub"))
        } else if release.asset == nil {
            parts.append(tr("This release has no .zip or .dmg to install", "Esta versión no tiene .zip ni .dmg para instalar"))
        }
        return parts.joined(separator: " · ")
    }

    private func actionCapsule(title: String, isFocused: Bool) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold, design: .default))
            .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)
    }

    private func settingsRow<Trailing: View>(
        title: String,
        subtitle: String,
        systemImage: String,
        focusTarget: SettingsFocusItem,
        action: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let isFocused = focusedItem == focusTarget
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return HStack(spacing: 16) {
            Image(systemName: systemImage)
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                .slumberMacOSIconBadge(theme: theme, size: 40, cornerRadius: 11, isFocused: isFocused)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)

                Text(subtitle)
                    .font(.system(size: 12.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
            }

            Spacer()

            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .slumberMacOSGroupedRow(theme: theme, cornerRadius: 14, isFocused: isFocused)
        .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        .contentShape(shape)
        .onHover { hovering in
            if hovering { focusedItem = focusTarget }
        }
        .onTapGesture {
            focusedItem = focusTarget
            action()
        }
    }

    private func consoleTogglePill(isOn: Bool) -> some View {
        HStack(spacing: 8) {
            Text(isOn ? tr("On", "Activado") : tr("Off", "Desactivado"))
                .font(.system(size: 12.5, weight: .semibold, design: .default))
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
                .font(.system(size: 13, weight: .bold, design: .default))
                .tracking(1.1)
                .textCase(.uppercase)
                .foregroundStyle(theme.textSecondary)
        }
    }

    private var footerBar: some View {
        HStack(spacing: 22) {
            ConsoleKeycapHint(key: "↑↓←→", label: tr("Navigate", "Navegar"), theme: theme)
            ConsoleKeycapHint(button: .a, label: tr("Select", "Seleccionar"), theme: theme, emphasized: true)
            ConsoleKeycapHint(button: .b, label: tr("Back to Hub", "Volver al Hub"), theme: theme)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .slumberMacOSPillSurface(theme: theme, fill: theme.surfacePanel)
    }
}
