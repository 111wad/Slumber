import AppKit
import CoreGraphics
import Foundation
import SwiftUI

enum HubRoute: Equatable {
    case hub
    case settings
    case controllerSettings(returnToSettings: Bool)
    case packages
    /// Game list for melonDS.
    case games
    case gamepadRadar(returnToSettings: Bool)
    case youtubeTV
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAppActive: Bool = NSApplication.shared.isActive
    @State var settings = AppSettingsStore()
    @State var displayModeManager = DisplayModeManager()
    @State var gamepadManager = GamepadManager()
    @State var profileStore = ControllerProfileStore()
    @State var windowController = WindowController()
    @State var launcher = AppLauncherService()
    @State var packageManager = PackageManagerService()
    @State var updateService = SlumberUpdateService()
    @State var accessibilityControl = AccessibilityControlService()
    @State var mediaControl = SystemMediaControlService()
    @State var audioOutput = AudioOutputService()
    @State var networkMonitor = NetworkStatusMonitor()
    @State var macBatteryMonitor = MacBatteryMonitor()
    @State var youtubeController = YouTubeTVController()
    @State var nowPlaying = NowPlayingService()
    @State var gameLibrary = GameLibraryService()
    @State var gamesApp: CustomHubApp?
    @State var gamesFocusedIndex = 0
    @State var isShowingAllGames = false
    /// The game Slumber opened in melonDS, until melonDS closes.
    @State var openGameID: String?
    @State var notificationInbox = NotificationInboxService()

    @State var route: HubRoute = .hub
    @State var isShowingSplash: Bool = true
    @State var hubFocusedIndex: Int = 0
    @State var isQuitButtonFocused: Bool = false
    @State var isShowingQuitConfirmation: Bool = false
    @State var quitConfirmSelectedQuit: Bool = false
    @State var detectionModalFocusedIndex: Int = 0
    @State var onboarding = OnboardingGuideController()
    @State var settingsFocusedItem: SettingsFocusItem = .palette(.carbonSalvia)
    @State var packagesFocusedItem: PackagesFocusItem = .vacuumTubePackage
    @State var appOptionsItem: HubAppItem?
    @State var appOptionsFocusedIndex: Int = 0
    @State var reorderingItemID: String?
    @State var reorderBackupOrder: [String] = []
    @State var reorderBackupPinned: [String] = []

    // State for the Yuzu-style editor (Controller Settings)
    @State var controllerDetails = ControllerDetailsController()
    @State var controllerCopy = ControllerCopyController()
    @State var controllerModels = ControllerModelsController()
    @State var modelSuggestion = ControllerModelSuggestionController()
    @State var mapperFocusedArea: ControllerSettingsArea = .buttons
    @State var mapperScopeKey: String = ControllerBindingScope.globalKey
    @State var mapperFocusedButton: MappableControllerButton = .l3
    @State var mapperPickerButton: MappableControllerButton?
    @State var mapperPickerSelection: ControllerPickerChoice = .action(.none)
    @State var isMapperCapturingButton: Bool = false

    // Floating Quick Menu overlay (`NSPanel` over any external app or Slumber)
    @State var quickMenuState = QuickMenuViewState()
    @State var quickMenuPanel = QuickMenuPanelController()
    @State var quickMenuExternalApp: NSRunningApplication?
    @State var quickMenuDisplayID: CGDirectDisplayID?
    @State var quickMenuRefreshTask: Task<Void, Never>?

    @State var toastMessage: String?
    @State var toastTask: Task<Void, Never>?
    @State var hubRefreshTask: Task<Void, Never>?

    @FocusState var isRootFocused: Bool

    var hubItems: [HubAppItem] {
        settings.orderedHubItems(from: availableHubItems.filter { !settings.hiddenHubItemIDs.contains($0.id) })
    }

    private var availableHubItems: [HubAppItem] {
        HubAppItem.combinedItems(customApps: packageManager.customApps, installedPackages: packageManager.installedHubPackages)
    }

    var hiddenHubItems: [HubAppItem] {
        availableHubItems.filter { settings.hiddenHubItemIDs.contains($0.id) }
    }

    var activeDisplayMode: ActiveDisplayMode {
        displayModeManager.resolvedMode(for: settings.displayModePreference)
    }

    var body: some View {
        ZStack {
            // One backdrop behind every screen: when the screen changes, only what is in front of it is drawn.
            if route != .youtubeTV {
                SlumberBackdrop(theme: settings.theme)
                    .transition(.opacity)
            }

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
                                orderedItems: hubItems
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
                            onQuitApp: { quitHubApp(optionsItem) },
                            onRemoveFromHub: { removeFromHub(optionsItem) },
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
                    models: controllerModels,
                    isFullScreen: windowController.isFullScreen,
                    toastMessage: toastMessage,
                    focusedItem: $settingsFocusedItem,
                    onToggleFullScreen: { windowController.toggleFullScreen() },
                    onOpenControllerSettings: { openControllerSettings(returnToSettings: true) },
                    onOpenControllerModels: openControllerModels,
                    onShowToast: showToast,
                    onBack: returnToHub
                )
                .transition(.opacity.combined(with: .scale(scale: 1.015)))

            case .controllerSettings(let returnToSettings):
                ControllerSettingsView(
                    settings: settings,
                    gamepadManager: gamepadManager,
                    profileStore: profileStore,
                    details: controllerDetails,
                    copy: controllerCopy,
                    modelSuggestion: modelSuggestion,
                    customApps: packageManager.customApps,
                    toastMessage: toastMessage,
                    focusedArea: $mapperFocusedArea,
                    selectedScopeKey: $mapperScopeKey,
                    focusedButton: $mapperFocusedButton,
                    pickerButton: $mapperPickerButton,
                    pickerSelection: $mapperPickerSelection,
                    isCapturingButton: $isMapperCapturingButton,
                    backLabel: returnToSettings
                        ? tr("Back to Settings", "Volver a Ajustes")
                        : tr("Back to Hub", "Volver al Hub"),
                    onOpenFullScreen3D: { openRadar(returnToSettings: returnToSettings) },
                    onCopySettings: openControllerCopy,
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
                    hiddenHubItems: hiddenHubItems,
                    focusedItem: $packagesFocusedItem,
                    onRestoreHubItem: restoreToHub,
                    onBack: returnToHub
                )
                .transition(.opacity.combined(with: .scale(scale: 1.015)))

            case .games:
                GamesView(
                    library: gameLibrary,
                    appID: gamesApp?.id ?? "melonds",
                    isEmulatorRunning: isGamesAppRunning,
                    openGameID: openGameID,
                    showsAllGames: isShowingAllGames,
                    theme: settings.theme,
                    displayMode: activeDisplayMode,
                    focusedIndex: $gamesFocusedIndex,
                    onSelect: activateGamesEntry,
                    onBack: leaveGames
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
        .task {
            // After the splash, so the first time Settings opens they are ready.
            guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            await ThemePreviewStore.shared.prepare()
        }
        .focusable(route != .youtubeTV || quickMenuState.isVisible)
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
        .onChange(of: settings.notificationsEnabled) { _, newValue in
            notificationInbox.isAllowed = newValue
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
            networkMonitor.isHubVisibleAndActive = (newRoute == .hub) && NSApplication.shared.isActive

            if newRoute == .youtubeTV {
                isRootFocused = quickMenuState.isVisible
            } else {
                isRootFocused = true
                if newRoute == .hub {
                    refreshHubAfterTransition()
                    if hubFocusedIndex >= hubItems.count {
                        hubFocusedIndex = max(0, hubItems.count - 1)
                    }
                } else if reorderingItemID != nil {
                    reorderingItemID = nil
                }
                syncHubLongPressState()
            }
        }
        .onChange(of: controllerDetails.isNaming) { _, isNaming in
            if !isNaming { isRootFocused = true }
        }
        .onChange(of: quickMenuState.isVisible) { _, visible in
            gamepadManager.isQuickMenuActive = visible
            gamepadManager.isInSlumberNavigationMenu = (route != .youtubeTV) || visible
            if route == .youtubeTV {
                isRootFocused = visible
            }
            syncHubLongPressState()
        }
        .onChange(of: controllerModels.isPresented) { _, isPresented in
            gamepadManager.isShowingControllerModels = isPresented
        }
        .onChange(of: isGamesAppRunning) { _, isRunning in
            if !isRunning { openGameID = nil }
        }
        .onChange(of: isQuitButtonFocused) { _, _ in syncHubLongPressState() }
        .onChange(of: appOptionsItem?.id) { _, _ in syncHubLongPressState() }
        .onChange(of: isShowingQuitConfirmation) { _, _ in syncHubLongPressState() }
        .onChange(of: settings.isIntegratedYouTubeInstalled) { _, installed in
            packageManager.setIntegratedYouTubeInstalled(installed)
            if !installed && settings.youtubeEnginePreference == .integrated {
                settings.youtubeEnginePreference = nil
            }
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
            if route == .games {
                // The game just played is now the first one.
                if !isShowingAllGames { gamesFocusedIndex = 0 }
                refreshGames()
            }
            launcher.refreshVacuumTubeStatus(accessibilityGranted: accessibilityControl.isAccessibilityGranted)
            if packageManager.isShowingDetectionModal {
                launcher.refreshInstalledApps()
                packageManager.refreshLocalStatus()
            }
            if (route != .youtubeTV || quickMenuState.isVisible) && !controllerDetails.isNaming {
                isRootFocused = true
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
            audioOutput.stopPeriodicRefresh()
        }
        .onKeyPress(.upArrow) { handleKey { handleDirection(.up) } }
        .onKeyPress(.downArrow) { handleKey { handleDirection(.down) } }
        .onKeyPress(.leftArrow) { handleKey { handleDirection(.left) } }
        .onKeyPress(.rightArrow) { handleKey { handleDirection(.right) } }
        .onKeyPress(.return) { handleKey { handleConfirm() } }
        .onKeyPress(.space) { handleKey { handleConfirm() } }
        .onKeyPress(.delete) {
            if controllerModels.isPresented {
                controllerModels.handle(.secondary)
                return .handled
            }
            guard route == .packages, !onboarding.isPresented else { return .ignored }
            removeFocusedPackage()
            return .handled
        }
        .onKeyPress(.escape) { handleKey { handleEscape() } }
        .onKeyPress(characters: CharacterSet(charactersIn: "fFxXyYsSpPoO")) { press in
            guard route != .youtubeTV,
                  !isShowingQuitConfirmation,
                  !packageManager.isShowingDetectionModal,
                  !onboarding.isPresented,
                  !controllerDetails.isNaming else { return .ignored }
            let char = press.characters.lowercased()
            switch char {
            case "f":
                windowController.toggleFullScreen()
                return .handled
            case "x":
                if controllerModels.isPresented {
                    controllerModels.handle(.secondary)
                    return .handled
                }
                if route == .hub && appOptionsItem == nil {
                    quickSwitchPalette()
                    return .handled
                }
                if case .controllerSettings = route, !controllerDetails.isPresented, !modelSuggestion.isPresented, mapperPickerButton == nil {
                    openControllerCopy()
                    return .handled
                }
                return .ignored
            case "y", "s":
                if route == .hub && reorderingItemID != nil {
                    togglePinOfReorderingItem()
                    return .handled
                }
                if char == "y", let item = appOptionsItem {
                    if launcher.isRunning(item) { quitHubApp(item) }
                    return .handled
                }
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

    /// While the user types a controller's name, the keys belong to the text field.
    private func handleKey(_ action: () -> Void) -> KeyPress.Result {
        guard !controllerDetails.isNaming else { return .ignored }
        action()
        return .handled
    }
}

#Preview {
    ContentView()
}
