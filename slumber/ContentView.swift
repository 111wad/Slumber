import SwiftUI

enum HubRoute: Equatable {
    case hub
    case settings
    case controllerSettings(returnToSettings: Bool)
    case packages
    case gamepadRadar(returnToSettings: Bool)
    case youtubeTV
}

struct ContentView: View {
    @State private var settings = AppSettingsStore()
    @State private var displayModeManager = DisplayModeManager()
    @State private var gamepadManager = GamepadManager()
    @State private var profileStore = ControllerProfileStore()
    @State private var windowController = WindowController()
    @State private var launcher = AppLauncherService()
    @State private var packageManager = PackageManagerService()
    @State private var accessibilityControl = AccessibilityControlService()
    @State private var youtubeController = YouTubeTVController()

    @State private var route: HubRoute = .hub
    @State private var hubFocusedIndex: Int = 0
    @State private var settingsFocusedItem: SettingsFocusItem = .paletteCarbonSalvia
    @State private var controllerSettingsFocusedItem: ControllerSettingsFocusItem = .openGamepad3D
    @State private var packagesFocusedItem: PackagesFocusItem = .plexHTPCPackage
    @State private var appOptionsItem: HubAppItem?
    @State private var appOptionsFocusedIndex: Int = 0
    @State private var isYouTubeOverlayVisible: Bool = false
    @State private var youtubeOverlaySelection: YouTubeOverlayOption = .returnToHub
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    @FocusState private var isRootFocused: Bool

    private var hubItems: [HubAppItem] {
        HubAppItem.combinedItems(customApps: packageManager.customApps)
    }

    private var activeDisplayMode: ActiveDisplayMode {
        displayModeManager.resolvedMode(for: settings.displayModePreference)
    }

    var body: some View {
        ZStack {
            switch route {
            case .hub:
                ZStack {
                    HubView(
                        items: hubItems,
                        focusedIndex: $hubFocusedIndex,
                        theme: settings.theme,
                        displayMode: activeDisplayMode,
                        gamepadManager: gamepadManager,
                        launcher: launcher,
                        packageManager: packageManager,
                        toastMessage: toastMessage,
                        onSelectItem: activateHubItem,
                        onOpenAppOptions: openAppOptions,
                        onOpenPackages: { openPackages(initialFocus: .plexHTPCPackage) },
                        onOpenSettings: openSettings,
                        onOpenRadar: { openControllerSettings(returnToSettings: false) }
                    )

                    if let optionsItem = appOptionsItem {
                        AppOptionsView(
                            item: optionsItem,
                            settings: settings,
                            packageManager: packageManager,
                            launcher: launcher,
                            accessibilityControl: accessibilityControl,
                            displayMode: activeDisplayMode,
                            focusedIndex: $appOptionsFocusedIndex,
                            onOpenApp: { activateHubItem(optionsItem) },
                            onClose: closeAppOptions
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.985)))

            case .settings:
                SettingsView(
                    settings: settings,
                    displayModeManager: displayModeManager,
                    accessibilityControl: accessibilityControl,
                    gamepadManager: gamepadManager,
                    profileStore: profileStore,
                    packageManager: packageManager,
                    isFullScreen: windowController.isFullScreen,
                    toastMessage: toastMessage,
                    focusedItem: $settingsFocusedItem,
                    onToggleFullScreen: { windowController.toggleFullScreen() },
                    onOpenControllerSettings: { openControllerSettings(returnToSettings: true) },
                    onShowToast: showToast,
                    onBack: returnToHub
                )
                .transition(.opacity.combined(with: .scale(scale: 1.015)))

            case .controllerSettings(let returnToSettings):
                ControllerSettingsView(
                    settings: settings,
                    gamepadManager: gamepadManager,
                    profileStore: profileStore,
                    focusedItem: $controllerSettingsFocusedItem,
                    backLabel: returnToSettings ? "Volver a Ajustes" : "Volver al Hub",
                    onOpenGamepad3D: { openRadar(returnToSettings: returnToSettings) },
                    onBack: {
                        if returnToSettings {
                            openSettings()
                        } else {
                            returnToHub()
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 1.015)))

            case .packages:
                PackagesView(
                    packageManager: packageManager,
                    launcher: launcher,
                    theme: settings.theme,
                    focusedItem: $packagesFocusedItem,
                    onBack: returnToHub
                )
                .transition(.opacity.combined(with: .scale(scale: 1.015)))

            case .gamepadRadar(let returnToSettings):
                GamepadRadarView(
                    manager: gamepadManager,
                    profileStore: profileStore,
                    theme: settings.theme,
                    backLabel: "Volver a Mandos",
                    onBack: {
                        openControllerSettings(returnToSettings: returnToSettings)
                    }
                )
                .transition(.opacity)

            case .youtubeTV:
                YouTubeTVView(
                    controller: youtubeController,
                    adBlockerEnabled: settings.youtubeAdBlockerEnabled,
                    theme: settings.theme,
                    isOverlayVisible: $isYouTubeOverlayVisible,
                    overlaySelection: $youtubeOverlaySelection,
                    onReturnToHub: returnToHub
                )
                .transition(.opacity)
            }
        }
        .frame(minWidth: 1000, minHeight: 640)
        .background(
            WindowConfiguratorView(
                controller: windowController,
                launchInFullScreen: settings.launchInFullScreen
            )
        )
        .preferredColorScheme(.dark)
        .focusable(route != .youtubeTV)
        .focusEffectDisabled()
        .focused($isRootFocused)
        .onAppear {
            isRootFocused = true
            configureServices()
        }
        .onChange(of: settings.captureHomeButton) { _, newValue in
            gamepadManager.captureHomeButton = newValue
        }
        .onChange(of: route) { _, newRoute in
            if newRoute == .youtubeTV {
                isRootFocused = false
            } else {
                isRootFocused = true
                if newRoute == .hub {
                    launcher.refreshInstalledApps()
                    packageManager.refreshLocalStatus()
                    displayModeManager.refreshDisplayState()
                    if hubFocusedIndex >= hubItems.count {
                        hubFocusedIndex = max(0, hubItems.count - 1)
                    }
                }
            }
        }
        .onKeyPress(.upArrow) {
            handleDirection(.up)
            return .handled
        }
        .onKeyPress(.downArrow) {
            handleDirection(.down)
            return .handled
        }
        .onKeyPress(.leftArrow) {
            handleDirection(.left)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            handleDirection(.right)
            return .handled
        }
        .onKeyPress(.return) {
            handleConfirm()
            return .handled
        }
        .onKeyPress(.space) {
            handleConfirm()
            return .handled
        }
        .onKeyPress(.escape) {
            handleEscape()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "fFxXyYsSpPoO")) { press in
            guard route != .youtubeTV else { return .ignored }
            let char = press.characters.lowercased()
            switch char {
            case "f":
                windowController.toggleFullScreen()
                return .handled
            case "x":
                if route == .hub && appOptionsItem == nil {
                    quickSwitchPalette()
                    return .handled
                }
                return .ignored
            case "y", "s":
                if route == .hub && appOptionsItem == nil {
                    openSettings()
                    return .handled
                }
                return .ignored
            case "p":
                if route == .hub && appOptionsItem == nil {
                    openPackages(initialFocus: .plexHTPCPackage)
                    return .handled
                }
                return .ignored
            case "o":
                if route == .hub && appOptionsItem == nil, hubItems.indices.contains(hubFocusedIndex) {
                    openAppOptions(hubItems[hubFocusedIndex])
                    return .handled
                }
                return .ignored
            default:
                return .ignored
            }
        }
    }

    private func configureServices() {
        gamepadManager.captureHomeButton = settings.captureHomeButton
        gamepadManager.onAction = { action in
            windowController.hideCursorForGamepad()
            handleGamepadAction(action)
        }
        gamepadManager.onBackgroundAction = { action in
            accessibilityControl.handleExternalMediaAppAction(action)
        }
        gamepadManager.onBackgroundSnapshot = { snapshot in
            accessibilityControl.updateRescueCursor(
                from: snapshot,
                isControlledAppFrontmost: launcher.isControlledMediaAppFrontmost
            )
        }
        gamepadManager.onGlobalReturnToHub = {
            launcher.bringSlumberToFront()
            returnToHub()
            showToast("De vuelta en Slumber")
        }
        gamepadManager.onGlobalToggleFullScreen = {
            accessibilityControl.toggleFrontmostAppFullScreen()
        }

        launcher.onPassthroughChange = { strictPassthrough in
            gamepadManager.isGlobalReturnChordEnabled = !strictPassthrough
        }
        launcher.onControlledMediaAppChange = { isControlledFrontmost in
            gamepadManager.isBackgroundForwardingEnabled = isControlledFrontmost
            if !isControlledFrontmost {
                accessibilityControl.updateRescueCursor(from: GamepadSnapshot(), isControlledAppFrontmost: false)
            }
        }
        launcher.onRequestAutoFullScreen = { bundleID in
            accessibilityControl.forceFullScreen(bundleIdentifier: bundleID)
        }

        packageManager.onAppsChanged = {
            launcher.refreshInstalledApps()
        }

        profileStore.onActiveProfileChanged = { profile in
            gamepadManager.applyProfile(profile)
            accessibilityControl.rescueCursorSpeed = profile.rescueCursorSpeed.pixelsPerTick
        }
        gamepadManager.onActiveControllerChanged = { controllerName in
            profileStore.selectProfile(forControllerName: controllerName)
        }
        profileStore.selectProfile(forControllerName: gamepadManager.activeControllerName)
    }

    // MARK: - Routing

    private func openAppOptions(_ item: HubAppItem) {
        appOptionsFocusedIndex = 0
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            appOptionsItem = item
        }
    }

    private func closeAppOptions() {
        packageManager.cancelPendingInstall()
        withAnimation(.easeOut(duration: 0.18)) {
            appOptionsItem = nil
        }
    }

    private func openSettings() {
        appOptionsItem = nil
        settingsFocusedItem = SettingsFocusItem.paletteItem(for: settings.selectedPalette)
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .settings
        }
    }

    private func openControllerSettings(returnToSettings: Bool) {
        appOptionsItem = nil
        controllerSettingsFocusedItem = .openGamepad3D
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .controllerSettings(returnToSettings: returnToSettings)
        }
    }

    private func openPackages(initialFocus: PackagesFocusItem) {
        appOptionsItem = nil
        packagesFocusedItem = initialFocus
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .packages
        }
    }

    private func openRadar(returnToSettings: Bool) {
        appOptionsItem = nil
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .gamepadRadar(returnToSettings: returnToSettings)
        }
    }

    private func openYouTubeTV() {
        appOptionsItem = nil
        switch settings.youtubeEnginePreference {
        case .integrated:
            isYouTubeOverlayVisible = false
            youtubeOverlaySelection = .returnToHub
            withAnimation(.easeInOut(duration: 0.24)) {
                route = .youtubeTV
            }

        case .braveTV:
            launcher.refreshInstalledApps()
            let outcome = launcher.launchBraveYouTubeTV(forceFullScreen: settings.forceExternalAppsFullScreen)
            handleLaunchOutcome(outcome, needsAccessibilityHint: settings.forceExternalAppsFullScreen)

        case .vacuumTube:
            launcher.refreshInstalledApps()
            if !launcher.isVacuumTubeInstalled {
                openPackages(initialFocus: .vacuumTubePackage)
                packageManager.statusBanner = "VacuumTube aún no está instalado. Pulsa A para descargarlo (con AdBlock + SponsorBlock + mando)."
                return
            }
            let outcome = launcher.launchVacuumTube(forceFullScreen: settings.forceExternalAppsFullScreen)
            handleLaunchOutcome(outcome, needsAccessibilityHint: settings.forceExternalAppsFullScreen)
        }
    }

    private func returnToHub() {
        appOptionsItem = nil
        isYouTubeOverlayVisible = false
        packageManager.cancelPendingInstall()
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .hub
        }
    }

    private func quickSwitchPalette() {
        withAnimation(.easeInOut(duration: 0.32)) {
            settings.togglePalette()
        }
        showToast("Paleta activa: \(settings.selectedPalette.displayName)")
    }

    private func activateHubItem(_ item: HubAppItem) {
        switch item.action {
        case .openSettings:
            openSettings()
        case .openPackages:
            openPackages(initialFocus: .plexHTPCPackage)
        case .openRadar:
            openControllerSettings(returnToSettings: false)
        case .openYouTubeTV:
            openYouTubeTV()
        case .launchCustomApp(let customApp):
            let outcome = launcher.launchCustomApp(
                customApp,
                forceFullScreen: settings.forceExternalAppsFullScreen
            )
            handleLaunchOutcome(outcome, needsAccessibilityHint: settings.forceExternalAppsFullScreen)
        case .launchExternal(let target):
            if target == .plex {
                launcher.refreshInstalledApps()
                if !launcher.isPlexHTPCInstalled {
                    openPackages(initialFocus: .plexHTPCPackage)
                    packageManager.statusBanner = "Plex HTPC no está instalado todavía (solo tienes Plex de escritorio sin mando). Pulsa A para descargar Plex HTPC oficial."
                    return
                }
            }

            if !launcher.isInstalled(target) {
                let focus: PackagesFocusItem = switch target {
                case .infuse: .infusePackage
                case .steamBigPicture: .steamPackage
                case .plex: .plexHTPCPackage
                }
                openPackages(initialFocus: focus)
                packageManager.statusBanner = "\(target.displayName) no está instalada. Puedes descargarla desde aquí."
                return
            }

            Task { @MainActor in
                let outcome = await launcher.launch(
                    target,
                    autoStartPlexServer: true,
                    forceFullScreen: settings.forceExternalAppsFullScreen
                )
                handleLaunchOutcome(
                    outcome,
                    needsAccessibilityHint: (target == .infuse || settings.forceExternalAppsFullScreen) && target != .steamBigPicture
                )
            }
        }
    }

    private func handleLaunchOutcome(_ outcome: LaunchOutcome, needsAccessibilityHint: Bool) {
        switch outcome {
        case .launched(let message):
            accessibilityControl.refreshPermissionStatus()
            if needsAccessibilityHint && !accessibilityControl.isAccessibilityGranted {
                showToast("Abierto · Activa Accesibilidad en Ajustes para pantalla completa forzada y mando en Infuse")
            } else {
                showToast(message)
            }
        case .notInstalled(let message), .failed(let message):
            showToast(message)
        }
    }

    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            toastMessage = message
        }
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(3400))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                toastMessage = nil
            }
        }
    }

    // MARK: - Input Handling

    private func handleGamepadAction(_ action: GamepadAction) {
        if case .gamepadRadar = route {
            return
        }

        if route == .youtubeTV {
            handleYouTubeGamepadAction(action)
            return
        }

        // Modal de confirmación de descarga (tanto en Paquetes como en Opciones de Plex)
        if packageManager.pendingConfirmation != nil {
            switch action {
            case .confirm:
                Task { await packageManager.confirmPendingInstall() }
            case .back:
                packageManager.cancelPendingInstall()
            default:
                break
            }
            return
        }

        // Modal de Opciones propias de la app desde el Hub
        if let optionsItem = appOptionsItem {
            handleAppOptionsAction(action, item: optionsItem)
            return
        }

        switch action {
        case .up:
            handleDirection(.up)
        case .down:
            handleDirection(.down)
        case .left:
            handleDirection(.left)
        case .right:
            handleDirection(.right)
        case .confirm:
            handleConfirm()
        case .back:
            switch route {
            case .settings, .packages:
                returnToHub()
            case .controllerSettings(let returnToSettings):
                if returnToSettings {
                    openSettings()
                } else {
                    returnToHub()
                }
            default:
                break
            }
        case .options:
            if route == .hub, hubItems.indices.contains(hubFocusedIndex) {
                openAppOptions(hubItems[hubFocusedIndex])
            }
        case .secondary:
            if route == .hub {
                quickSwitchPalette()
            }
        case .tertiary, .menu:
            switch route {
            case .hub:
                openSettings()
            case .settings, .packages, .controllerSettings:
                returnToHub()
            default:
                break
            }
        case .home:
            guard settings.captureHomeButton else { return }
            switch route {
            case .settings, .packages, .controllerSettings:
                returnToHub()
            case .hub:
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                    hubFocusedIndex = 0
                }
                showToast("Botón Home capturado por Slumber")
            default:
                break
            }
        case .leftShoulder, .rightShoulder, .share, .profile, .l4, .r4, .pl, .pr:
            break
        }
    }

    private func handleAppOptionsAction(_ action: GamepadAction, item: HubAppItem) {
        let count = appOptionCount(for: item)
        switch action {
        case .up:
            if appOptionsFocusedIndex > 0 {
                appOptionsFocusedIndex -= 1
            }
        case .down:
            if appOptionsFocusedIndex + 1 < count {
                appOptionsFocusedIndex += 1
            }
        case .confirm:
            performAppOption(for: item, index: appOptionsFocusedIndex)
        case .back, .options, .menu:
            closeAppOptions()
        default:
            break
        }
    }

    private func appOptionCount(for item: HubAppItem) -> Int {
        switch item.action {
        case .launchExternal(.plex), .openYouTubeTV: 4
        case .launchExternal(.infuse), .launchCustomApp: 3
        default: 1
        }
    }

    private func performAppOption(for item: HubAppItem, index: Int) {
        switch item.action {
        case .launchExternal(.plex):
            switch index {
            case 0: packageManager.togglePlexMediaServer()
            case 1: Task { await packageManager.refreshPlexLibraries() }
            case 2: Task { await packageManager.preparePackage(.plexMediaServer) }
            case 3: Task { await packageManager.preparePackage(.plexHTPC) }
            default: break
            }
        case .openYouTubeTV:
            switch index {
            case 0:
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.youtubeEnginePreference = settings.youtubeEnginePreference.next
                }
            case 1:
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.youtubeAdBlockerEnabled.toggle()
                }
            case 2:
                Task { await packageManager.preparePackage(.vacuumTube) }
            case 3:
                closeAppOptions()
                openYouTubeTV()
            default: break
            }
        case .launchExternal(.infuse):
            switch index {
            case 0:
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.forceExternalAppsFullScreen.toggle()
                }
            case 1:
                accessibilityControl.requestAccessibilityPermission()
            case 2:
                closeAppOptions()
                activateHubItem(item)
            default: break
            }
        case .launchCustomApp(let customApp):
            switch index {
            case 0:
                closeAppOptions()
                activateHubItem(item)
            case 1:
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.forceExternalAppsFullScreen.toggle()
                }
            case 2:
                packageManager.removeCustomApp(id: customApp.id)
                closeAppOptions()
            default: break
            }
        default:
            closeAppOptions()
            activateHubItem(item)
        }
    }

    private func handleYouTubeGamepadAction(_ action: GamepadAction) {
        if action == .menu || action == .options || action == .share || (action == .home && settings.captureHomeButton) {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                youtubeOverlaySelection = .returnToHub
                isYouTubeOverlayVisible.toggle()
            }
            if !isYouTubeOverlayVisible {
                youtubeController.focusWebView()
            }
            return
        }

        if isYouTubeOverlayVisible {
            switch action {
            case .left:
                let prev = max(0, youtubeOverlaySelection.rawValue - 1)
                if let option = YouTubeOverlayOption(rawValue: prev) {
                    youtubeOverlaySelection = option
                }
            case .right:
                let next = min(YouTubeOverlayOption.allCases.count - 1, youtubeOverlaySelection.rawValue + 1)
                if let option = YouTubeOverlayOption(rawValue: next) {
                    youtubeOverlaySelection = option
                }
            case .confirm:
                switch youtubeOverlaySelection {
                case .returnToHub:
                    returnToHub()
                case .reload:
                    isYouTubeOverlayVisible = false
                    youtubeController.reload()
                case .resume:
                    isYouTubeOverlayVisible = false
                    youtubeController.focusWebView()
                }
            case .back:
                isYouTubeOverlayVisible = false
                youtubeController.focusWebView()
            default:
                break
            }
            return
        }

        youtubeController.handleGamepadAction(action)
    }

    private func handleEscape() {
        if packageManager.pendingConfirmation != nil {
            packageManager.cancelPendingInstall()
            return
        }

        if appOptionsItem != nil {
            closeAppOptions()
            return
        }

        switch route {
        case .hub:
            if windowController.isFullScreen {
                windowController.toggleFullScreen()
            }
        case .settings, .packages:
            returnToHub()
        case .controllerSettings(let returnToSettings):
            if returnToSettings {
                openSettings()
            } else {
                returnToHub()
            }
        case .gamepadRadar(let returnToSettings):
            openControllerSettings(returnToSettings: returnToSettings)
        case .youtubeTV:
            if isYouTubeOverlayVisible {
                isYouTubeOverlayVisible = false
                youtubeController.focusWebView()
            }
        }
    }

    private func handleDirection(_ direction: GamepadDirection) {
        if let optionsItem = appOptionsItem {
            if direction == .up {
                handleAppOptionsAction(.up, item: optionsItem)
            } else if direction == .down {
                handleAppOptionsAction(.down, item: optionsItem)
            }
            return
        }

        switch route {
        case .hub:
            moveHubFocus(direction)
        case .settings:
            moveSettingsFocus(direction)
        case .controllerSettings:
            moveControllerSettingsFocus(direction)
        case .packages:
            movePackagesFocus(direction)
        case .gamepadRadar, .youtubeTV:
            break
        }
    }

    private func handleConfirm() {
        if packageManager.pendingConfirmation != nil {
            Task { await packageManager.confirmPendingInstall() }
            return
        }

        if let optionsItem = appOptionsItem {
            performAppOption(for: optionsItem, index: appOptionsFocusedIndex)
            return
        }

        switch route {
        case .hub:
            guard hubItems.indices.contains(hubFocusedIndex) else { return }
            activateHubItem(hubItems[hubFocusedIndex])
        case .settings:
            activateFocusedSetting()
        case .controllerSettings(let returnToSettings):
            activateFocusedControllerSetting(returnToSettings: returnToSettings)
        case .packages:
            activateFocusedPackage()
        case .gamepadRadar, .youtubeTV:
            break
        }
    }

    private func moveHubFocus(_ direction: GamepadDirection) {
        let count = hubItems.count
        guard count > 0 else { return }

        let columns = activeDisplayMode.hubColumnCount
        let row = hubFocusedIndex / columns
        let col = hubFocusedIndex % columns
        var nextIndex = hubFocusedIndex

        switch direction {
        case .left:
            if col > 0 { nextIndex = hubFocusedIndex - 1 }
        case .right:
            if col < columns - 1 && hubFocusedIndex + 1 < count { nextIndex = hubFocusedIndex + 1 }
        case .up:
            if row > 0 { nextIndex = hubFocusedIndex - columns }
        case .down:
            if hubFocusedIndex + columns < count { nextIndex = hubFocusedIndex + columns }
        }

        if nextIndex != hubFocusedIndex {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                hubFocusedIndex = nextIndex
            }
        }
    }

    private func moveSettingsFocus(_ direction: GamepadDirection) {
        let next: SettingsFocusItem = switch settingsFocusedItem {
        case .paletteCarbonSalvia:
            switch direction {
            case .right: .paletteIndigoSol
            case .down: .cycleDisplayMode
            case .left, .up: .paletteCarbonSalvia
            }
        case .paletteIndigoSol:
            switch direction {
            case .left: .paletteCarbonSalvia
            case .down: .cycleDisplayMode
            case .right, .up: .paletteIndigoSol
            }
        case .cycleDisplayMode:
            switch direction {
            case .up: SettingsFocusItem.paletteItem(for: settings.selectedPalette)
            case .down: .toggleLaunchFullScreen
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.displayModePreference = settings.displayModePreference.next
                    }
                    return .cycleDisplayMode
                }()
            }
        case .toggleLaunchFullScreen:
            switch direction {
            case .up: .cycleDisplayMode
            case .down: .toggleForceExternalFullScreen
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.launchInFullScreen.toggle()
                    }
                    return .toggleLaunchFullScreen
                }()
            }
        case .toggleForceExternalFullScreen:
            switch direction {
            case .up: .toggleLaunchFullScreen
            case .down: .toggleFullScreenNow
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.forceExternalAppsFullScreen.toggle()
                    }
                    return .toggleForceExternalFullScreen
                }()
            }
        case .toggleFullScreenNow:
            switch direction {
            case .up: .toggleForceExternalFullScreen
            case .down: .requestAccessibility
            case .left, .right: .toggleFullScreenNow
            }
        case .requestAccessibility:
            switch direction {
            case .up: .toggleFullScreenNow
            case .down: .openControllerSettings
            case .left, .right: .requestAccessibility
            }
        case .openControllerSettings:
            switch direction {
            case .up: .requestAccessibility
            case .down: .syncToICloud
            case .left, .right: .openControllerSettings
            }
        case .syncToICloud:
            switch direction {
            case .up: .openControllerSettings
            case .down: .importFromICloud
            case .left, .right: .syncToICloud
            }
        case .importFromICloud:
            switch direction {
            case .up: .syncToICloud
            case .down: .exportManualJSON
            case .left, .right: .importFromICloud
            }
        case .exportManualJSON:
            switch direction {
            case .up: .importFromICloud
            case .down: .importManualJSON
            case .left, .right: .exportManualJSON
            }
        case .importManualJSON:
            switch direction {
            case .up: .exportManualJSON
            case .down: .revealICloudFolder
            case .left, .right: .importManualJSON
            }
        case .revealICloudFolder:
            switch direction {
            case .up: .importManualJSON
            case .down, .left, .right: .revealICloudFolder
            }
        }

        if next != settingsFocusedItem {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settingsFocusedItem = next
            }
        }
    }

    private func activateFocusedSetting() {
        switch settingsFocusedItem {
        case .paletteCarbonSalvia:
            withAnimation(.easeInOut(duration: 0.32)) {
                settings.selectedPalette = .carbonSalvia
            }
        case .paletteIndigoSol:
            withAnimation(.easeInOut(duration: 0.32)) {
                settings.selectedPalette = .indigoSol
            }
        case .cycleDisplayMode:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.displayModePreference = settings.displayModePreference.next
            }
        case .toggleLaunchFullScreen:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.launchInFullScreen.toggle()
            }
        case .toggleForceExternalFullScreen:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.forceExternalAppsFullScreen.toggle()
            }
        case .toggleFullScreenNow:
            windowController.toggleFullScreen()
        case .requestAccessibility:
            accessibilityControl.requestAccessibilityPermission()
        case .openControllerSettings:
            openControllerSettings(returnToSettings: true)
        case .syncToICloud:
            let message = profileStore.exportToICloudDrive(
                settings: settings,
                customApps: packageManager.customApps
            )
            showToast(message)
        case .importFromICloud:
            let message = profileStore.importFromICloudDrive(
                into: settings,
                packageManager: packageManager
            )
            showToast(message)
        case .exportManualJSON:
            if let message = profileStore.exportJSONWithSavePanel(
                settings: settings,
                customApps: packageManager.customApps
            ) {
                showToast(message)
            }
        case .importManualJSON:
            if let message = profileStore.importJSONWithOpenPanel(
                into: settings,
                packageManager: packageManager
            ) {
                showToast(message)
            }
        case .revealICloudFolder:
            profileStore.revealICloudFolderInFinder()
        }
    }

    private func moveControllerSettingsFocus(_ direction: GamepadDirection) {
        let next: ControllerSettingsFocusItem = switch controllerSettingsFocusedItem {
        case .openGamepad3D:
            direction == .down ? .cycleDeadzone : .openGamepad3D
        case .cycleDeadzone:
            switch direction {
            case .up: .openGamepad3D
            case .down: .cycleRescueCursorSpeed
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        profileStore.cycleActiveDeadzone()
                    }
                    return .cycleDeadzone
                }()
            }
        case .cycleRescueCursorSpeed:
            switch direction {
            case .up: .cycleDeadzone
            case .down: .toggleCaptureHomeButton
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        profileStore.cycleActiveRescueCursorSpeed()
                    }
                    return .cycleRescueCursorSpeed
                }()
            }
        case .toggleCaptureHomeButton:
            switch direction {
            case .up: .cycleRescueCursorSpeed
            case .down: .toggleCaptureHomeButton
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.captureHomeButton.toggle()
                    }
                    return .toggleCaptureHomeButton
                }()
            }
        }

        if next != controllerSettingsFocusedItem {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                controllerSettingsFocusedItem = next
            }
        }
    }

    private func activateFocusedControllerSetting(returnToSettings: Bool) {
        switch controllerSettingsFocusedItem {
        case .openGamepad3D:
            openRadar(returnToSettings: returnToSettings)
        case .cycleDeadzone:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                profileStore.cycleActiveDeadzone()
            }
        case .cycleRescueCursorSpeed:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                profileStore.cycleActiveRescueCursorSpeed()
            }
        case .toggleCaptureHomeButton:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.captureHomeButton.toggle()
            }
        }
    }

    private func movePackagesFocus(_ direction: GamepadDirection) {
        let next: PackagesFocusItem = switch packagesFocusedItem {
        case .checkUpdates:
            direction == .down ? .plexHTPCPackage : .checkUpdates
        case .plexHTPCPackage:
            switch direction {
            case .up: .checkUpdates
            case .down: .vacuumTubePackage
            case .left, .right: .plexHTPCPackage
            }
        case .vacuumTubePackage:
            switch direction {
            case .up: .plexHTPCPackage
            case .down: .youtubePackage
            case .left, .right: .vacuumTubePackage
            }
        case .youtubePackage:
            switch direction {
            case .up: .vacuumTubePackage
            case .down: .infusePackage
            case .left, .right: .youtubePackage
            }
        case .infusePackage:
            switch direction {
            case .up: .youtubePackage
            case .down: .steamPackage
            case .left, .right: .infusePackage
            }
        case .steamPackage:
            switch direction {
            case .up: .infusePackage
            case .down: .addCustomApp
            case .left, .right: .steamPackage
            }
        case .addCustomApp:
            direction == .up ? .steamPackage : .addCustomApp
        }

        if next != packagesFocusedItem {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                packagesFocusedItem = next
            }
        }
    }

    private func activateFocusedPackage() {
        switch packagesFocusedItem {
        case .checkUpdates:
            Task { await packageManager.checkForUpdates() }
        case .plexHTPCPackage:
            Task { await packageManager.preparePackage(.plexHTPC) }
        case .vacuumTubePackage:
            Task { await packageManager.preparePackage(.vacuumTube) }
        case .youtubePackage:
            Task { await packageManager.preparePackage(.youtubeTV) }
        case .infusePackage:
            Task { await packageManager.preparePackage(.infuse) }
        case .steamPackage:
            Task { await packageManager.preparePackage(.steam) }
        case .addCustomApp:
            packageManager.addCustomAppWithPanel()
        }
    }
}

#Preview {
    ContentView()
}
