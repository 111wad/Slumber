import AppKit
import CoreGraphics
import Foundation
import SwiftUI

enum HubRoute: Equatable {
    case hub
    case settings
    case controllerSettings(returnToSettings: Bool)
    case packages
    case gamepadRadar(returnToSettings: Bool)
    case youtubeTV
    case spotify
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAppActive: Bool = NSApplication.shared.isActive
    @State private var settings = AppSettingsStore()
    @State private var displayModeManager = DisplayModeManager()
    @State private var gamepadManager = GamepadManager()
    @State private var profileStore = ControllerProfileStore()
    @State private var windowController = WindowController()
    @State private var launcher = AppLauncherService()
    @State private var packageManager = PackageManagerService()
    @State private var updateService = SlumberUpdateService()
    @State private var accessibilityControl = AccessibilityControlService()
    @State private var mediaControl = SystemMediaControlService()
    @State private var audioOutput = AudioOutputService()
    @State private var networkMonitor = NetworkStatusMonitor()
    @State private var macBatteryMonitor = MacBatteryMonitor()
    @State private var youtubeController = YouTubeTVController()
    @State private var spotifyService = SpotifyService()
    @State private var spotifyUI = SpotifyConsoleController()

    @State private var route: HubRoute = .hub
    @State private var isShowingSplash: Bool = true
    @State private var hubFocusedIndex: Int = 0
    @State private var isQuitButtonFocused: Bool = false
    @State private var isShowingQuitConfirmation: Bool = false
    @State private var quitConfirmSelectedQuit: Bool = false
    @State private var detectionModalFocusedIndex: Int = 0
    @State private var onboarding = OnboardingGuideController()
    @State private var settingsFocusedItem: SettingsFocusItem = .palette(.carbonSalvia)
    @State private var packagesFocusedItem: PackagesFocusItem = .vacuumTubePackage
    @State private var appOptionsItem: HubAppItem?
    @State private var appOptionsFocusedIndex: Int = 0
    @State private var reorderingItemID: String?
    @State private var reorderBackupOrder: [String] = []
    @State private var reorderBackupPinned: [String] = []

    // State for the Yuzu-style editor (Controller Settings)
    @State private var mapperScopeKey: String = ControllerBindingScope.globalKey
    @State private var mapperFocusedButton: MappableControllerButton = .l3
    @State private var mapperPickerButton: MappableControllerButton?
    @State private var mapperPickerSelection: ControllerPickerChoice = .action(.none)
    @State private var isMapperCapturingButton: Bool = false

    // Floating Quick Menu overlay (`NSPanel` over any external app or Slumber)
    @State private var quickMenuState = QuickMenuViewState()
    @State private var quickMenuPanel = QuickMenuPanelController()
    @State private var quickMenuExternalApp: NSRunningApplication?
    @State private var quickMenuDisplayID: CGDirectDisplayID?
    @State private var quickMenuRefreshTask: Task<Void, Never>?

    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>?

    @FocusState private var isRootFocused: Bool

    private var hubItems: [HubAppItem] {
        settings.orderedHubItems(from: HubAppItem.combinedItems(customApps: packageManager.customApps))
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
                        pinnedItemIDs: Set(settings.pinnedHubItemIDs),
                        reorderingItemID: reorderingItemID,
                        focusedIndex: $hubFocusedIndex,
                        isQuitButtonFocused: $isQuitButtonFocused,
                        theme: settings.theme,
                        displayMode: activeDisplayMode,
                        gamepadManager: gamepadManager,
                        audioOutput: audioOutput,
                        networkMonitor: networkMonitor,
                        macBatteryMonitor: macBatteryMonitor,
                        launcher: launcher,
                        packageManager: packageManager,
                        spontrolHubIcon: settings.spontrolHubIcon,
                        toastMessage: toastMessage,
                        onSelectItem: activateHubItem,
                        onOpenAppOptions: openAppOptions,
                        onStartReordering: beginHubReorder,
                        onMoveItemToIndex: { itemID, targetIndex in
                            if let newIndex = settings.moveHubItemToIndex(
                                itemID,
                                to: targetIndex,
                                orderedItems: hubItems,
                                dockCount: activeDisplayMode.hubColumnCount
                            ) {
                                hubFocusedIndex = newIndex
                            }
                        },
                        onFinishReordering: commitHubReorder,
                        onCancelReordering: cancelHubReorder,
                        onOpenPackages: { openPackages(initialFocus: .vacuumTubePackage) },
                        onOpenSettings: openSettings,
                        onOpenRadar: { openControllerSettings(returnToSettings: false) },
                        onRequestQuit: requestQuitSlumber
                    )

                    if let optionsItem = appOptionsItem {
                        AppOptionsView(
                            item: optionsItem,
                            settings: settings,
                            packageManager: packageManager,
                            launcher: launcher,
                            accessibilityControl: accessibilityControl,
                            displayMode: activeDisplayMode,
                            orderedHubItems: hubItems,
                            focusedIndex: $appOptionsFocusedIndex,
                            onOpenApp: { activateHubItem(optionsItem) },
                            onHubItemsReordered: { newIndex, message in
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                    hubFocusedIndex = newIndex
                                }
                                showToast(message)
                            },
                            onStartReordering: beginHubReorder,
                            onClose: closeAppOptions
                        )
                        .zIndex(25)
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
                    updateService: updateService,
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
                    customApps: packageManager.customApps,
                    selectedScopeKey: $mapperScopeKey,
                    focusedButton: $mapperFocusedButton,
                    pickerButton: $mapperPickerButton,
                    pickerSelection: $mapperPickerSelection,
                    isCapturingButton: $isMapperCapturingButton,
                    backLabel: returnToSettings
                        ? tr("Back to Settings", "Volver a Ajustes")
                        : tr("Back to Hub", "Volver al Hub"),
                    onOpenFullScreen3D: { openRadar(returnToSettings: returnToSettings) },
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
                    backLabel: tr("Back to Controllers", "Volver a Mandos"),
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
                    isOverlayVisible: quickMenuState.isVisible,
                    onOpenQuickMenu: { openQuickMenu(forExternalApp: nil, startInAudioList: false) },
                    onReturnToHub: returnToHub
                )
                .transition(.opacity)

            case .spotify:
                SpotifyConsoleView(
                    service: spotifyService,
                    ui: spotifyUI,
                    settings: settings,
                    launcher: launcher,
                    displayMode: activeDisplayMode,
                    onReturnToHub: returnToHub,
                    onOpenQuickMenu: { openQuickMenu(forExternalApp: nil, startInAudioList: false) }
                )
                .transition(.opacity)
            }

            if packageManager.isShowingDetectionModal, let trigger = packageManager.appDetectionTrigger {
                AppDetectionModalView(
                    packageManager: packageManager,
                    trigger: trigger,
                    theme: settings.theme,
                    focusedIndex: $detectionModalFocusedIndex,
                    onSelectPackage: { packageID in
                        Task { await packageManager.preparePackage(packageID) }
                    },
                    onOpenPackages: {
                        withAnimation(.easeOut(duration: 0.18)) {
                            packageManager.dismissDetectionModal(markVersionSeen: true)
                        }
                        openPackages(initialFocus: .vacuumTubePackage)
                    },
                    onContinue: {
                        withAnimation(.easeOut(duration: 0.18)) {
                            packageManager.dismissDetectionModal(markVersionSeen: true)
                        }
                        if route != .hub {
                            returnToHub()
                        }
                    }
                )
                .zIndex(30)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }

            if onboarding.isPresented {
                OnboardingGuideView(
                    guide: onboarding,
                    theme: settings.theme,
                    language: settings.appLanguage,
                    isAccessibilityGranted: accessibilityControl.isAccessibilityGranted
                )
                .zIndex(35)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }

            if isShowingQuitConfirmation {
                QuitSlumberModalView(
                    theme: settings.theme,
                    selectedQuit: $quitConfirmSelectedQuit,
                    onCancel: {
                        withAnimation(.easeOut(duration: 0.16)) {
                            isShowingQuitConfirmation = false
                        }
                    },
                    onConfirmQuit: {
                        NSApplication.shared.terminate(nil)
                    }
                )
                .zIndex(40)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if isShowingSplash {
                SlumberSplashView(theme: settings.theme) {
                    withAnimation(.easeOut(duration: 0.24)) {
                        isShowingSplash = false
                    }
                    syncHubLongPressState()
                }
                .zIndex(50)
                .transition(.opacity)
            }
        }
        .frame(minWidth: 1000, minHeight: 640)
        .ignoresSafeArea(.all, edges: .all)
        .background(
            WindowConfiguratorView(
                controller: windowController,
                launchInFullScreen: settings.launchInFullScreen
            )
        )
        .preferredColorScheme(settings.theme.isLight ? .light : .dark)
        .environment(\.locale, settings.appLanguage.locale)
        .environment(\.slumberTopSafeInset, windowController.topSafeInset)
        .environment(\.slumberAnimationsEnabled, settings.animatedBackdropsEnabled && isAppActive && !reduceMotion)
        .task {
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didBecomeActiveNotification) {
                isAppActive = true
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didResignActiveNotification) {
                isAppActive = false
            }
        }
        .focusable((route != .youtubeTV && !(route == .spotify && spotifyUI.isEditingTextField)) || quickMenuState.isVisible)
        .focusEffectDisabled()
        .focused($isRootFocused)
        .onAppear {
            isRootFocused = true
            configureServices()
        }
        .onChange(of: settings.preferredScreenID) { _, _ in
            windowController.moveToSlumberScreen()
            displayModeManager.refreshDisplayState()
        }
        .onChange(of: settings.captureHomeButton) { _, newValue in
            gamepadManager.captureHomeButton = newValue
        }
        .onChange(of: settings.steamHomeButtonBehavior) { _, newValue in
            gamepadManager.steamHomeButtonBehavior = newValue
        }
        .onChange(of: settings.updateCheckFrequency) { _, frequency in
            updateService.startAutomaticChecks(frequency: frequency)
        }
        .onChange(of: settings.infuseGyroMouseEnabled) { _, enabled in
            gamepadManager.infuseGyroMouseEnabled = enabled
            accessibilityControl.isInfuseGyroMouseEnabled = enabled
            if !enabled {
                accessibilityControl.updateInfuseGyroMouse(from: nil)
            }
        }
        .onChange(of: accessibilityControl.isAccessibilityGranted) { _, granted in
            launcher.refreshVacuumTubeStatus(accessibilityGranted: granted)
        }
        .onChange(of: route) { _, newRoute in
            switch newRoute {
            case .gamepadRadar, .controllerSettings:
                gamepadManager.isControllerTesterActive = true
            default:
                gamepadManager.isControllerTesterActive = false
            }
            gamepadManager.isInSlumberNavigationMenu = (newRoute != .youtubeTV) || quickMenuState.isVisible
            gamepadManager.isSpotifyConsoleActive = (newRoute == .spotify)
            networkMonitor.isHubVisibleAndActive = (newRoute == .hub) && NSApplication.shared.isActive

            if newRoute == .youtubeTV {
                isRootFocused = quickMenuState.isVisible
            } else if newRoute == .spotify {
                isRootFocused = !spotifyUI.isEditingTextField
            } else {
                isRootFocused = true
                if newRoute == .hub {
                    launcher.refreshInstalledApps()
                    packageManager.refreshLocalStatus()
                    displayModeManager.refreshDisplayState()
                    networkMonitor.refreshMetrics()
                    macBatteryMonitor.refresh()
                    audioOutput.refreshDevices(forceBatteryRefresh: true)
                    if hubFocusedIndex >= hubItems.count {
                        hubFocusedIndex = max(0, hubItems.count - 1)
                    }
                } else if reorderingItemID != nil {
                    reorderingItemID = nil
                }
                syncHubLongPressState()
            }
        }
        .onChange(of: quickMenuState.isVisible) { _, visible in
            gamepadManager.isQuickMenuActive = visible
            gamepadManager.isInSlumberNavigationMenu = (route != .youtubeTV) || visible
            if route == .youtubeTV {
                isRootFocused = visible
            }
            syncHubLongPressState()
        }
        .onChange(of: isQuitButtonFocused) { _, _ in syncHubLongPressState() }
        .onChange(of: isShowingQuitConfirmation) { _, _ in syncHubLongPressState() }
        .onChange(of: settings.isIntegratedYouTubeInstalled) { _, installed in
            packageManager.setIntegratedYouTubeInstalled(installed)
            if !installed && settings.youtubeEnginePreference == .integrated {
                settings.youtubeEnginePreference = nil
            }
        }
        .onChange(of: settings.isSpotifyModuleInstalled) { _, installed in
            packageManager.setSpotifyModuleInstalled(installed)
        }
        .onChange(of: settings.spotifyClientID) { _, newID in
            spotifyService.setClientID(newID)
        }
        .onChange(of: settings.spotifyLocalModeEnabled) { _, enabled in
            spotifyService.isLocalModeEnabled = enabled
        }
        .onChange(of: settings.customPackageInstallDirectoryPath) { _, newPath in
            packageManager.customInstallDirectoryPath = newPath
            launcher.customInstallDirectoryPath = newPath
            launcher.refreshInstalledApps()
            packageManager.refreshLocalStatus()
        }
        .onChange(of: packageManager.isShowingDetectionModal) { _, showing in
            if showing {
                let firstMissing = packageManager.initialScanEntries.firstIndex(where: { !$0.isInstalled })
                detectionModalFocusedIndex = firstMissing ?? (packageManager.initialScanEntries.count + 1)
            }
            syncHubLongPressState()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            networkMonitor.isHubVisibleAndActive = (route == .hub)
            launcher.refreshVacuumTubeStatus(accessibilityGranted: accessibilityControl.isAccessibilityGranted)
            if packageManager.isShowingDetectionModal {
                launcher.refreshInstalledApps()
                packageManager.refreshLocalStatus()
            }
            if (route != .youtubeTV && !(route == .spotify && spotifyUI.isEditingTextField)) || quickMenuState.isVisible {
                isRootFocused = true
            }
            if route == .spotify {
                spotifyService.setConsoleVisible(true)
            }
            if route == .hub {
                networkMonitor.refreshMetrics()
                macBatteryMonitor.refresh()
                audioOutput.refreshDevices(forceBatteryRefresh: true)
            }
            audioOutput.startPeriodicRefresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            networkMonitor.isHubVisibleAndActive = false
            spotifyService.setConsoleVisible(false)
            audioOutput.stopPeriodicRefresh()
        }
        .onKeyPress(.upArrow) {
            guard !(route == .spotify && spotifyUI.isEditingTextField) else { return .ignored }
            handleDirection(.up)
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard !(route == .spotify && spotifyUI.isEditingTextField) else { return .ignored }
            handleDirection(.down)
            return .handled
        }
        .onKeyPress(.leftArrow) {
            guard !(route == .spotify && spotifyUI.isEditingTextField) else { return .ignored }
            handleDirection(.left)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard !(route == .spotify && spotifyUI.isEditingTextField) else { return .ignored }
            handleDirection(.right)
            return .handled
        }
        .onKeyPress(.return) {
            guard !(route == .spotify && spotifyUI.isEditingTextField) else { return .ignored }
            handleConfirm()
            return .handled
        }
        .onKeyPress(.space) {
            guard !(route == .spotify && spotifyUI.isEditingTextField) else { return .ignored }
            handleConfirm()
            return .handled
        }
        .onKeyPress(.escape) {
            guard !(route == .spotify && spotifyUI.isEditingTextField) else { return .ignored }
            handleEscape()
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "fFxXyYsSpPoO")) { press in
            guard route != .youtubeTV,
                  route != .spotify,
                  !isShowingQuitConfirmation,
                  !packageManager.isShowingDetectionModal,
                  !onboarding.isPresented else { return .ignored }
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
                    openPackages(initialFocus: .vacuumTubePackage)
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
        configureUpdates()
        gamepadManager.captureHomeButton = settings.captureHomeButton
        gamepadManager.infuseGyroMouseEnabled = settings.infuseGyroMouseEnabled
        accessibilityControl.isInfuseGyroMouseEnabled = settings.infuseGyroMouseEnabled
        gamepadManager.onAction = { action in
            windowController.hideCursorForGamepad()
            if isShowingSplash {
                withAnimation(.easeOut(duration: 0.20)) {
                    isShowingSplash = false
                }
                syncHubLongPressState()
                return
            }
            handleGamepadAction(action)
        }
        gamepadManager.onConfirmLongPress = {
            windowController.hideCursorForGamepad()
            beginHubReorderFocused()
        }
        gamepadManager.onBackgroundAction = { action in
            accessibilityControl.handleExternalMediaAppAction(
                action,
                isVacuumTubeManaged: launcher.isVacuumTubeManagedActive
            )
        }
        gamepadManager.onBackgroundSnapshot = { snapshot in
            accessibilityControl.updateRescueCursor(
                from: snapshot,
                isControlledAppFrontmost: launcher.isRescueCursorAppFrontmost && !quickMenuState.isVisible
            )
        }
        gamepadManager.onGyroMotion = { sample in
            accessibilityControl.updateInfuseGyroMouse(from: sample)
        }
        gamepadManager.steamHomeButtonBehavior = settings.steamHomeButtonBehavior
        gamepadManager.isSteamVisibleInFront = {
            launcher.isSteamSessionVisibleInFront()
        }
        gamepadManager.onSteamHomeReturn = {
            hideQuickMenuPanel()
            launcher.bringSlumberToFront()
            returnToHub()
            showToast(tr("Back in Slumber · Steam is still open", "De vuelta en Slumber · Steam sigue abierto"))
        }
        gamepadManager.onSystemAction = { action in
            handleSystemControlAction(action)
        }
        gamepadManager.onQuickMenuAction = { action in
            handleQuickMenuAction(action)
        }
        gamepadManager.onRequestAutoActivateSlumber = {
            launcher.bringSlumberToFront()
        }
        gamepadManager.activeBindingScopeProvider = {
            ControllerBindingScope.activeScopeKey(
                isInYouTubeTV: route == .youtubeTV && NSApplication.shared.isActive,
                frontmostBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            )
        }
        launcher.onFocusRestored = {
            if route != .youtubeTV || quickMenuState.isVisible {
                isRootFocused = true
            }
        }

        launcher.onPassthroughChange = { strictPassthrough in
            gamepadManager.setSteamPassthroughActive(strictPassthrough)
            if strictPassthrough {
                hideQuickMenuPanel()
                NSApplication.shared.hide(nil)
            }
        }
        launcher.onSteamSessionEnded = {
            Task { _ = await gamepadManager.restartControllerDetection() }
        }
        launcher.onControllerInputSuspensionChange = { isSuspended in
            gamepadManager.setControllerInputSuspended(isSuspended)
        }
        gamepadManager.setSteamPassthroughActive(launcher.isStrictPassthroughActive)
        gamepadManager.setControllerInputSuspended(launcher.isStrictPassthroughActive)
        if launcher.isStrictPassthroughActive {
            hideQuickMenuPanel()
            NSApplication.shared.hide(nil)
        }
        launcher.onControlledMediaAppChange = { isControlledFrontmost in
            gamepadManager.isBackgroundForwardingEnabled = isControlledFrontmost
            if !launcher.isRescueCursorAppFrontmost {
                accessibilityControl.stopRescueCursor()
            }
        }
        launcher.onPrepareExternalWindow = { bundleID, fullScreen in
            accessibilityControl.prepareExternalWindow(bundleIdentifier: bundleID, fullScreen: fullScreen)
        }

        packageManager.setIntegratedYouTubeInstalled(settings.isIntegratedYouTubeInstalled)
        packageManager.setSpotifyModuleInstalled(settings.isSpotifyModuleInstalled)
        spotifyService.setClientID(settings.spotifyClientID)
        spotifyService.onRequestWakeAudioReceiver = { [weak launcher, weak settings] in
            guard let launcher, let settings else { return nil }
            launcher.refreshInstalledApps()
            return launcher.launchSpotifyAudioReceiverInfo(preference: settings.spotifyAudioReceiver)
        }
        spotifyService.onRequestWakeFallbackReceiver = { [weak launcher, weak settings] in
            guard let launcher, let settings, settings.spotifyAudioReceiver == nil else { return nil }
            return launcher.launchSpotifyAudioReceiverInfo(preference: nil, skipSpotifast: true)
        }
        spotifyService.isLocalModeEnabled = settings.spotifyLocalModeEnabled
        spotifyService.onRequestLaunchOfficialSpotify = { [weak launcher] in
            guard let launcher else { return nil }
            launcher.refreshInstalledApps()
            return launcher.launchSpotifyAudioReceiverInfo(preference: .spotify)
        }
        spotifyService.onSignedIn = { [weak settings] in
            settings?.spotifyLocalModeEnabled = false
        }
        packageManager.customInstallDirectoryPath = settings.customPackageInstallDirectoryPath
        launcher.customInstallDirectoryPath = settings.customPackageInstallDirectoryPath
        launcher.refreshInstalledApps()
        packageManager.refreshLocalStatus()
        packageManager.onAppsChanged = {
            launcher.refreshInstalledApps()
            launcher.refreshVacuumTubeStatus(accessibilityGranted: accessibilityControl.isAccessibilityGranted)
        }
        packageManager.onIntegratedYouTubeChanged = { installed in
            settings.isIntegratedYouTubeInstalled = installed
            if !installed && settings.youtubeEnginePreference == .integrated {
                settings.youtubeEnginePreference = nil
            }
        }
        packageManager.onSpotifyModuleChanged = { installed in
            settings.isSpotifyModuleInstalled = installed
        }
        packageManager.onPackageInstalled = { packageID in
            guard settings.youtubeEnginePreference == nil else { return }
            switch packageID {
            case .vacuumTube: settings.youtubeEnginePreference = .vacuumTube
            case .youtubeTV: settings.youtubeEnginePreference = .integrated
            case .braveTV: settings.youtubeEnginePreference = .braveTV
            default: break
            }
        }

        profileStore.onActiveProfileChanged = { profile in
            gamepadManager.applyProfile(profile)
            accessibilityControl.rescueCursorSpeed = profile.rescueCursorSpeed.pixelsPerTick
        }
        gamepadManager.onActiveControllerChanged = { controllerName in
            profileStore.selectProfile(forControllerName: controllerName)
        }
        profileStore.selectProfile(forControllerName: gamepadManager.activeControllerName)
        accessibilityControl.refreshPermissionStatus()
        launcher.refreshVacuumTubeStatus(accessibilityGranted: accessibilityControl.isAccessibilityGranted)
        macBatteryMonitor.refresh()
        audioOutput.refreshDevices(forceBatteryRefresh: true)
        audioOutput.startPeriodicRefresh()
        syncHubLongPressState()

        configureOnboarding()
        if !settings.hasCompletedOnboarding {
            presentOnboarding()
        } else if let trigger = packageManager.pendingStartupDetectionTrigger {
            presentDetection(trigger)
        }
    }

    // MARK: - Quick Start Guide

    private func configureOnboarding() {
        onboarding.currentLanguage = { settings.appLanguage }
        onboarding.onSelectLanguage = { language in
            withAnimation(.easeInOut(duration: 0.2)) {
                settings.appLanguage = language
            }
        }
        onboarding.isAccessibilityGranted = {
            accessibilityControl.refreshPermissionStatus()
            return accessibilityControl.isAccessibilityGranted
        }
        onboarding.onRequestAccessibility = {
            accessibilityControl.requestAccessibilityPermission()
        }
        onboarding.onClose = { finished in
            settings.hasCompletedOnboarding = true
            syncHubLongPressState()
            isRootFocused = true
            // Finishing leads to the app picker; skipping keeps the old first-launch behavior.
            let trigger = packageManager.pendingStartupDetectionTrigger ?? (finished ? .manual : nil)
            guard let trigger else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                presentDetection(trigger)
            }
            // The modal is up now: turn the Hub's hold-A reorder back off before the button is released.
            syncHubLongPressState()
        }
    }

    /// Shows the app detection modal. On the first launch it also searches for package updates once.
    private func presentDetection(_ trigger: AppDetectionTrigger) {
        launcher.refreshInstalledApps()
        packageManager.presentDetectionModal(trigger: trigger)
        if trigger == .firstLaunch {
            Task { await packageManager.checkForUpdates() }
        }
    }

    private func presentOnboarding() {
        appOptionsItem = nil
        hideQuickMenuPanel()
        if packageManager.isShowingDetectionModal {
            packageManager.dismissDetectionModal(markVersionSeen: false)
        }
        if route != .hub {
            returnToHub()
        }
        accessibilityControl.refreshPermissionStatus()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
            onboarding.present()
        }
        syncHubLongPressState()
    }

    // MARK: - Routing

    private func syncHubLongPressState() {
        gamepadManager.isHubConfirmLongPressEnabled = (
            route == .hub
                && !isShowingSplash
                && appOptionsItem == nil
                && reorderingItemID == nil
                && !isQuitButtonFocused
                && !quickMenuState.isVisible
                && !isShowingQuitConfirmation
                && !packageManager.isShowingDetectionModal
                && !onboarding.isPresented
        )
    }

    private func beginHubReorderFocused() {
        guard route == .hub,
              appOptionsItem == nil,
              !isQuitButtonFocused,
              hubItems.indices.contains(hubFocusedIndex) else {
            return
        }
        beginHubReorder(for: hubItems[hubFocusedIndex])
    }

    private func beginHubReorder(for item: HubAppItem) {
        reorderBackupOrder = settings.hubItemOrder.isEmpty ? hubItems.map(\.id) : settings.hubItemOrder
        reorderBackupPinned = settings.pinnedHubItemIDs
        appOptionsItem = nil
        isQuitButtonFocused = false
        if let idx = hubItems.firstIndex(where: { $0.id == item.id }) {
            hubFocusedIndex = idx
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            reorderingItemID = item.id
        }
        syncHubLongPressState()
    }

    private func commitHubReorder() {
        guard let itemID = reorderingItemID else { return }
        let currentItems = hubItems
        let title = currentItems.first(where: { $0.id == itemID })?.title ?? "App"
        let idx = currentItems.firstIndex(where: { $0.id == itemID }) ?? hubFocusedIndex
        let isPinned = idx < activeDisplayMode.hubColumnCount
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            reorderingItemID = nil
        }
        syncHubLongPressState()
        showToast(
            isPinned
                ? tr("\(title) pinned to Dock (#\(idx + 1))", "\(title) fijada en el Dock (#\(idx + 1))")
                : tr("\(title) moved to position #\(idx + 1)", "\(title) movida a la posición #\(idx + 1)")
        )
    }

    private func cancelHubReorder() {
        guard reorderingItemID != nil else { return }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            settings.restoreHubOrder(order: reorderBackupOrder, pinned: reorderBackupPinned)
            reorderingItemID = nil
        }
        syncHubLongPressState()
        showToast(tr("Reordering cancelled", "Reordenación cancelada"))
    }

    private func openAppOptions(_ item: HubAppItem) {
        if reorderingItemID != nil {
            reorderingItemID = nil
        }
        appOptionsFocusedIndex = 0
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            appOptionsItem = item
        }
        syncHubLongPressState()
    }

    private func closeAppOptions() {
        packageManager.cancelPendingInstall()
        withAnimation(.easeOut(duration: 0.18)) {
            appOptionsItem = nil
        }
        syncHubLongPressState()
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
        mapperPickerButton = nil
        isMapperCapturingButton = false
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

    private func requestQuitSlumber() {
        appOptionsItem = nil
        quitConfirmSelectedQuit = false
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            isShowingQuitConfirmation = true
        }
    }

    private func openSpotify() {
        appOptionsItem = nil
        isQuitButtonFocused = false
        launcher.refreshInstalledApps()
        guard settings.isSpotifyModuleInstalled else {
            openPackages(initialFocus: .spotifyModulePackage)
            packageManager.statusBanner = tr(
                "Spontrol isn't preinstalled. Press \(buttonName(.a)) to enable it (\(PackageManagerService.spontrolSizeText), nothing to download · works with Spotify Free and Premium).",
                "Spontrol no está instalado de fábrica. Pulsa \(buttonName(.a)) para activarlo (\(PackageManagerService.spontrolSizeText), sin descargas · funciona con Spotify Free y Premium)."
            )
            return
        }
        hideQuickMenuPanel()
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .spotify
        }
    }

    private func openYouTubeTV() {
        appOptionsItem = nil
        isQuitButtonFocused = false
        launcher.refreshInstalledApps()

        let resolvedEngine: YouTubeEnginePreference
        if let chosen = settings.youtubeEnginePreference {
            resolvedEngine = chosen
        } else if launcher.isVacuumTubeInstalled {
            resolvedEngine = .vacuumTube
            settings.youtubeEnginePreference = .vacuumTube
        } else if settings.isIntegratedYouTubeInstalled {
            resolvedEngine = .integrated
            settings.youtubeEnginePreference = .integrated
        } else if launcher.isBraveInstalled {
            resolvedEngine = .braveTV
            settings.youtubeEnginePreference = .braveTV
        } else {
            openPackages(initialFocus: .vacuumTubePackage)
            packageManager.statusBanner = tr(
                "No YouTube option is installed yet. Choose and install your preferred one (VacuumTube recommended).",
                "Ninguna opción de YouTube está instalada todavía. Elige e instala la que prefieras (recomendamos VacuumTube)."
            )
            return
        }

        switch resolvedEngine {
        case .integrated:
            guard settings.isIntegratedYouTubeInstalled else {
                openPackages(initialFocus: .youtubePackage)
                packageManager.statusBanner = tr(
                    "Integrated YouTube isn't enabled yet. Press \(buttonName(.a)) to enable it (0 MB extra) or choose VacuumTube / Brave TV.",
                    "El módulo YouTube Integrado no está instalado. Pulsa \(buttonName(.a)) para activarlo (0 MB extra) o elige VacuumTube / Brave TV."
                )
                return
            }
            hideQuickMenuPanel()
            withAnimation(.easeInOut(duration: 0.24)) {
                route = .youtubeTV
            }

        case .braveTV:
            guard launcher.isBraveInstalled else {
                openPackages(initialFocus: .braveTVPackage)
                packageManager.statusBanner = tr(
                    "Brave Browser isn't installed. Press \(buttonName(.a)) to install it or choose VacuumTube / Integrated YouTube.",
                    "Brave Browser no está instalado. Pulsa \(buttonName(.a)) para instalarlo o elige VacuumTube / YouTube Integrado."
                )
                return
            }
            let outcome = launcher.launchBraveYouTubeTV(forceFullScreen: settings.forceExternalAppsFullScreen)
            handleLaunchOutcome(outcome, needsAccessibilityHint: settings.forceExternalAppsFullScreen)

        case .vacuumTube:
            if !launcher.isVacuumTubeInstalled {
                openPackages(initialFocus: .vacuumTubePackage)
                packageManager.statusBanner = tr(
                    "VacuumTube (recommended) isn't installed yet. Press \(buttonName(.a)) to download it, or choose Integrated YouTube / Brave TV.",
                    "VacuumTube (recomendado) no está instalado todavía. Pulsa \(buttonName(.a)) para descargarlo, o elige YouTube Integrado / Brave TV."
                )
                return
            }
            Task { @MainActor in
                accessibilityControl.refreshPermissionStatus()
                let outcome = await launcher.launchVacuumTube(
                    forceFullScreen: settings.forceExternalAppsFullScreen,
                    accessibilityGranted: accessibilityControl.isAccessibilityGranted
                )
                handleLaunchOutcome(outcome, needsAccessibilityHint: true)
            }
        }
    }

    private func returnToHub() {
        appOptionsItem = nil
        isQuitButtonFocused = false
        hideQuickMenuPanel()
        mapperPickerButton = nil
        isMapperCapturingButton = false
        packageManager.cancelPendingInstall()
        withAnimation(.easeInOut(duration: 0.24)) {
            route = .hub
        }
        isRootFocused = true
    }

    private func quickSwitchPalette() {
        withAnimation(.easeInOut(duration: 0.32)) {
            settings.togglePalette()
        }
        showToast(tr("Active theme: \(settings.selectedPalette.displayName)", "Tema activo: \(settings.selectedPalette.displayName)"))
    }

    private func activateHubItem(_ item: HubAppItem) {
        switch item.action {
        case .openSettings:
            openSettings()
        case .openPackages:
            openPackages(initialFocus: .vacuumTubePackage)
        case .openRadar:
            openControllerSettings(returnToSettings: false)
        case .openYouTubeTV:
            openYouTubeTV()
        case .openSpotify:
            openSpotify()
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
                    packageManager.statusBanner = tr(
                        "Plex HTPC isn't installed yet (only desktop Plex without gamepad support was found). Press \(buttonName(.a)) to download official Plex HTPC.",
                        "Plex HTPC no está instalado todavía (solo tienes Plex de escritorio sin mando). Pulsa \(buttonName(.a)) para descargar Plex HTPC oficial."
                    )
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
                packageManager.statusBanner = tr(
                    "\(target.displayName) isn't installed. You can download it here.",
                    "\(target.displayName) no está instalada. Puedes descargarla desde aquí."
                )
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
                showToast(
                    tr(
                        "Launched · Enable Accessibility in Settings for forced full screen and controller support in Infuse",
                        "Abierto · Activa Accesibilidad en Ajustes para pantalla completa forzada y mando en Infuse"
                    )
                )
            } else {
                showToast(message)
            }
        case .notInstalled(let message), .failed(let message):
            showToast(message)
        }
    }

    /// GitHub release checks: toast when an automatic check finds a new version, and the result of an install restart.
    private func configureUpdates() {
        updateService.onUpdateFound = { release in
            showToast(tr(
                "Slumber \(release.version) is available · Settings → Slumber Updates",
                "Slumber \(release.version) está disponible · Ajustes → Actualizaciones de Slumber"
            ))
        }
        updateService.startAutomaticChecks(frequency: settings.updateCheckFrequency)
        if let message = updateService.consumeInstallResultMessage() {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                showToast(message)
            }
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

        // Floating Quick Menu (YouTube TV or external app)
        if quickMenuState.isVisible {
            handleQuickMenuAction(action)
            return
        }

        // Action dropdown inside the Yuzu-style editor
        if let pickerBtn = mapperPickerButton, case .controllerSettings = route {
            handleMapperPickerAction(action, for: pickerBtn)
            return
        }

        // Quick start guide (first launch or Settings → Quick Start Guide)
        if onboarding.isPresented && !isShowingQuitConfirmation {
            onboarding.handle(action)
            return
        }

        if route == .youtubeTV {
            handleYouTubeGamepadAction(action)
            return
        }

        if route == .spotify {
            spotifyUI.handleAction(action, service: spotifyService, gridColumns: 4, onReturnToHub: returnToHub)
            return
        }

        // Confirmation modal for closing Slumber
        if isShowingQuitConfirmation {
            switch action {
            case .left:
                quitConfirmSelectedQuit = false
            case .right:
                quitConfirmSelectedQuit = true
            case .confirm:
                if quitConfirmSelectedQuit {
                    NSApplication.shared.terminate(nil)
                } else {
                    withAnimation(.easeOut(duration: 0.16)) {
                        isShowingQuitConfirmation = false
                    }
                }
            case .back, .menu:
                withAnimation(.easeOut(duration: 0.16)) {
                    isShowingQuitConfirmation = false
                }
            default:
                break
            }
            return
        }

        // Download confirmation modal (Packages, Options, or detection window)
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

        // App detection window (first launch, after an update, or opened manually)
        if packageManager.isShowingDetectionModal {
            handleDetectionModalAction(action)
            return
        }

        // App-specific Options modal from the Hub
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
            case .hub:
                if reorderingItemID != nil {
                    cancelHubReorder()
                } else {
                    requestQuitSlumber()
                }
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
        case .options, .secondary:
        // Managed exclusively through editable assignments in the controller profile (no double triggering).
            break
        case .tertiary:
            // In the Yuzu-style editor (where assignments are paused), Y activates "Detect Button."
            if case .controllerSettings = route {
                isMapperCapturingButton.toggle()
            }
        case .menu:
            // Inside the controller editor (assignments paused), Menu returns to the Hub.
            if case .controllerSettings = route {
                returnToHub()
            }
        case .home:
            guard settings.captureHomeButton else { return }
            guard profileStore.activeProfile.action(for: .home) == .none else { return }
            switch route {
            case .settings, .packages, .controllerSettings:
                returnToHub()
            case .hub:
                withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                    hubFocusedIndex = 0
                }
                showToast(tr("Home button captured by Slumber", "Botón Home capturado por Slumber"))
            default:
                break
            }
        case .leftShoulder, .rightShoulder, .leftTrigger, .rightTrigger, .rightStickClick, .share, .profile, .l4, .r4, .pl, .pr:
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
        case .left:
            if item.action == .openSpotify && appOptionsFocusedIndex == Self.spontrolHubIconOptionIndex {
                settings.cycleSpontrolHubIcon(step: -1, available: launcher.availableSpontrolHubIcons)
                return
            }
            let coverIdx = appOptionsFocusedIndex - baseAppOptionCount(for: item)
            let rows = HubCoverStore.shared.optionRows(for: item.id)
            if rows.indices.contains(coverIdx), case .select(let appearance) = rows[coverIdx] {
                HubCoverStore.shared.cycleCover(for: item.id, appearance: appearance, step: -1)
            }
        case .right:
            if item.action == .openSpotify && appOptionsFocusedIndex == Self.spontrolHubIconOptionIndex {
                settings.cycleSpontrolHubIcon(step: 1, available: launcher.availableSpontrolHubIcons)
                return
            }
            let coverIdx = appOptionsFocusedIndex - baseAppOptionCount(for: item)
            let rows = HubCoverStore.shared.optionRows(for: item.id)
            if rows.indices.contains(coverIdx), case .select(let appearance) = rows[coverIdx] {
                HubCoverStore.shared.cycleCover(for: item.id, appearance: appearance, step: 1)
            }
        case .confirm:
            performAppOption(for: item, index: appOptionsFocusedIndex)
        case .back, .options, .menu:
            closeAppOptions()
        default:
            break
        }
    }

    private func baseAppOptionCount(for item: HubAppItem) -> Int {
        nativeAppOptionCount(for: item) + 2
    }

    /// Row of Spontrol's App Options that picks its Hub icon (same order as `AppOptionsView`).
    private static let spontrolHubIconOptionIndex = 3

    private func nativeAppOptionCount(for item: HubAppItem) -> Int {
        switch item.action {
        case .launchExternal(.plex): launcher.isPlexHTPCInstalled ? 5 : 4
        case .openSpotify: 5
        case .openYouTubeTV, .launchExternal(.infuse): 4
        case .launchExternal(.steamBigPicture): 2
        case .launchCustomApp: 3
        default: 1
        }
    }

    private func appOptionCount(for item: HubAppItem) -> Int {
        baseAppOptionCount(for: item) + HubCoverStore.shared.optionRows(for: item.id).count
    }

    private func performAppOption(for item: HubAppItem, index: Int) {
        let baseCount = baseAppOptionCount(for: item)
        let nativeCount = nativeAppOptionCount(for: item)
        let organizationIndex = index - nativeCount
        let dockCount = activeDisplayMode.hubColumnCount

        if organizationIndex == 0 {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                if let outcome = settings.togglePinInDock(
                    item.id,
                    orderedItems: hubItems,
                    dockCount: dockCount
                ) {
                    hubFocusedIndex = outcome.newIndex
                    if outcome.isPinned {
                        if let displaced = outcome.displacedTitle {
                            showToast(
                                tr(
                                    "\(item.title) pinned to Dock (#\(outcome.newIndex + 1)) · \(displaced) moved below",
                                    "\(item.title) fijada en el Dock (#\(outcome.newIndex + 1)) · \(displaced) pasó abajo"
                                )
                            )
                        } else {
                            showToast(
                                tr(
                                    "\(item.title) pinned to Dock (#\(outcome.newIndex + 1))",
                                    "\(item.title) fijada en el Dock (#\(outcome.newIndex + 1))"
                                )
                            )
                        }
                    } else {
                        showToast(tr("\(item.title) unpinned from Dock", "\(item.title) quitada del Dock"))
                    }
                }
            }
            return
        }
        if organizationIndex == 1 {
            closeAppOptions()
            beginHubReorder(for: item)
            return
        }

        let coverIdx = index - baseCount
        let coverRows = HubCoverStore.shared.optionRows(for: item.id)
        if coverRows.indices.contains(coverIdx) {
            switch coverRows[coverIdx] {
            case .add(let appearance):
                HubCoverStore.shared.pickCover(for: item.id, title: item.title, appearance: appearance)
            case .select(let appearance):
                HubCoverStore.shared.cycleCover(for: item.id, appearance: appearance, step: 1)
            case .delete(let appearance):
                HubCoverStore.shared.deleteActiveCover(for: item.id, appearance: appearance)
                appOptionsFocusedIndex = max(0, min(appOptionsFocusedIndex - 1, appOptionCount(for: item) - 1))
            }
            return
        }
        switch item.action {
        case .launchExternal(.plex):
            switch index {
            case 0: packageManager.togglePlexMediaServer()
            case 1: Task { await packageManager.refreshPlexLibraries() }
            case 2: Task { await packageManager.preparePackage(.plexMediaServer) }
            case 3: Task { await packageManager.preparePackage(.plexHTPC) }
            case 4:
                closeAppOptions()
                Task { _ = await launcher.launch(.plex, autoStartPlexServer: false, forceFullScreen: false) }
            default: break
            }
        case .openYouTubeTV:
            switch index {
            case 0:
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.youtubeEnginePreference = settings.youtubeEnginePreference?.next ?? .vacuumTube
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
        case .openSpotify:
            switch index {
            case 0:
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.spotifyAudioReceiver = settings.spotifyAudioReceiver?.next ?? .spotifast
                }
            case 1:
                if launcher.isSpotifastInstalled {
                    closeAppOptions()
                    let outcome = launcher.launchSpotifyExternalApp(preference: .spotifast, forceFullScreen: settings.forceExternalAppsFullScreen)
                    handleLaunchOutcome(outcome, needsAccessibilityHint: settings.forceExternalAppsFullScreen)
                } else {
                    Task { await packageManager.preparePackage(.spotifast) }
                }
            case 2:
                Task { await packageManager.preparePackage(.spotifyModule) }
            case Self.spontrolHubIconOptionIndex:
                settings.cycleSpontrolHubIcon(step: 1, available: launcher.availableSpontrolHubIcons)
            case 4:
                closeAppOptions()
                openSpotify()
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
                guard accessibilityControl.isAccessibilityGranted else {
                    accessibilityControl.requestAccessibilityPermission()
                    return
                }
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.infuseGyroMouseEnabled.toggle()
                }
            case 3:
                closeAppOptions()
                activateHubItem(item)
            default: break
            }
        case .launchExternal(.steamBigPicture):
            switch index {
            case 0:
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.steamHomeButtonBehavior = settings.steamHomeButtonBehavior.next
                }
            case 1:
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
        if action == .options || (action == .home && settings.captureHomeButton) {
            openQuickMenu(forExternalApp: nil, startInAudioList: false)
            return
        }

        youtubeController.handleGamepadAction(action)
    }

    private func openQuickMenu(forExternalApp externalApp: NSRunningApplication?, startInAudioList: Bool) {
        guard !launcher.isStrictPassthroughActive else {
            hideQuickMenuPanel()
            return
        }
        audioOutput.refreshDevices(forceBatteryRefresh: true)
        mediaControl.refreshBrightness()
        gamepadManager.refreshActiveBattery()
        networkMonitor.refreshMetrics(forceSpeedTest: false)
        accessibilityControl.stopRescueCursor()
        quickMenuExternalApp = externalApp

        let externalName = externalApp?.localizedName
        let showSpotifyWidget = spotifyService.isAvailable && spotifyService.playback?.track != nil
        let showReload = (route == .youtubeTV && externalApp == nil)
        let showQuit = (externalApp != nil || route == .youtubeTV)
        let showReturnToHub = (route != .hub || externalApp != nil)
        let showQuitSlumber = (externalApp == nil && route == .hub)
        let isVacuumTubePendingRestart = (externalApp?.bundleIdentifier == AppLauncherService.vacuumTubeBundleID)
            && launcher.isVacuumTubeRestartNeeded

        if route == .youtubeTV && externalApp == nil {
            youtubeController.setQuickMenuOpen(true)
        }

        quickMenuState.title = externalName.map { "\($0) · Slumber" }
            ?? (route == .youtubeTV ? "YouTube TV · Slumber" : tr("Quick Menu · Slumber", "Menú rápido · Slumber"))
        if isVacuumTubePendingRestart {
            quickMenuState.subtitle = tr(
                "Launch YouTube from Slumber once to restart VacuumTube with clean gamepad handling",
                "Abre YouTube desde Slumber una vez para reiniciar VacuumTube con el mando limpio"
            )
        } else if let externalName {
            quickMenuState.subtitle = tr(
                "Overlay on \(externalName) · Gamepad, keyboard, or mouse",
                "Superpuesto sobre \(externalName) · Mando, teclado o ratón"
            )
        } else {
            quickMenuState.subtitle = tr(
                "Volume, brightness, audio output, and navigation",
                "Volumen, brillo, salida de audio y navegación"
            )
        }
        quickMenuState.quitAppLabel = externalName.map { tr("Quit \($0)", "Cerrar \($0)") }
            ?? tr("Close YouTube TV", "Cerrar YouTube TV")
        quickMenuState.options = QuickMenuOption.visibleOptions(
            showSpotifyWidget: showSpotifyWidget,
            showReload: showReload,
            showQuitApp: showQuit,
            showReturnToHub: showReturnToHub,
            showQuitSlumber: showQuitSlumber
        )
        quickMenuState.selectedOption = startInAudioList ? .audioOutput : .resume
        quickMenuState.isPickingAudioOutput = startInAudioList
        quickMenuState.selectedAudioIndex = audioOutput.outputDevices.firstIndex(where: { $0.id == audioOutput.activeDeviceID }) ?? 0
        quickMenuState.isVisible = true
        gamepadManager.isQuickMenuActive = true

        let anchorBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? Bundle.main.bundleIdentifier

        // Shows the floating NSPanel directly ABOVE the active app without changing Spaces,
        // and hides it automatically if the user switches apps or Spaces with the trackpad / ⌘Tab.
        let displayID = quickMenuPanel.show(
            anchorBundleID: anchorBundleID,
            onExternalDeactivate: {
                hideQuickMenuPanel()
            },
            onKeyAction: { keyAction in
                handleQuickMenuAction(keyAction)
            }
        ) {
            QuickExitMenuView(
                state: quickMenuState,
                audioOutput: audioOutput,
                mediaControl: mediaControl,
                gamepadManager: gamepadManager,
                networkMonitor: networkMonitor,
                spotifyService: spotifyService,
                settings: settings,
                onSelectOption: executeQuickMenuOption,
                onSpotifyPrevious: { Task { await spotifyService.previousTrack() } },
                onSpotifyPlayPause: { Task { await spotifyService.togglePlayPause() } },
                onSpotifyNext: { Task { await spotifyService.nextTrack() } },
                onSetVolume: { value in
                    audioOutput.setVolume(value)
                },
                onToggleMute: {
                    if !audioOutput.toggleMute() {
                        mediaControl.performMediaAction(.volumeMute)
                    }
                },
                onSetBrightness: { value in
                    mediaControl.setBrightness(value, for: quickMenuDisplayID)
                },
                onOpenAudioList: openQuickMenuAudioList,
                onCloseAudioList: {
                    withAnimation(.easeOut(duration: 0.16)) {
                        quickMenuState.isPickingAudioOutput = false
                    }
                },
                onSelectAudioDevice: { device in
                    _ = audioOutput.selectDevice(device)
                    withAnimation(.easeOut(duration: 0.16)) {
                        quickMenuState.isPickingAudioOutput = false
                    }
                    if NSApplication.shared.isActive {
                        showToast("Audio: \(device.name)")
                    }
                },
                onDismiss: dismissQuickMenu
            )
        }
        quickMenuDisplayID = displayID
        mediaControl.refreshBrightness(for: displayID)
        startQuickMenuLevelRefreshLoop()
        if spotifyService.isAvailable {
            Task { @MainActor in
                await spotifyService.refreshPlaybackState()
                guard quickMenuState.isVisible else { return }
                let hasTrack = spotifyService.playback?.track != nil
                let updated = QuickMenuOption.visibleOptions(
                    showSpotifyWidget: hasTrack,
                    showReload: showReload,
                    showQuitApp: showQuit,
                    showReturnToHub: showReturnToHub,
                    showQuitSlumber: showQuitSlumber
                )
                if updated != quickMenuState.options {
                    quickMenuState.options = updated
                    if !updated.contains(quickMenuState.selectedOption) {
                        quickMenuState.selectedOption = .resume
                    }
                }
            }
        }
    }

    private func startQuickMenuLevelRefreshLoop() {
        quickMenuRefreshTask?.cancel()
        quickMenuRefreshTask = Task { @MainActor in
            while !Task.isCancelled && quickMenuState.isVisible {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, quickMenuState.isVisible else { break }
                audioOutput.refreshVolume()
                mediaControl.refreshBrightness(for: quickMenuDisplayID)
            }
        }
    }

    private func openQuickMenuAudioList() {
        audioOutput.refreshDevices(forceBatteryRefresh: true)
        quickMenuState.selectedAudioIndex = audioOutput.outputDevices.firstIndex(where: { $0.id == audioOutput.activeDeviceID }) ?? 0
        withAnimation(.easeOut(duration: 0.16)) {
            quickMenuState.isPickingAudioOutput = true
        }
    }

    private func hideQuickMenuPanel() {
        quickMenuRefreshTask?.cancel()
        quickMenuRefreshTask = nil
        quickMenuDisplayID = nil
        quickMenuPanel.hide()
        if route == .youtubeTV {
            youtubeController.setQuickMenuOpen(false)
        }
        quickMenuState.isVisible = false
        quickMenuState.isPickingAudioOutput = false
        quickMenuExternalApp = nil
        gamepadManager.isQuickMenuActive = false
    }

    private func dismissQuickMenu() {
        let wasInYouTube = (route == .youtubeTV && quickMenuExternalApp == nil && NSApplication.shared.isActive)
        hideQuickMenuPanel()
        if wasInYouTube {
            youtubeController.focusWebView()
        }
    }

    private func handleQuickMenuAction(_ action: GamepadAction) {
        if quickMenuState.isPickingAudioOutput {
            let devices = audioOutput.outputDevices
            switch action {
            case .up:
                if quickMenuState.selectedAudioIndex > 0 {
                    quickMenuState.selectedAudioIndex -= 1
                }
            case .down:
                if quickMenuState.selectedAudioIndex + 1 < devices.count {
                    quickMenuState.selectedAudioIndex += 1
                }
            case .confirm:
                if devices.indices.contains(quickMenuState.selectedAudioIndex) {
                    let chosen = devices[quickMenuState.selectedAudioIndex]
                    _ = audioOutput.selectDevice(chosen)
                    withAnimation(.easeOut(duration: 0.16)) {
                        quickMenuState.isPickingAudioOutput = false
                    }
                    if NSApplication.shared.isActive {
                        showToast("Audio: \(chosen.name)")
                    }
                }
            case .back, .left:
                withAnimation(.easeOut(duration: 0.16)) {
                    quickMenuState.isPickingAudioOutput = false
                }
            case .options, .menu:
                dismissQuickMenu()
            default:
                break
            }
            return
        }

        let options = quickMenuState.options
        guard let idx = options.firstIndex(of: quickMenuState.selectedOption) else {
            quickMenuState.selectedOption = options.first ?? .resume
            return
        }

        let step: Float = 1.0 / 16.0
        switch action {
        case .up:
            if idx > 0 { quickMenuState.selectedOption = options[idx - 1] }
        case .down:
            if idx + 1 < options.count { quickMenuState.selectedOption = options[idx + 1] }
        case .left:
            switch quickMenuState.selectedOption {
            case .spotifyWidget:
                Task { await spotifyService.previousTrack() }
            case .volume:
                if !audioOutput.adjustVolume(by: -step) {
                    mediaControl.performMediaAction(.volumeDown)
                }
            case .brightness:
                mediaControl.adjustBrightness(by: -step, for: quickMenuDisplayID)
            default:
                break
            }
        case .right:
            switch quickMenuState.selectedOption {
            case .spotifyWidget:
                Task { await spotifyService.nextTrack() }
            case .volume:
                if !audioOutput.adjustVolume(by: step) {
                    mediaControl.performMediaAction(.volumeUp)
                }
            case .brightness:
                mediaControl.adjustBrightness(by: step, for: quickMenuDisplayID)
            case .audioOutput:
                openQuickMenuAudioList()
            default:
                break
            }
        case .leftTrigger:
            if options.contains(.spotifyWidget) {
                Task { await spotifyService.seekRelative(deltaMs: -10_000) }
            }
        case .rightTrigger:
            if options.contains(.spotifyWidget) {
                Task { await spotifyService.seekRelative(deltaMs: 10_000) }
            }
        case .confirm:
            executeQuickMenuOption(quickMenuState.selectedOption)
        case .back, .options, .menu:
            dismissQuickMenu()
        default:
            break
        }
    }

    private func executeQuickMenuOption(_ option: QuickMenuOption) {
        switch option {
        case .resume:
            dismissQuickMenu()
        case .spotifyWidget:
            Task { await spotifyService.togglePlayPause() }
        case .volume:
            if !audioOutput.toggleMute() {
                mediaControl.performMediaAction(.volumeMute)
            }
        case .brightness:
            break
        case .audioOutput:
            openQuickMenuAudioList()
        case .reload:
            hideQuickMenuPanel()
            youtubeController.reload()
            youtubeController.focusWebView()
        case .returnToHub:
            launcher.bringSlumberToFront()
            returnToHub()
        case .quitApp:
            if let external = quickMenuExternalApp {
                let name = external.localizedName ?? tr("the app", "la app")
                hideQuickMenuPanel()
                external.terminate()
                launcher.bringSlumberToFront()
                returnToHub()
                showToast(tr("Closed: \(name)", "Cerrado: \(name)"))
            } else if route == .youtubeTV {
                returnToHub()
                showToast(tr("YouTube TV closed", "YouTube TV cerrado"))
            }
        case .quitSlumber:
            hideQuickMenuPanel()
            requestQuitSlumber()
        }
    }

    private func handleEscape() {
        if quickMenuState.isVisible {
            if quickMenuState.isPickingAudioOutput {
                quickMenuState.isPickingAudioOutput = false
            } else {
                dismissQuickMenu()
            }
            return
        }

        if mapperPickerButton != nil {
            withAnimation(.easeOut(duration: 0.16)) {
                mapperPickerButton = nil
            }
            return
        }

        if isMapperCapturingButton {
            isMapperCapturingButton = false
            return
        }

        if isShowingQuitConfirmation {
            withAnimation(.easeOut(duration: 0.16)) {
                isShowingQuitConfirmation = false
            }
            return
        }

        if onboarding.isPresented {
            onboarding.goBack()
            return
        }

        if packageManager.pendingConfirmation != nil {
            packageManager.cancelPendingInstall()
            return
        }

        if packageManager.isShowingDetectionModal {
            withAnimation(.easeOut(duration: 0.18)) {
                packageManager.dismissDetectionModal(markVersionSeen: true)
            }
            return
        }

        if appOptionsItem != nil {
            closeAppOptions()
            return
        }

        switch route {
        case .hub:
            if reorderingItemID != nil {
                cancelHubReorder()
            } else if windowController.isFullScreen {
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
            break
        case .spotify:
            spotifyUI.handleAction(.back, service: spotifyService, gridColumns: 4, onReturnToHub: returnToHub)
        }
    }

    private func handleDirection(_ direction: GamepadDirection) {
        if quickMenuState.isVisible {
            handleQuickMenuAction(direction.action)
            return
        }

        if isShowingQuitConfirmation {
            if direction == .left { quitConfirmSelectedQuit = false }
            if direction == .right { quitConfirmSelectedQuit = true }
            return
        }

        if onboarding.isPresented {
            onboarding.handle(direction.action)
            return
        }

        if packageManager.isShowingDetectionModal && packageManager.pendingConfirmation == nil {
            handleDetectionModalAction(direction.action)
            return
        }

        if let optionsItem = appOptionsItem {
            handleAppOptionsAction(direction.action, item: optionsItem)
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
        case .spotify:
            spotifyUI.handleAction(direction.action, service: spotifyService, gridColumns: 4, onReturnToHub: returnToHub)
        case .gamepadRadar, .youtubeTV:
            break
        }
    }

    private func handleConfirm() {
        if quickMenuState.isVisible {
            handleQuickMenuAction(.confirm)
            return
        }

        if isShowingQuitConfirmation {
            if quitConfirmSelectedQuit {
                NSApplication.shared.terminate(nil)
            } else {
                withAnimation(.easeOut(duration: 0.16)) {
                    isShowingQuitConfirmation = false
                }
            }
            return
        }

        if onboarding.isPresented {
            onboarding.activateFocused()
            return
        }

        if packageManager.pendingConfirmation != nil {
            Task { await packageManager.confirmPendingInstall() }
            return
        }

        if packageManager.isShowingDetectionModal {
            handleDetectionModalAction(.confirm)
            return
        }

        if let optionsItem = appOptionsItem {
            performAppOption(for: optionsItem, index: appOptionsFocusedIndex)
            return
        }

        switch route {
        case .hub:
            if reorderingItemID != nil {
                commitHubReorder()
                return
            }
            if isQuitButtonFocused {
                requestQuitSlumber()
                return
            }
            guard hubItems.indices.contains(hubFocusedIndex) else { return }
            activateHubItem(hubItems[hubFocusedIndex])
        case .settings:
            activateFocusedSetting()
        case .controllerSettings(let returnToSettings):
            activateFocusedControllerSetting(returnToSettings: returnToSettings)
        case .packages:
            activateFocusedPackage()
        case .spotify:
            spotifyUI.handleAction(.confirm, service: spotifyService, gridColumns: 4, onReturnToHub: returnToHub)
        case .gamepadRadar, .youtubeTV:
            break
        }
    }

    private func handleDetectionModalAction(_ action: GamepadAction) {
        let entries = packageManager.initialScanEntries
        let openPackagesIndex = entries.count
        let continueIndex = entries.count + 1
        let maxIndex = continueIndex

        switch action {
        case .up:
            if detectionModalFocusedIndex > 0 {
                detectionModalFocusedIndex = (detectionModalFocusedIndex >= openPackagesIndex)
                    ? max(0, openPackagesIndex - 1)
                    : detectionModalFocusedIndex - 1
            }
        case .down:
            if detectionModalFocusedIndex < maxIndex {
                detectionModalFocusedIndex = (detectionModalFocusedIndex == openPackagesIndex - 1)
                    ? continueIndex
                    : min(maxIndex, detectionModalFocusedIndex + 1)
            }
        case .left:
            if detectionModalFocusedIndex >= openPackagesIndex {
                detectionModalFocusedIndex = openPackagesIndex
            }
        case .right:
            if detectionModalFocusedIndex >= openPackagesIndex {
                detectionModalFocusedIndex = continueIndex
            }
        case .confirm:
            if entries.indices.contains(detectionModalFocusedIndex) {
                let entry = entries[detectionModalFocusedIndex]
                Task { await packageManager.preparePackage(entry.packageID) }
            } else if detectionModalFocusedIndex == openPackagesIndex {
                withAnimation(.easeOut(duration: 0.18)) {
                    packageManager.dismissDetectionModal(markVersionSeen: true)
                }
                openPackages(initialFocus: .vacuumTubePackage)
            } else {
                withAnimation(.easeOut(duration: 0.18)) {
                    packageManager.dismissDetectionModal(markVersionSeen: true)
                }
                if route != .hub {
                    returnToHub()
                }
            }
        case .back, .menu:
            withAnimation(.easeOut(duration: 0.18)) {
                packageManager.dismissDetectionModal(markVersionSeen: true)
            }
        default:
            break
        }
    }

    private func moveHubFocus(_ direction: GamepadDirection) {
        let count = hubItems.count
        guard count > 0 else { return }

        if let grabbedID = reorderingItemID,
           let currentIdx = hubItems.firstIndex(where: { $0.id == grabbedID }) {
            let columns = activeDisplayMode.hubColumnCount
            let row = currentIdx / columns
            let col = currentIdx % columns
            var targetIdx = currentIdx
            switch direction {
            case .left:
                if col > 0 { targetIdx = currentIdx - 1 }
            case .right:
                if col < columns - 1 && currentIdx + 1 < count { targetIdx = currentIdx + 1 }
            case .up:
                if row > 0 { targetIdx = currentIdx - columns }
            case .down:
                if currentIdx + columns < count {
                    targetIdx = currentIdx + columns
                } else if (row + 1) * columns < count {
                    targetIdx = count - 1
                }
            }
            if targetIdx != currentIdx {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                    if let moved = settings.moveHubItemToIndex(
                        grabbedID,
                        to: targetIdx,
                        orderedItems: hubItems,
                        dockCount: columns
                    ) {
                        hubFocusedIndex = moved
                    }
                }
            }
            return
        }

        if isQuitButtonFocused {
            if direction == .down {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                    isQuitButtonFocused = false
                }
            }
            return
        }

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
            if row > 0 {
                nextIndex = hubFocusedIndex - columns
            } else {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                    isQuitButtonFocused = true
                }
                return
            }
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
        case .cycleLanguage:
            switch direction {
            case .up: .cycleLanguage
            case .down: SettingsFocusItem.paletteItem(for: settings.selectedPalette)
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.appLanguage = settings.appLanguage.next
                        displayModeManager.refreshDisplayState()
                    }
                    return .cycleLanguage
                }()
            }
        case .palette(let currentPalette):
            {
                let all = SlumberPalette.allCases
                let cols = SettingsView.paletteColumnCount
                guard let idx = all.firstIndex(of: currentPalette) else { return .palette(.carbonSalvia) }
                switch direction {
                case .left:
                    return idx > 0 ? .palette(all[idx - 1]) : .palette(currentPalette)
                case .right:
                    return idx + 1 < all.count ? .palette(all[idx + 1]) : .palette(currentPalette)
                case .up:
                    return idx - cols >= 0 ? .palette(all[idx - cols]) : .cycleLanguage
                case .down:
                    if idx + cols < all.count {
                        return .palette(all[idx + cols])
                    }
                    let lastRowStart = ((all.count - 1) / cols) * cols
                    if idx < lastRowStart {
                        return .palette(all[all.count - 1])
                    }
                    return .toggleAnimatedBackdrops
                }
            }()
        case .toggleAnimatedBackdrops:
            switch direction {
            case .up: SettingsFocusItem.palette(SlumberPalette.allCases.last ?? settings.selectedPalette)
            case .down: .cycleDisplayMode
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.animatedBackdropsEnabled.toggle()
                    }
                    return .toggleAnimatedBackdrops
                }()
            }
        case .cycleDisplayMode:
            switch direction {
            case .up: .toggleAnimatedBackdrops
            case .down: .cycleSlumberScreen
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.displayModePreference = settings.displayModePreference.next
                    }
                    return .cycleDisplayMode
                }()
            }
        case .cycleSlumberScreen:
            switch direction {
            case .up: .cycleDisplayMode
            case .down: .toggleScreenMirroring
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.cyclePreferredScreen(forward: direction == .right)
                    }
                    return .cycleSlumberScreen
                }()
            }
        case .toggleScreenMirroring:
            switch direction {
            case .up: .cycleSlumberScreen
            case .down: .toggleLaunchFullScreen
            case .left, .right:
                {
                    showToast(displayModeManager.toggleMirroring())
                    return .toggleScreenMirroring
                }()
            }
        case .toggleLaunchFullScreen:
            switch direction {
            case .up: .toggleScreenMirroring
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
            case .down: .cycleControllerLayout
            case .left, .right: .openControllerSettings
            }
        case .cycleControllerLayout:
            switch direction {
            case .up: .openControllerSettings
            case .down: .restartControllerDetection
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.controllerLayout = settings.controllerLayout.next
                    }
                    return .cycleControllerLayout
                }()
            }
        case .restartControllerDetection:
            switch direction {
            case .up: .cycleControllerLayout
            case .down: .chooseInstallDirectory
            case .left, .right: .restartControllerDetection
            }
        case .chooseInstallDirectory:
            switch direction {
            case .up: .restartControllerDetection
            case .down: settings.customPackageInstallDirectoryPath != nil ? .resetInstallDirectory : .exportManualJSON
            case .left, .right: .chooseInstallDirectory
            }
        case .resetInstallDirectory:
            switch direction {
            case .up: .chooseInstallDirectory
            case .down: .exportManualJSON
            case .left, .right: .resetInstallDirectory
            }
        case .exportManualJSON:
            switch direction {
            case .up: settings.customPackageInstallDirectoryPath != nil ? .resetInstallDirectory : .chooseInstallDirectory
            case .down: .importManualJSON
            case .left, .right: .exportManualJSON
            }
        case .importManualJSON:
            switch direction {
            case .up: .exportManualJSON
            case .down: .cycleUpdateFrequency
            case .left, .right: .importManualJSON
            }
        case .cycleUpdateFrequency:
            switch direction {
            case .up: .importManualJSON
            case .down: .checkForUpdatesNow
            case .left, .right:
                {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        settings.updateCheckFrequency = settings.updateCheckFrequency.next
                    }
                    return .cycleUpdateFrequency
                }()
            }
        case .checkForUpdatesNow:
            switch direction {
            case .up: .cycleUpdateFrequency
            case .down: updateService.availableRelease != nil ? .installUpdate : .checkForUpdatesNow
            case .left, .right: .checkForUpdatesNow
            }
        case .installUpdate:
            switch direction {
            case .up: .checkForUpdatesNow
            case .down, .left, .right: updateService.availableRelease != nil ? .installUpdate : .checkForUpdatesNow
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
        case .cycleLanguage:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.appLanguage = settings.appLanguage.next
                displayModeManager.refreshDisplayState()
            }
        case .palette(let palette):
            withAnimation(.easeInOut(duration: 0.35)) {
                settings.selectedPalette = palette
            }
        case .toggleAnimatedBackdrops:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.animatedBackdropsEnabled.toggle()
            }
        case .cycleDisplayMode:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.displayModePreference = settings.displayModePreference.next
            }
        case .cycleSlumberScreen:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.cyclePreferredScreen()
            }
        case .toggleScreenMirroring:
            showToast(displayModeManager.toggleMirroring())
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
        case .cycleControllerLayout:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.controllerLayout = settings.controllerLayout.next
            }
        case .restartControllerDetection:
            Task {
                let restarted = await gamepadManager.restartControllerDetection()
                showToast(
                    restarted
                        ? tr("Controller detection restarted.", "Detección del mando reiniciada.")
                        : tr("Controller input is currently paused.", "La escucha del mando está pausada ahora mismo.")
                )
            }
        case .chooseInstallDirectory:
            if let result = packageManager.chooseInstallDirectoryWithPanel() {
                if result.accepted {
                    settings.customPackageInstallDirectoryPath = result.selectedPath
                }
                showToast(result.message)
            }
        case .resetInstallDirectory:
            settings.customPackageInstallDirectoryPath = nil
            settingsFocusedItem = .chooseInstallDirectory
            showToast(tr("Installation folder reset to /Applications.", "Carpeta de instalación restablecida a /Applications."))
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
        case .cycleUpdateFrequency:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.updateCheckFrequency = settings.updateCheckFrequency.next
            }
        case .checkForUpdatesNow:
            Task { await updateService.checkForUpdates(userInitiated: true) }
        case .installUpdate:
            if updateService.availableRelease != nil {
                Task { await updateService.installAvailableUpdate() }
            } else {
                settingsFocusedItem = .checkForUpdatesNow
            }
        }
    }

    private func handleSystemControlAction(_ action: SystemControlAction) {
        switch action {
        case .none:
            break
        case .toggleFullScreen:
            if NSApplication.shared.isActive {
                windowController.toggleFullScreen()
            } else {
                accessibilityControl.toggleFrontmostAppFullScreen()
            }
        case .toggleDisplayMode:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                settings.displayModePreference = settings.displayModePreference.next
            }
            showToast(
                tr(
                    "Mode: \(settings.displayModePreference.displayLabel(detectedMode: displayModeManager.detectedMode))",
                    "Modo: \(settings.displayModePreference.displayLabel(detectedMode: displayModeManager.detectedMode))"
                )
            )
        case .openQuickMenu:
            if quickMenuState.isVisible {
                dismissQuickMenu()
            } else {
                openQuickMenu(forExternalApp: currentFrontmostExternalApp(), startInAudioList: false)
            }
        case .openSettings:
            guard !isShowingQuitConfirmation && !packageManager.isShowingDetectionModal && !onboarding.isPresented else { return }
            if route == .hub {
                isQuitButtonFocused = false
                openSettings()
            } else if route == .settings {
                returnToHub()
            }
        case .openAppOptions:
            guard !isShowingQuitConfirmation && !packageManager.isShowingDetectionModal && !onboarding.isPresented else { return }
            if appOptionsItem != nil {
                closeAppOptions()
            } else if route == .hub, !isQuitButtonFocused, hubItems.indices.contains(hubFocusedIndex) {
                openAppOptions(hubItems[hubFocusedIndex])
            }
        case .reloadPage:
            if route == .youtubeTV {
                youtubeController.reload()
                showToast(tr("Reloading YouTube TV…", "Recargando YouTube TV…"))
            } else if route == .spotify {
                Task {
                    await spotifyService.loadLibrary()
                    await spotifyService.refreshPlaybackState()
                }
                showToast(tr("Refreshing Spotify…", "Actualizando Spotify…"))
            }
        case .quitCurrentApp:
            if !NSApplication.shared.isActive {
                if let closedName = accessibilityControl.quitFrontmostExternalApp() {
                    hideQuickMenuPanel()
                    launcher.bringSlumberToFront()
                    returnToHub()
                    showToast(tr("Closed: \(closedName)", "Cerrado: \(closedName)"))
                }
            } else if route == .youtubeTV {
                returnToHub()
                showToast(tr("YouTube TV closed", "YouTube TV cerrado"))
            } else if route != .hub {
                returnToHub()
            }
        case .focusSlumber:
            hideQuickMenuPanel()
            launcher.bringSlumberToFront()
            if route != .youtubeTV {
                isRootFocused = true
            }
        case .returnToHub:
            launcher.bringSlumberToFront()
            returnToHub()
            showToast(tr("Back in Slumber", "De vuelta en Slumber"))
        case .cycleAudioOutput:
            if quickMenuState.isVisible && quickMenuState.isPickingAudioOutput {
                dismissQuickMenu()
            } else {
                openQuickMenu(forExternalApp: currentFrontmostExternalApp(), startInAudioList: true)
            }
        case .switchPalette:
            quickSwitchPalette()
        case .hideCursor:
            windowController.hideCursorNow()
        case .volumeUp, .volumeDown, .volumeMute, .brightnessUp, .brightnessDown:
            mediaControl.performMediaAction(action)
            if quickMenuState.isVisible {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    audioOutput.refreshVolume()
                    mediaControl.refreshBrightness(for: quickMenuDisplayID)
                }
            }
        case .mediaPlayPause, .mediaNext, .mediaPrevious, .sleepMac:
            mediaControl.performMediaAction(action)
        case .youtubePlayPause, .youtubeToggleCaptions, .youtubeOpenSearch, .youtubeSpeedDown, .youtubeSpeedUp, .vacuumTubeOpenSettings, .youtubeCopyVideoURL:
            if route == .youtubeTV && NSApplication.shared.isActive {
                youtubeController.performYouTubeAction(action) { message in
                    showToast(message)
                }
            } else {
                accessibilityControl.performYouTubeAction(action)
            }
        case .infuseToggleGyroMouse:
            settings.infuseGyroMouseEnabled.toggle()
            showToast(
                settings.infuseGyroMouseEnabled
                    ? tr("Gyroscope mouse enabled", "Ratón giroscópico activado")
                    : tr("Gyroscope mouse disabled", "Ratón giroscópico desactivado")
            )
        case .infusePlayPause, .infuseBack, .infuseMouseClick, .infuseToggleSubtitles, .infuseCycleSubtitles, .infuseCycleAudio, .infuseAdvancedOptions, .infuseNextVideo, .infusePreviousVideo, .infuseNextChapter, .infusePreviousChapter, .infusePictureInPicture, .infuseFloatOnTop, .infuseToggleMultiSelect, .infuseSeekForward, .infuseSeekBackward, .infuseSpeedUp, .infuseSpeedDown, .infuseNormalSpeed, .infuseVolumeUp, .infuseVolumeDown, .infuseMute, .infuseToggleFullScreen:
            accessibilityControl.performInfuseAction(action)
        case .plexPlayPause, .plexSearch, .plexInfo, .plexToggleSubtitles, .plexCycleSubtitles, .plexCycleAudio, .plexStop, .plexHome, .plexContextMenu, .plexPreviousChapter, .plexNextChapter, .plexAspectRatio, .plexMarkWatched:
            accessibilityControl.performPlexHTPCAction(action)
        }
    }

    private func currentFrontmostExternalApp() -> NSRunningApplication? {
        guard !NSApplication.shared.isActive,
              let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else {
            return nil
        }
        let protected: Set<String> = [
            Bundle.main.bundleIdentifier ?? "com.alvarowadpersonalteam.slumber",
            "com.apple.finder",
            "com.apple.dock",
            "com.apple.WindowManager",
            "com.apple.loginwindow",
            "com.apple.SystemUIServer",
        ]
        return protected.contains(bundleID) ? nil : front
    }

    private func handleMapperPickerAction(_ action: GamepadAction, for button: MappableControllerButton) {
        let choices = ControllerPickerChoice.allChoices(scopeKey: mapperScopeKey)
        guard let idx = choices.firstIndex(of: mapperPickerSelection) else {
            mapperPickerSelection = choices.first ?? .action(.none)
            return
        }

        switch action {
        case .up:
            if idx > 0 { mapperPickerSelection = choices[idx - 1] }
        case .down:
            if idx + 1 < choices.count { mapperPickerSelection = choices[idx + 1] }
        case .confirm:
            switch mapperPickerSelection {
            case .inheritGlobal:
                profileStore.clearOverride(for: button, scopeKey: mapperScopeKey)
            case .action(let chosen):
                profileStore.setBinding(chosen, for: button, scopeKey: mapperScopeKey)
            }
            withAnimation(.easeOut(duration: 0.16)) {
                mapperPickerButton = nil
            }
        case .back, .menu:
            withAnimation(.easeOut(duration: 0.16)) {
                mapperPickerButton = nil
            }
        default:
            break
        }
    }

    private func moveControllerSettingsFocus(_ direction: GamepadDirection) {
        if let pickerBtn = mapperPickerButton {
            handleMapperPickerAction(direction.action, for: pickerBtn)
            return
        }

        let leftCol: [MappableControllerButton] = [.lb, .lt, .l4, .l3, .pl]
        let centerRow: [MappableControllerButton] = [.view, .home, .menu, .square]
        let rightCol: [MappableControllerButton] = [.rb, .rt, .r4, .y, .x, .b, .a, .r3, .pr]

        var next = mapperFocusedButton
        if let i = leftCol.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .up: if i > 0 { next = leftCol[i - 1] }
            case .down: if i + 1 < leftCol.count { next = leftCol[i + 1] }
            case .right: next = (i < 2) ? .view : rightCol[min(i, rightCol.count - 1)]
            case .left: break
            }
        } else if let i = centerRow.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .left: next = (i > 0) ? centerRow[i - 1] : .lb
            case .right: next = (i + 1 < centerRow.count) ? centerRow[i + 1] : .rb
            case .down: next = (i < 2) ? .l3 : .r3
            case .up: break
            }
        } else if let i = rightCol.firstIndex(of: mapperFocusedButton) {
            switch direction {
            case .up: if i > 0 { next = rightCol[i - 1] }
            case .down: if i + 1 < rightCol.count { next = rightCol[i + 1] }
            case .left: next = (i < 2) ? .square : leftCol[min(i, leftCol.count - 1)]
            case .right: break
            }
        }

        if next != mapperFocusedButton {
            withAnimation(.easeOut(duration: 0.14)) {
                mapperFocusedButton = next
            }
        }
    }

    private func activateFocusedControllerSetting(returnToSettings: Bool) {
        if let pickerBtn = mapperPickerButton {
            handleMapperPickerAction(.confirm, for: pickerBtn)
            return
        }
        let resolved = profileStore.activeProfile.resolvedAction(for: mapperFocusedButton, scopeKey: mapperScopeKey)
        if mapperScopeKey != ControllerBindingScope.globalKey && resolved.isInherited {
            mapperPickerSelection = .inheritGlobal
        } else {
            mapperPickerSelection = .action(resolved.action)
        }
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            mapperPickerButton = mapperFocusedButton
        }
    }

    private func movePackagesFocus(_ direction: GamepadDirection) {
        let next: PackagesFocusItem = switch packagesFocusedItem {
        case .checkUpdates:
            direction == .down ? .scanSupportedApps : .checkUpdates
        case .scanSupportedApps:
            switch direction {
            case .up: .checkUpdates
            case .down: .plexHTPCPackage
            case .left, .right: .scanSupportedApps
            }
        case .plexHTPCPackage:
            switch direction {
            case .up: .scanSupportedApps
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
            case .down: .braveTVPackage
            case .left, .right: .youtubePackage
            }
        case .braveTVPackage:
            switch direction {
            case .up: .youtubePackage
            case .down: .spotifyModulePackage
            case .left, .right: .braveTVPackage
            }
        case .spotifyModulePackage:
            switch direction {
            case .up: .braveTVPackage
            case .down: .spotifastPackage
            case .left, .right: .spotifyModulePackage
            }
        case .spotifastPackage:
            switch direction {
            case .up: .spotifyModulePackage
            case .down: .spotifyOfficialPackage
            case .left, .right: .spotifastPackage
            }
        case .spotifyOfficialPackage:
            switch direction {
            case .up: .spotifastPackage
            case .down: .infusePackage
            case .left, .right: .spotifyOfficialPackage
            }
        case .infusePackage:
            switch direction {
            case .up: .spotifyOfficialPackage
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
        case .scanSupportedApps:
            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                launcher.refreshInstalledApps()
                packageManager.presentDetectionModal(trigger: .manual)
            }
        case .plexHTPCPackage:
            Task { await packageManager.preparePackage(.plexHTPC) }
        case .vacuumTubePackage:
            Task { await packageManager.preparePackage(.vacuumTube) }
        case .youtubePackage:
            Task { await packageManager.preparePackage(.youtubeTV) }
        case .braveTVPackage:
            Task { await packageManager.preparePackage(.braveTV) }
        case .spotifyModulePackage:
            Task { await packageManager.preparePackage(.spotifyModule) }
        case .spotifastPackage:
            Task { await packageManager.preparePackage(.spotifast) }
        case .spotifyOfficialPackage:
            Task { await packageManager.preparePackage(.spotifyOfficial) }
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
