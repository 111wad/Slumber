import AppKit
import SwiftUI

/// Hub: focus, opening apps, and organizing tiles.
extension ContentView {
    func moveHubFocus(_ direction: GamepadDirection) {
        let count = hubItems.count
        guard count > 0 else { return }

        if let grabbedID = reorderingItemID,
           let currentIdx = hubItems.firstIndex(where: { $0.id == grabbedID }) {
            let columns = activeDisplayMode.hubColumnCount
            if settings.isHubItemPinned(grabbedID) {
                showToast(tr("Pinned: press \(buttonName(.y)) to move it", "Fijada: pulsa \(buttonName(.y)) para moverla"))
                return
            }
            // The next slot in that direction, jumping over pinned apps.
            func neighbor(of index: Int) -> Int? {
                switch direction {
                case .left: index % columns > 0 ? index - 1 : nil
                case .right: index % columns < columns - 1 && index + 1 < count ? index + 1 : nil
                case .up: index >= columns ? index - columns : nil
                case .down:
                    if index + columns < count { index + columns }
                    else if (index / columns + 1) * columns < count { count - 1 }
                    else { nil }
                }
            }
            var target = neighbor(of: currentIdx)
            while let index = target, settings.isHubItemPinned(hubItems[index].id) {
                target = neighbor(of: index)
            }
            if let target {
                withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                    if let moved = settings.moveHubItemToIndex(grabbedID, to: target, orderedItems: hubItems) {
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

    /// What may have changed while another screen was open. It waits for the Hub to be in place: together these checks take longer than a
    /// frame, and the animation would start late.
    func refreshHubAfterTransition() {
        hubRefreshTask?.cancel()
        hubRefreshTask = Task { @MainActor in
            guard (try? await Task.sleep(for: .slumberScreenTransition)) != nil, route == .hub else { return }
            await packageManager.refreshLocalStatusAsync()
            guard !Task.isCancelled, route == .hub else { return }
            launcher.refreshInstalledApps()
            displayModeManager.refreshDisplayState()
            networkMonitor.refreshMetrics()
            macBatteryMonitor.refresh()
            audioOutput.refreshDevices(forceBatteryRefresh: true)
            if hubFocusedIndex >= hubItems.count { hubFocusedIndex = max(0, hubItems.count - 1) }
        }
    }

    func activateHubItem(_ item: HubAppItem) {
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
            if customApp.bundleIdentifier == HubAppItem.kodiBundleID {
                // Kodi has one keymap for all the controllers.
                let connected = gamepadManager.connectedControllers.compactMap { profileStore.profile($0.profileID) }
                KodiKeymap.sync(viewOpensQuickMenu: (connected.isEmpty ? [profileStore.activeProfile] : connected).contains {
                    $0.action(for: .view) == .openQuickMenu
                })
            }
            if customApp.bundleIdentifier == HubPackageApp.melonDSBundleID {
                openGames(for: customApp)
                return
            }
            handleLaunchOutcome(launcher.launchCustomApp(customApp), needsAccessibilityHint: true)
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
                    autoStartPlexServer: true
                )
                handleLaunchOutcome(
                    outcome,
                    needsAccessibilityHint: target != .steamBigPicture
                )
            }
        }
    }

    /// Spontrol is its own app: open it, or offer to install it.
    func openSpotify() {
        appOptionsItem = nil
        isQuitButtonFocused = false
        hideQuickMenuPanel()
        let outcome = launcher.launchSpontrol()
        if case .notInstalled = outcome {
            openPackages(initialFocus: .spontrolPackage)
            packageManager.statusBanner = tr(
                "Spontrol isn't installed. Press \(buttonName(.a)) to download it.",
                "Spontrol no está instalada. Pulsa \(buttonName(.a)) para descargarla."
            )
            return
        }
        handleLaunchOutcome(outcome, needsAccessibilityHint: false)
    }

    func openYouTubeTV() {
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
                    "Integrated YouTube isn't enabled yet. Press \(buttonName(.a)) to enable it (0 MB extra) or choose VacuumTube.",
                    "El módulo YouTube Integrado no está instalado. Pulsa \(buttonName(.a)) para activarlo (0 MB extra) o elige VacuumTube."
                )
                return
            }
            hideQuickMenuPanel()
            withAnimation(.easeInOut(duration: 0.24)) {
                route = .youtubeTV
            }

        case .vacuumTube:
            if !launcher.isVacuumTubeInstalled {
                openPackages(initialFocus: .vacuumTubePackage)
                packageManager.statusBanner = tr(
                    "VacuumTube (recommended) isn't installed yet. Press \(buttonName(.a)) to download it, or choose Integrated YouTube.",
                    "VacuumTube (recomendado) no está instalado todavía. Pulsa \(buttonName(.a)) para descargarlo, o elige YouTube Integrado."
                )
                return
            }
            Task { @MainActor in
                accessibilityControl.refreshPermissionStatus()
                let outcome = await launcher.launchVacuumTube(
                    accessibilityGranted: accessibilityControl.isAccessibilityGranted
                )
                handleLaunchOutcome(outcome, needsAccessibilityHint: true)
            }
        }
    }

    func handleLaunchOutcome(_ outcome: LaunchOutcome, needsAccessibilityHint: Bool) {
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

    func quitHubApp(_ item: HubAppItem) {
        closeAppOptions()
        showToast(tr("Closing \(item.title)…", "Cerrando \(item.title)…"))
        Task {
            let closed = await launcher.quitApp(of: item)
            showToast(
                closed
                    ? tr("Closed: \(item.title)", "Cerrado: \(item.title)")
                    : tr("\(item.title) is still open. It may be waiting for an answer.", "\(item.title) sigue abierta. Puede que esté esperando una respuesta.")
            )
        }
    }

    func removeFromHub(_ item: HubAppItem) {
        closeAppOptions()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            if let app = packageManager.customApps.first(where: { "custom-\($0.id)" == item.id }) {
                packageManager.removeCustomApp(id: app.id)
            } else {
                settings.hiddenHubItemIDs.append(item.id)
            }
            hubFocusedIndex = max(0, min(hubFocusedIndex, hubItems.count - 1))
        }
        showToast(tr("\(item.title) removed from the Hub · Add it back from Packages", "\(item.title) quitada del Hub · Vuelve a añadirla desde Paquetes"))
    }

    func restoreToHub(_ item: HubAppItem) {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            settings.hiddenHubItemIDs.removeAll { $0 == item.id }
            packagesFocusedItem = hiddenHubItems.first.map { .hiddenHubApp($0.id) } ?? .addCustomApp
        }
        packageManager.statusBanner = tr("\(item.title) is back on the Hub.", "\(item.title) vuelve a estar en el Hub.")
    }

    func syncHubLongPressState() {
        gamepadManager.isHubReordering = route == .hub && reorderingItemID != nil
        gamepadManager.isShowingAppOptions = route == .hub && appOptionsItem != nil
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

    func beginHubReorderFocused() {
        guard route == .hub,
              appOptionsItem == nil,
              !isQuitButtonFocused,
              hubItems.indices.contains(hubFocusedIndex) else {
            return
        }
        beginHubReorder(for: hubItems[hubFocusedIndex])
    }

    func beginHubReorder(for item: HubAppItem) {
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

    /// Y while moving an app: pins it to its current slot, or releases it. The app stays grabbed.
    func togglePinOfReorderingItem() {
        guard let itemID = reorderingItemID else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            settings.toggleHubPin(itemID, orderedItems: hubItems)
        }
    }

    func commitHubReorder() {
        guard let itemID = reorderingItemID else { return }
        let currentItems = hubItems
        let title = currentItems.first(where: { $0.id == itemID })?.title ?? "App"
        let idx = currentItems.firstIndex(where: { $0.id == itemID }) ?? hubFocusedIndex
        let isPinned = settings.isHubItemPinned(itemID)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            reorderingItemID = nil
        }
        syncHubLongPressState()
        showToast(
            isPinned
                ? tr("\(title) pinned at position #\(idx + 1)", "\(title) fijada en la posición #\(idx + 1)")
                : tr("\(title) moved to position #\(idx + 1)", "\(title) movida a la posición #\(idx + 1)")
        )
    }

    func cancelHubReorder() {
        guard reorderingItemID != nil else { return }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            settings.restoreHubOrder(order: reorderBackupOrder, pinned: reorderBackupPinned)
            reorderingItemID = nil
        }
        syncHubLongPressState()
        showToast(tr("Reordering cancelled", "Reordenación cancelada"))
    }
}
