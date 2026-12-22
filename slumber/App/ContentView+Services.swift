import AppKit
import SwiftUI

/// Connects the services to the window, plus the first-launch guide.
extension ContentView {
    func configureServices() {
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
        notificationInbox.isAllowed = settings.notificationsEnabled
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
        packageManager.onRestoreHubApp = { bundleID in
            guard let item = hiddenHubItems.first(where: { $0.appBundleIDs.contains(bundleID) }) else { return nil }
            settings.hiddenHubItemIDs.removeAll { $0 == item.id }
            return item.title
        }
        packageManager.onPackageInstalled = { packageID in
            if packageID == .youtubeTV { settings.hiddenHubItemIDs.removeAll { $0 == "youtube" } }
            guard settings.youtubeEnginePreference == nil else { return }
            switch packageID {
            case .vacuumTube: settings.youtubeEnginePreference = .vacuumTube
            case .youtubeTV: settings.youtubeEnginePreference = .integrated
            default: break
            }
        }

        configureControllerProfiles()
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

    /// Each controller uses its own settings.
    private func configureControllerProfiles() {
        controllerDetails.configure(gamepadManager: gamepadManager, profileStore: profileStore)
        controllerCopy.configure(gamepadManager: gamepadManager, profileStore: profileStore, onCopied: showToast)
        controllerModels.store.onDownloaded = { models in
            let names = models.map(\.name).joined(separator: ", ")
            showToast(tr("3D models downloaded: \(names)", "Modelos 3D descargados: \(names)"))
        }
        func applyPointerSpeed() {
            accessibilityControl.rescueCursorSpeed = profileStore.activeProfile.rescueCursorSpeed.pixelsPerTick
        }
        gamepadManager.profilesProvider = { profileStore.resolveProfiles(for: $0) }
        gamepadManager.onActiveProfileChanged = { profileID in
            profileStore.activate(profileID)
            applyPointerSpeed()
        }
        profileStore.onProfileChanged = { profile in
            gamepadManager.applyProfile(profile)
            applyPointerSpeed()
        }
        profileStore.onProfilesImported = { gamepadManager.refreshControllers() }
        profileStore.onPossibleDuplicate = { profile in
            showToast(tr(
                "New controller: \(profile.displayName) · If you already used it, choose which one it is in Controller Settings",
                "Mando nuevo: \(profile.displayName) · Si ya lo usabas, elige cuál es en Ajustes de Mandos"
            ))
        }
        gamepadManager.refreshControllers()
        applyPointerSpeed()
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
}
