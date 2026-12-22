import AppKit
import SwiftUI

/// Options of a Hub app.
extension ContentView {
    func openAppOptions(_ item: HubAppItem) {
        if reorderingItemID != nil {
            reorderingItemID = nil
        }
        appOptionsFocusedIndex = 0
        withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
            appOptionsItem = item
        }
        syncHubLongPressState()
    }

    func closeAppOptions() {
        packageManager.cancelPendingInstall()
        withAnimation(.easeOut(duration: 0.18)) {
            appOptionsItem = nil
        }
        syncHubLongPressState()
    }

    func handleAppOptionsAction(_ action: GamepadAction, item: HubAppItem) {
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
        case .tertiary:
            if launcher.isRunning(item) { quitHubApp(item) }
        case .back, .options, .menu:
            closeAppOptions()
        default:
            break
        }
    }

    private func baseAppOptionCount(for item: HubAppItem) -> Int {
        nativeAppOptionCount(for: item) + (item.canLeaveHub ? 1 : 0)
    }

    /// Row of Spontrol's App Options that picks its Hub icon (same order as `AppOptionsView`).
    private static let spontrolHubIconOptionIndex = 1

    private func nativeAppOptionCount(for item: HubAppItem) -> Int {
        switch item.action {
        case .launchExternal(.plex): launcher.isPlexHTPCInstalled ? 5 : 4
        case .openSpotify: 2
        case .openYouTubeTV: 4
        case .launchExternal(.infuse): 3
        case .launchExternal(.steamBigPicture): 2
        default: 1
        }
    }

    private func appOptionCount(for item: HubAppItem) -> Int {
        baseAppOptionCount(for: item) + HubCoverStore.shared.optionRows(for: item.id).count
    }

    func performAppOption(for item: HubAppItem, index: Int) {
        let baseCount = baseAppOptionCount(for: item)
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
        if item.canLeaveHub && index == nativeAppOptionCount(for: item) {
            removeFromHub(item)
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
                Task { _ = await launcher.launch(.plex, autoStartPlexServer: false) }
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
                closeAppOptions()
                openSpotify()
            case Self.spontrolHubIconOptionIndex:
                settings.cycleSpontrolHubIcon(step: 1, available: launcher.availableSpontrolHubIcons)
            default: break
            }
        case .launchExternal(.infuse):
            switch index {
            case 0:
                accessibilityControl.requestAccessibilityPermission()
            case 1:
                guard accessibilityControl.isAccessibilityGranted else {
                    accessibilityControl.requestAccessibilityPermission()
                    return
                }
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    settings.infuseGyroMouseEnabled.toggle()
                }
            case 2:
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
        default:
            closeAppOptions()
            activateHubItem(item)
        }
    }
}
