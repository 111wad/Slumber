import AppKit
import SwiftUI

/// Controller and keyboard input: sends each action to the screen in front, and runs remapped buttons.
extension ContentView {
    func handleGamepadAction(_ action: GamepadAction) {
        if case .gamepadRadar = route {
            return
        }

        // Floating Quick Menu (YouTube TV or external app)
        if quickMenuState.isVisible {
            handleQuickMenuAction(action)
            return
        }

        // Name and details of a controller
        if controllerDetails.isPresented {
            controllerDetails.handle(action)
            return
        }

        if controllerCopy.isPresented {
            controllerCopy.handle(action)
            return
        }

        if controllerModels.isPresented {
            controllerModels.handle(action)
            return
        }

        if modelSuggestion.isPresented {
            modelSuggestion.handle(action)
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
            case .up, .down:
                chooseRemoval(deletingData: action == .down)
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
            case .games:
                leaveGames()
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
        // Managed exclusively through editable assignments in the controller profile (no double triggering).
            break
        case .secondary:
            // The same, except in the controller editor, where assignments are paused.
            if case .controllerSettings = route { openControllerCopy() }
        case .tertiary:
            if route == .hub && reorderingItemID != nil {
                togglePinOfReorderingItem()
            }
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
            case .settings, .packages, .games, .controllerSettings:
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

    private func handleYouTubeGamepadAction(_ action: GamepadAction) {
        if action == .options || (action == .home && settings.captureHomeButton) {
            openQuickMenu(forExternalApp: nil, startInAudioList: false)
            return
        }

        youtubeController.handleGamepadAction(action)
    }

    func handleDirection(_ direction: GamepadDirection) {
        if quickMenuState.isVisible {
            handleQuickMenuAction(direction.action)
            return
        }

        if controllerDetails.isPresented {
            controllerDetails.handle(direction.action)
            return
        }

        if controllerCopy.isPresented {
            controllerCopy.handle(direction.action)
            return
        }

        if controllerModels.isPresented {
            controllerModels.handle(direction.action)
            return
        }

        if modelSuggestion.isPresented {
            modelSuggestion.handle(direction.action)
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

        if packageManager.pendingConfirmation != nil {
            if direction == .up || direction == .down { chooseRemoval(deletingData: direction == .down) }
            return
        }

        if packageManager.isShowingDetectionModal {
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
        case .games:
            gamesFocusedIndex = GamesView.nextIndex(
                from: gamesFocusedIndex,
                direction: direction,
                entries: gamesEntries,
                showsAllGames: isShowingAllGames,
                columns: activeDisplayMode.hubColumnCount
            )
        case .gamepadRadar, .youtubeTV:
            break
        }
    }

    func handleConfirm() {
        if quickMenuState.isVisible {
            handleQuickMenuAction(.confirm)
            return
        }

        if controllerDetails.isPresented {
            controllerDetails.handle(.confirm)
            return
        }

        if controllerCopy.isPresented {
            controllerCopy.handle(.confirm)
            return
        }

        if controllerModels.isPresented {
            controllerModels.handle(.confirm)
            return
        }

        if modelSuggestion.isPresented {
            modelSuggestion.handle(.confirm)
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
        case .games:
            activateFocusedGamesEntry()
        case .gamepadRadar, .youtubeTV:
            break
        }
    }

    func handleEscape() {
        if quickMenuState.isVisible {
            if quickMenuState.isShowingNotifications {
                closeQuickMenuNotifications()
            } else if quickMenuState.isPickingAudioOutput {
                quickMenuState.isPickingAudioOutput = false
            } else {
                dismissQuickMenu()
            }
            return
        }

        if controllerDetails.isPresented {
            controllerDetails.handle(.back)
            return
        }

        if controllerCopy.isPresented {
            controllerCopy.handle(.back)
            return
        }

        if controllerModels.isPresented {
            controllerModels.handle(.back)
            return
        }

        if modelSuggestion.isPresented {
            modelSuggestion.handle(.back)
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
        case .games:
            leaveGames()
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

    func handleSystemControlAction(_ action: SystemControlAction) {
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
            } else if route == .packages {
                removeFocusedPackage()
            }
        case .reloadPage:
            if route == .youtubeTV {
                youtubeController.reload()
                showToast(tr("Reloading YouTube TV…", "Recargando YouTube TV…"))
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
}
