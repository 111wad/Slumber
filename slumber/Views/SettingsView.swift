import SwiftUI

enum SettingsFocusItem: Equatable, Hashable, Sendable {
    case cycleLanguage
    case palette(SlumberPalette)
    case toggleAnimatedBackdrops
    case cycleDisplayMode
    case cycleSlumberScreen
    case toggleScreenMirroring
    case toggleLaunchFullScreen
    case toggleFullScreenNow
    case requestAccessibility
    case openControllerSettings
    case cycleControllerLayout
    case openControllerModels
    case restartControllerDetection
    case toggleNotifications
    case chooseInstallDirectory
    case resetInstallDirectory
    case exportManualJSON
    case importManualJSON
    case cycleUpdateFrequency
    case checkForUpdatesNow
    case installUpdate
    /// A project in Credits, by its ID.
    case credit(String)

    static func paletteItem(for palette: SlumberPalette) -> SettingsFocusItem {
        .palette(palette)
    }

    /// Rows below the theme grid, top to bottom. Up and down follow this order, so a new row only has to be added here.
    static func rowsBelowThemes(hasCustomFolder: Bool, hasUpdate: Bool) -> [SettingsFocusItem] {
        var rows: [SettingsFocusItem] = [
            .toggleAnimatedBackdrops,
            .cycleDisplayMode,
            .cycleSlumberScreen,
            .toggleScreenMirroring,
            .toggleLaunchFullScreen,
            .toggleFullScreenNow,
            .requestAccessibility,
            .openControllerSettings,
            .cycleControllerLayout,
            .openControllerModels,
            .restartControllerDetection,
            .toggleNotifications,
            .chooseInstallDirectory,
        ]
        if hasCustomFolder { rows.append(.resetInstallDirectory) }
        rows += [.exportManualJSON, .importManualJSON, .cycleUpdateFrequency, .checkForUpdatesNow]
        if hasUpdate { rows.append(.installUpdate) }
        rows += CreditedProject.all.map { .credit($0.id) }
        return rows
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
    let models: ControllerModelsController
    let isFullScreen: Bool
    let toastMessage: String?
    @Binding var focusedItem: SettingsFocusItem
    let onToggleFullScreen: () -> Void
    let onOpenControllerSettings: () -> Void
    let onOpenControllerModels: () -> Void
    let onShowToast: (String) -> Void
    let onBack: () -> Void
    @Environment(\.slumberTopSafeInset) private var topSafeInset
    /// How many sections exist. The first ones fill the window; building them all at once would delay the transition.
    @State private var builtSections = 2
    private static let sectionCount = 8

    private var theme: SlumberTheme {
        settings.theme
    }

    private var activeDisplayMode: ActiveDisplayMode {
        displayModeManager.resolvedMode(for: settings.displayModePreference)
    }

    var body: some View {
        ZStack {
            // Fills the window. The backdrop is in `ContentView`.
            Color.clear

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
                            if builtSections > 2 { windowSection }
                            if builtSections > 3 { controllerSection }
                            if builtSections > 4 { storageSection }
                            if builtSections > 5 { backupSection }
                            if builtSections > 6 { updatesSection }
                            if builtSections > 7 { creditsSection }
                        }
                        .frame(maxWidth: 980, alignment: .leading)
                        .padding(.horizontal, 44)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: focusedItem) { _, target in
                        guard builtSections < Self.sectionCount else {
                            withAnimation(.easeOut(duration: 0.22)) {
                                proxy.scrollTo(target, anchor: .center)
                            }
                            return
                        }
                        // The focus moved before the whole screen was built: its row may not exist until the next pass.
                        builtSections = Self.sectionCount
                        Task {
                            withAnimation(.easeOut(duration: 0.22)) {
                                proxy.scrollTo(focusedItem, anchor: .center)
                            }
                        }
                    }
                }

                Spacer(minLength: 10)

                if let toastMessage {
                    SlumberToast(message: toastMessage, theme: theme)
                        .padding(.bottom, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                footerBar
                    .padding(.horizontal, 52)
                    .padding(.bottom, 24)
            }

            if models.isPresented {
                ControllerModelsView(models: models, theme: theme)
                    .zIndex(20)
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .onAppear {
            accessibilityControl.refreshPermissionStatus()
            displayModeManager.refreshDisplayState()
        }
        .task {
            // Once the transition ends, the rest of the screen a section at a time, and what needs the disk.
            guard (try? await Task.sleep(for: .slumberScreenTransition)) != nil else { return }
            while builtSections < Self.sectionCount {
                builtSections += 1
                guard (try? await Task.sleep(for: .milliseconds(30))) != nil else { return }
            }
            packageManager.refreshInstallDirectoryStatus()
            await ThemePreviewStore.shared.prepare()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            packageManager.refreshInstallDirectoryStatus()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            packageManager.refreshInstallDirectoryStatus()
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
                        "Language, themes, display mode, permissions, and controllers · Per-app options for Plex or YouTube open with \(buttonName(.menu)) on each tile",
                        "Idioma, paletas, modo de pantalla, permisos y mandos · Los ajustes propios de Plex o YouTube están con \(buttonName(.menu)) sobre cada app"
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

            SlumberGrid(columns: Self.paletteColumnCount, spacing: 16, rowSpacing: 16) {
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
                        "Moves the backdrop of the animated themes (paused in the background or with Reduce Motion)",
                        "Mueve el fondo de los temas animados (se pausa en segundo plano o con Reducir movimiento)"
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
                if let preview = ThemePreviewStore.shared.images[palette] {
                    Image(nsImage: preview)
                        .resizable()
                } else {
                    previewTheme.backgroundBase
                }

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
            .frame(height: ThemePreviewStore.size.height)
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
                    title: tr("Slumber Screen", "Pantalla de Slumber"),
                    subtitle: slumberScreenSubtitle,
                    systemImage: "display.2",
                    focusTarget: .cycleSlumberScreen,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.cyclePreferredScreen()
                        }
                    }
                ) {
                    actionCapsule(
                        title: slumberScreenLabel,
                        isFocused: focusedItem == .cycleSlumberScreen
                    )
                }
                .id(SettingsFocusItem.cycleSlumberScreen)

                SlumberHairlineDivider(theme: theme)

                settingsRow(
                    title: tr("Screens: Extend or Mirror", "Pantallas: extender o duplicar"),
                    subtitle: screenMirroringSubtitle,
                    systemImage: displayModeManager.arrangement == .mirrored ? "rectangle.on.rectangle" : "rectangle.split.2x1",
                    focusTarget: .toggleScreenMirroring,
                    action: {
                        onShowToast(displayModeManager.toggleMirroring())
                    }
                ) {
                    actionCapsule(
                        title: screenMirroringLabel,
                        isFocused: focusedItem == .toggleScreenMirroring
                    )
                }
                .id(SettingsFocusItem.toggleScreenMirroring)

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

    private var isPreferredScreenDisconnected: Bool {
        guard let id = settings.preferredScreenID else { return false }
        return !displayModeManager.screenOptions.contains { $0.id == id }
    }

    private var slumberScreenLabel: String {
        guard let id = settings.preferredScreenID else {
            _ = displayModeManager.screenOptions // Refresh the name when displays change.
            let automaticName = SlumberScreens.automaticScreen().localizedName
            return tr("Automatic (\(automaticName))", "Automática (\(automaticName))")
        }
        if let option = displayModeManager.screenOptions.first(where: { $0.id == id }) {
            return option.name
        }
        let savedName = settings.preferredScreenName ?? tr("Saved screen", "Pantalla guardada")
        return tr("\(savedName) · Not connected", "\(savedName) · No conectada")
    }

    private var screenMirroringLabel: String {
        switch displayModeManager.arrangement {
        case .single: tr("One screen", "Una pantalla")
        case .extended: tr("Extend", "Extender")
        case .mirrored: tr("Mirror", "Duplicar")
        }
    }

    private var screenMirroringSubtitle: String {
        switch displayModeManager.arrangement {
        case .single:
            tr("Connect the TV or a monitor to choose how screens are used", "Conecta la tele o un monitor para elegir cómo se usan las pantallas")
        case .extended:
            tr(
                "Each screen shows its own content · Slumber runs on its own screen",
                "Cada pantalla muestra su propio contenido · Slumber va en su pantalla"
            )
        case .mirrored:
            tr(
                "Every screen shows the same image · The Mac's main display stays the source",
                "Todas las pantallas muestran lo mismo · La pantalla principal del Mac sigue siendo la fuente"
            )
        }
    }

    private var slumberScreenSubtitle: String {
        if displayModeManager.arrangement == .mirrored {
            return tr(
                "Screens are mirrored: the Hub and every app show on all of them",
                "Las pantallas están duplicadas: el Hub y todas las apps se ven en todas"
            )
        }
        if isPreferredScreenDisconnected {
            let fallbackName = SlumberScreens.automaticScreen().localizedName
            return tr(
                "Using \(fallbackName) until it is connected again",
                "Usando \(fallbackName) hasta que se vuelva a conectar"
            )
        }
        return tr(
            "The Hub, the Quick Menu and every app it opens use this screen, even if it is not the Mac's main display",
            "El Hub, el Menú rápido y todo lo que abre usan esta pantalla, aunque no sea la principal del Mac"
        )
    }

    private var controllerSection: some View {
        let connected = gamepadManager.connectedControllers
        let controllerSubtitle: String
        if connected.isEmpty {
            controllerSubtitle = tr(
                "3D viewer, settings for each controller, deadzone, rescue cursor, and Home button · No controller connected",
                "Visor 3D, ajustes de cada mando, zona muerta, puntero y botón Home · Sin mando conectado"
            )
        } else {
            let wiredWord = tr("wired", "cable")
            let summary = connected.map { c in
                if let b = c.battery { return "\(c.shortName) (\(b.percentage)%)" }
                if c.isWired { return "\(c.shortName) (\(wiredWord))" }
                return c.shortName
            }.joined(separator: " · ")
            controllerSubtitle = tr("Connected (\(connected.count)): \(summary)", "Conectados (\(connected.count)): \(summary)")
        }

        let accessibilitySubtitle = accessibilityControl.isAccessibilityGranted
            ? tr(
                "Granted · Forced full screen, \(buttonName(.r3)) shortcut, and Infuse controller + rescue cursor active",
                "Concedido · Pantalla completa forzada, atajo \(buttonName(.r3)) y mando + puntero de rescate en Infuse activos"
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
                    title: tr("3D Controller Models", "Modelos 3D de mandos"),
                    subtitle: controllerModelsSubtitle,
                    systemImage: "rotate.3d",
                    focusTarget: .openControllerModels,
                    action: onOpenControllerModels
                ) {
                    actionCapsule(title: tr("Choose", "Elegir"), isFocused: focusedItem == .openControllerModels)
                }
                .id(SettingsFocusItem.openControllerModels)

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
                    title: tr("Notifications in the Quick Menu", "Notificaciones en el Menú rápido"),
                    subtitle: settings.notificationsEnabled
                        ? tr("Shows notifications from your messaging and social apps", "Muestra las notificaciones de tus apps de mensajes y redes sociales")
                        : tr("Hidden from the Quick Menu, and Slumber does not read them", "Ocultas en el Menú rápido, y Slumber no las lee"),
                    systemImage: settings.notificationsEnabled ? "bell.fill" : "bell.slash.fill",
                    focusTarget: .toggleNotifications,
                    action: {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                            settings.notificationsEnabled.toggle()
                        }
                    }
                ) {
                    consoleTogglePill(isOn: settings.notificationsEnabled)
                }
                .id(SettingsFocusItem.toggleNotifications)
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    private var controllerModelsSubtitle: String {
        let store = models.store
        if store.isDownloading { return tr("Downloading…", "Descargando…") }
        let names = store.downloadable.map(\.name).joined(separator: ", ")
        guard !store.downloadedIDs.isEmpty else { return tr("Optional downloads: \(names)", "Descargas opcionales: \(names)") }
        let (count, total, size) = (store.downloadedIDs.count, store.downloadable.count, ControllerModelStore.sizeText(store.downloadedSize))
        return tr("\(count) of \(total) downloaded · \(size)", "\(count) de \(total) descargados · \(size)")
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

    private var backupSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Full Backup (JSON)", "Copia completa (JSON)"), systemImage: "externaldrive.fill")

            VStack(spacing: 2) {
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
                        "Restores a slumber-config.json file (compatible with v1–v4 backups)",
                        "Restaura un archivo slumber-config.json (compatible con copias v1–v4)"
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
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)
        }
    }

    // MARK: - Updates

    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Slumber Updates", "Actualizaciones de Slumber"), systemImage: "arrow.triangle.2.circlepath")

            VStack(spacing: 2) {
                settingsRow(
                    title: tr("Check for Slumber Updates Automatically", "Buscar actualizaciones de Slumber automáticamente"),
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
                    title: tr("Check for Slumber Updates Now", "Buscar actualizaciones de Slumber ahora"),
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

    private var creditsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(tr("Credits", "Créditos"), systemImage: "heart.fill")

            VStack(spacing: 2) {
                ForEach(CreditedProject.all) { project in
                    let focusTarget = SettingsFocusItem.credit(project.id)
                    settingsRow(
                        title: project.title,
                        subtitle: "\(project.author) · \(project.license)",
                        systemImage: project.systemImage,
                        iconImage: project.packageID?.bundledIcon,
                        focusTarget: focusTarget,
                        action: { NSWorkspace.shared.open(project.url) }
                    ) {
                        actionCapsule(title: project.site, isFocused: focusedItem == focusTarget)
                    }
                    .id(focusTarget)
                }
            }
            .padding(6)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: 22)

            Text(
                tr(
                    "Thanks to everyone behind these projects. All names and logos belong to their owners, and are used only to identify each app and controller. Slumber is not affiliated with any of them.",
                    "Gracias a quienes hacen estos proyectos. Todos los nombres y logos son de sus dueños y solo se usan para identificar cada app y cada mando. Slumber no está afiliado a ninguno."
                )
            )
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, 6)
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
            .slumberInstantFocusColor(isFocused)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .slumberMacOSPillSurface(theme: theme, isEmphasized: isFocused)
    }

    private func settingsRow<Trailing: View>(
        title: String,
        subtitle: String,
        systemImage: String,
        iconImage: NSImage? = nil,
        focusTarget: SettingsFocusItem,
        action: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let isFocused = focusedItem == focusTarget
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return HStack(spacing: 16) {
            if let iconImage {
                Image(nsImage: iconImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Image(systemName: systemImage)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(isFocused ? theme.activeBadgeForeground : theme.textPrimary)
                    .slumberMacOSIconBadge(theme: theme, size: 40, cornerRadius: 11, isFocused: isFocused)
            }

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
