import AppKit
import SwiftUI

/// Floating Quick Menu: opening, focus, and its options.
extension ContentView {
    func openQuickMenu(forExternalApp externalApp: NSRunningApplication?, startInAudioList: Bool) {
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
        let showSpotifyWidget = nowPlaying.isAvailable && nowPlaying.snapshot != nil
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
            showNotifications: settings.notificationsEnabled,
            showReload: showReload,
            showQuitApp: showQuit,
            showReturnToHub: showReturnToHub,
            showQuitSlumber: showQuitSlumber
        )
        quickMenuState.selectedOption = startInAudioList ? .audioOutput : .resume
        quickMenuState.isPickingAudioOutput = startInAudioList
        quickMenuState.isShowingNotifications = false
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
                nowPlaying: nowPlaying,
                notificationInbox: notificationInbox,
                settings: settings,
                onSelectOption: executeQuickMenuOption,
                onSpotifyPrevious: { Task { await nowPlaying.previousTrack() } },
                onSpotifyPlayPause: { Task { await nowPlaying.playPause() } },
                onSpotifyNext: { Task { await nowPlaying.nextTrack() } },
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
                onCloseNotifications: closeQuickMenuNotifications,
                onActivateNotification: activateQuickMenuNotification,
                onDismiss: dismissQuickMenu
            )
        }
        quickMenuDisplayID = displayID
        mediaControl.refreshBrightness(for: displayID)
        startQuickMenuLevelRefreshLoop()
        Task { await notificationInbox.refresh() }
        if nowPlaying.isAvailable {
            Task { @MainActor in
                await nowPlaying.refresh()
                guard quickMenuState.isVisible else { return }
                let hasTrack = nowPlaying.snapshot != nil
                let updated = QuickMenuOption.visibleOptions(
                    showSpotifyWidget: hasTrack,
                    showNotifications: settings.notificationsEnabled,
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
            var tick = 0
            while !Task.isCancelled && quickMenuState.isVisible {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, quickMenuState.isVisible else { break }
                audioOutput.refreshVolume()
                mediaControl.refreshBrightness(for: quickMenuDisplayID)
                // Catch songs that change while the menu stays open.
                tick += 1
                if tick % 10 == 0 && nowPlaying.isAvailable {
                    await nowPlaying.refresh()
                }
                if tick % 10 == 0 {
                    await refreshQuickMenuNotifications()
                }
            }
        }
    }

    func hideQuickMenuPanel() {
        quickMenuRefreshTask?.cancel()
        quickMenuRefreshTask = nil
        quickMenuDisplayID = nil
        quickMenuPanel.hide()
        if route == .youtubeTV {
            youtubeController.setQuickMenuOpen(false)
        }
        quickMenuState.isVisible = false
        quickMenuState.isPickingAudioOutput = false
        quickMenuState.isShowingNotifications = false
        quickMenuExternalApp = nil
        gamepadManager.isQuickMenuActive = false
    }

    func dismissQuickMenu() {
        let wasInYouTube = (route == .youtubeTV && quickMenuExternalApp == nil && NSApplication.shared.isActive)
        hideQuickMenuPanel()
        if wasInYouTube {
            youtubeController.focusWebView()
        }
    }

    func handleQuickMenuAction(_ action: GamepadAction) {
        if quickMenuState.isShowingNotifications {
            switch action {
            case .up:
                quickMenuState.selectedNotificationIndex = max(0, quickMenuState.selectedNotificationIndex - 1)
            case .down:
                quickMenuState.selectedNotificationIndex = min(
                    max(0, notificationInbox.items.count - 1),
                    quickMenuState.selectedNotificationIndex + 1
                )
            case .confirm:
                activateQuickMenuNotification()
            case .back, .left:
                closeQuickMenuNotifications()
            case .options, .menu:
                dismissQuickMenu()
            default:
                break
            }
            return
        }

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
                Task { await nowPlaying.previousTrack() }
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
                Task { await nowPlaying.nextTrack() }
            case .volume:
                if !audioOutput.adjustVolume(by: step) {
                    mediaControl.performMediaAction(.volumeUp)
                }
            case .brightness:
                mediaControl.adjustBrightness(by: step, for: quickMenuDisplayID)
            case .audioOutput:
                openQuickMenuAudioList()
            case .notifications:
                openQuickMenuNotifications()
            default:
                break
            }
        case .leftTrigger:
            if options.contains(.spotifyWidget) {
                Task { await nowPlaying.seek(byMs: -10_000) }
            }
        case .rightTrigger:
            if options.contains(.spotifyWidget) {
                Task { await nowPlaying.seek(byMs: 10_000) }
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
            Task { await nowPlaying.playPause() }
        case .volume:
            if !audioOutput.toggleMute() {
                mediaControl.performMediaAction(.volumeMute)
            }
        case .brightness:
            break
        case .audioOutput:
            openQuickMenuAudioList()
        case .notifications:
            openQuickMenuNotifications()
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
                AppLauncherService.requestQuit(external)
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

    private func openQuickMenuAudioList() {
        audioOutput.refreshDevices(forceBatteryRefresh: true)
        quickMenuState.selectedAudioIndex = audioOutput.outputDevices.firstIndex(where: { $0.id == audioOutput.activeDeviceID }) ?? 0
        withAnimation(.easeOut(duration: 0.16)) {
            quickMenuState.isPickingAudioOutput = true
        }
    }

    private func openQuickMenuNotifications() {
        notificationInbox.enable()
        quickMenuState.selectedNotificationIndex = 0
        withAnimation(.easeOut(duration: 0.16)) {
            quickMenuState.isShowingNotifications = true
        }
        Task { await notificationInbox.refresh() }
    }

    func closeQuickMenuNotifications() {
        withAnimation(.easeOut(duration: 0.16)) {
            quickMenuState.isShowingNotifications = false
        }
    }

    /// A on the list: opens the app the notification came from, or the permission it is missing.
    private func activateQuickMenuNotification() {
        if notificationInbox.access == .denied {
            hideQuickMenuPanel()
            notificationInbox.openFullDiskAccessSettings()
            return
        }
        let items = notificationInbox.items
        guard items.indices.contains(quickMenuState.selectedNotificationIndex),
              let url = NSWorkspace.shared.urlForApplication(
                  withBundleIdentifier: items[quickMenuState.selectedNotificationIndex].bundleID
              ) else { return }
        hideQuickMenuPanel()
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Keeps the focus on the same notification when new ones arrive above it.
    private func refreshQuickMenuNotifications() async {
        let before = notificationInbox.items.map(\.id)
        await notificationInbox.refresh()
        let items = notificationInbox.items
        guard items.map(\.id) != before else { return }
        let index = quickMenuState.selectedNotificationIndex
        let focused = before.indices.contains(index) ? before[index] : nil
        quickMenuState.selectedNotificationIndex = items.firstIndex { $0.id == focused }
            ?? min(index, max(0, items.count - 1))
    }
}
