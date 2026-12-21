import AppKit
import Foundation
import ImageIO
import Observation
import SwiftUI

enum SpotifyConsoleTab: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case home = 0
    case playlists = 1
    case liked = 2
    case albums = 3
    case search = 4
    /// Spotify Console settings: audio engine, Spotify Connect devices, account, and the module version.
    case settings = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: tr("Home", "Inicio")
        case .playlists: "Playlists"
        case .liked: tr("Liked Songs", "Me gusta")
        case .albums: tr("Albums", "Álbumes")
        case .search: tr("Search", "Buscar")
        case .settings: tr("Settings", "Ajustes")
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .playlists: "music.note.list"
        case .liked: "heart.fill"
        case .albums: "square.stack.fill"
        case .search: "magnifyingglass"
        case .settings: "gearshape.fill"
        }
    }
}

/// Rows of the Spotify Console Settings tab, in focus order.
enum SpotifySettingsEntry: Identifiable, Equatable, Sendable {
    case homeLayout
    case audioEngine
    case wakeReceiver
    case audioQuality
    case device(SpotifyDevice)
    case signOut

    var id: String {
        switch self {
        case .homeLayout: "homeLayout"
        case .audioEngine: "audioEngine"
        case .wakeReceiver: "wakeReceiver"
        case .audioQuality: "audioQuality"
        case .device(let device): "device-\(device.id)"
        case .signOut: "signOut"
        }
    }
}

/// One focusable item of the Home tab.
enum SpotifyHomeItem: Equatable {
    case shortcut(SpotifyCollection)
    /// Index into `SpotifyService.recentTracks`.
    case recentTrack(Int)
    case artist(SpotifyArtist)
    /// Shown instead of the top artists when the account must be reconnected for `user-top-read`.
    case reconnectForTopArtists
}

/// What the Home tab shows for the active layout. All sections share one focus index, in this order:
/// shortcuts, recently played songs, then top artists (or the reconnect card).
/// Minimized fills all three; Maximized only uses `shortcuts` (recently played contexts as big covers).
struct SpotifyHomeSections {
    var shortcuts: [SpotifyCollection] = []
    var recentTracks: [SpotifyTrack] = []
    var artists: [SpotifyArtist] = []
    var showsTopArtistsReconnect = false

    var recentStart: Int { shortcuts.count }
    var artistsStart: Int { recentStart + recentTracks.count }
    var artistRowCount: Int { artists.count + (showsTopArtistsReconnect ? 1 : 0) }
    var count: Int { artistsStart + artistRowCount }

    func item(at index: Int) -> SpotifyHomeItem? {
        if shortcuts.indices.contains(index) { return .shortcut(shortcuts[index]) }
        if index >= recentStart && index < artistsStart { return .recentTrack(index - recentStart) }
        let artistIndex = index - artistsStart
        if artists.indices.contains(artistIndex) { return .artist(artists[artistIndex]) }
        if showsTopArtistsReconnect && artistIndex == artists.count { return .reconnectForTopArtists }
        return nil
    }

    /// Focus rows as drawn: grids split into rows of `columns`, horizontal shelves are a single row each.
    func rows(columns: Int) -> [Range<Int>] {
        var rows: [Range<Int>] = []
        func addGrid(start: Int, count: Int) {
            var rowStart = start
            while rowStart < start + count {
                rows.append(rowStart..<min(rowStart + columns, start + count))
                rowStart += columns
            }
        }
        addGrid(start: 0, count: shortcuts.count)
        if !recentTracks.isEmpty {
            rows.append(recentStart..<artistsStart)
        }
        if artistRowCount > 0 {
            rows.append(artistsStart..<count)
        }
        return rows
    }
}

enum SpotifyFocusZone: Equatable, Sendable {
    case sidebar
    case content
    case detail
    case searchKeyboard
    case nowPlaying
}

enum SpotifyNowPlayingControl: Int, CaseIterable, Equatable, Sendable {
    case shuffle = 0
    case previous = 1
    case playPause = 2
    case next = 3
    case repeatMode = 4
    case like = 5
    case lyrics = 6
    case devices = 7
    /// Opens the official Spotify app in the foreground (Free / account-less: pick music there).
    case openApp = 8
}

@MainActor
@Observable
final class SpotifyConsoleController {
    static let keyboardRows: [[String]] = [
        ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J"],
        ["K", "L", "M", "N", "O", "P", "Q", "R", "S", "T"],
        ["U", "V", "W", "X", "Y", "Z", "0", "1", "2", "3"],
        ["4", "5", "6", "7", "8", "9", "ESP", "⌫", "LIMPIAR", "BUSCAR"],
    ]
    /// Home: shortcut tiles ("Good afternoon"), recently played songs, and top artists.
    static let homeShortcutLimit = 8
    static let homeRecentLimit = 20
    static let homeTopArtistsLimit = 12
    /// Maximized Home: two rows of four recently played playlists/albums/Liked Songs/artists.
    static let homeMaximizedLimit = 8

    var selectedTab: SpotifyConsoleTab = .home
    /// Mirrors `AppSettingsStore.spotifyHomeLayout` (set by the view).
    var homeLayout: SpotifyHomeLayout = .minimized
    var focusZone: SpotifyFocusZone = .sidebar
    var contentIndex: Int = 0
    var detailIndex: Int = 0 // 0 = Play, 1 = Shuffle, 2+ = tracks
    var keyRow: Int = 0
    var keyCol: Int = 0
    var nowPlayingControl: SpotifyNowPlayingControl = .playPause
    var isShowingDevicePicker: Bool = false
    var devicePickerIndex: Int = 0
    var showLyrics: Bool = true
    var userPinnedLyrics: Bool = false
    var isEditingTextField: Bool = false
    @ObservationIgnored var onOpenAudioQualitySettings: (() -> Void)?
    @ObservationIgnored var onCycleAudioEngine: (() -> Void)?
    @ObservationIgnored var onCycleHomeLayout: (() -> Void)?
    @ObservationIgnored var onOpenSpotifyApp: (() -> Void)?
    @ObservationIgnored var onSetupConnect: (() -> Void)?
    @ObservationIgnored var onSetupUseLocalMode: (() -> Void)?

    func resetToHubEntry() {
        focusZone = .sidebar
        contentIndex = 0
        detailIndex = 0
        isShowingDevicePicker = false
        devicePickerIndex = 0
        isEditingTextField = false
    }

    /// Transport controls shown in Now Playing for the current playback mode.
    static func nowPlayingControls(for service: SpotifyService) -> [SpotifyNowPlayingControl] {
        if service.isLocalOnly {
            return [.shuffle, .previous, .playPause, .next, .repeatMode, .lyrics, .openApp]
        }
        if service.usesLocalPlayback {
            return [.shuffle, .previous, .playPause, .next, .repeatMode, .like, .lyrics, .openApp]
        }
        return [.shuffle, .previous, .playPause, .next, .repeatMode, .like, .lyrics, .devices]
    }

    /// Spotify Connect devices that can be selected (none on Free: playback stays in the Spotify app on this Mac).
    static func visibleDevices(for service: SpotifyService) -> [SpotifyDevice] {
        service.supportsConnectFeatures ? service.devices : []
    }

    /// Home sections for the active layout (Maximized only shows the greeting and recently played contexts).
    func homeSections(for service: SpotifyService) -> SpotifyHomeSections {
        switch homeLayout {
        case .minimized:
            return SpotifyHomeSections(
                shortcuts: service.homeShortcuts(limit: Self.homeShortcutLimit, recentShown: Self.homeRecentLimit),
                recentTracks: Array(service.recentTracks.prefix(Self.homeRecentLimit)),
                artists: Array(service.topArtists.prefix(Self.homeTopArtistsLimit)),
                showsTopArtistsReconnect: service.topArtistsNeedsReconnect && service.topArtists.isEmpty
            )
        case .maximized:
            return SpotifyHomeSections(shortcuts: service.recentContexts(limit: Self.homeMaximizedLimit))
        }
    }

    /// Settings tab rows. The audio engine choice only applies to Spotify Connect (Free always plays in the Spotify app).
    static func settingsEntries(for service: SpotifyService) -> [SpotifySettingsEntry] {
        var entries: [SpotifySettingsEntry] = [.homeLayout]
        if !service.usesLocalPlayback {
            entries.append(.audioEngine)
        }
        entries.append(.wakeReceiver)
        entries.append(.audioQuality)
        entries += visibleDevices(for: service).map(SpotifySettingsEntry.device)
        entries.append(.signOut)
        return entries
    }

    func handleAction(
        _ action: GamepadAction,
        service: SpotifyService,
        gridColumns: Int,
        onReturnToHub: () -> Void
    ) {
        guard service.isAvailable else {
            handleSetupAction(action, service: service, onReturnToHub: onReturnToHub)
            return
        }

        // Global playback controls while navigating the Spotify console
        switch action {
        case .secondary: // X
            if !isEditingTextField {
                Task { await service.togglePlayPause() }
                return
            }
        case .leftShoulder: // LB
            Task { await service.previousTrack() }
            return
        case .rightShoulder: // RB
            Task { await service.nextTrack() }
            return
        case .leftTrigger: // L2
            Task { await service.seekRelative(deltaMs: -10_000) }
            return
        case .rightTrigger: // R2
            Task { await service.seekRelative(deltaMs: 10_000) }
            return
        case .rightStickClick: // R3
            guard !service.isLocalOnly else { return }
            isShowingDevicePicker = false
            if focusZone == .nowPlaying {
                focusZone = service.selectedCollection != nil ? .detail : .content
            } else if service.playback?.track != nil {
                nowPlayingControl = .playPause
                focusZone = .nowPlaying
            }
            return
        default:
            break
        }

        // Account-less mode is a single Now Playing screen.
        if service.isLocalOnly {
            handleNowPlayingAction(action, service: service, onReturnToHub: onReturnToHub)
            return
        }

        switch focusZone {
        case .sidebar:
            handleSidebarAction(action, service: service, onReturnToHub: onReturnToHub)
        case .content:
            handleContentAction(action, service: service, gridColumns: gridColumns)
        case .detail:
            handleDetailAction(action, service: service)
        case .searchKeyboard:
            handleKeyboardAction(action, service: service)
        case .nowPlaying:
            handleNowPlayingAction(action, service: service, onReturnToHub: onReturnToHub)
        }
    }

    /// Setup screen: A = connect account, Y = use the Spotify app on this Mac without an account, B = Hub.
    private func handleSetupAction(_ action: GamepadAction, service: SpotifyService, onReturnToHub: () -> Void) {
        switch action {
        case .back:
            service.cancelSignIn()
            onReturnToHub()
        case .confirm:
            if !service.isAuthenticating {
                onSetupConnect?()
            }
        case .tertiary:
            onSetupUseLocalMode?()
        default:
            break
        }
    }

    private func handleSidebarAction(_ action: GamepadAction, service: SpotifyService, onReturnToHub: () -> Void) {
        let tabs = SpotifyConsoleTab.allCases
        switch action {
        case .up:
            if selectedTab.rawValue > 0 {
                selectedTab = tabs[selectedTab.rawValue - 1]
                contentIndex = 0
                service.errorMessage = nil
            }
        case .down:
            if selectedTab.rawValue + 1 < tabs.count {
                selectedTab = tabs[selectedTab.rawValue + 1]
                contentIndex = 0
                service.errorMessage = nil
            }
        case .right, .confirm:
            if selectedTab == .search {
                focusZone = .searchKeyboard
            } else if contentItemCount(for: service) > 0 {
                contentIndex = min(contentIndex, contentItemCount(for: service) - 1)
                focusZone = .content
            }
        case .back:
            onReturnToHub()
        default:
            break
        }
    }

    private func handleContentAction(_ action: GamepadAction, service: SpotifyService, gridColumns: Int) {
        if selectedTab == .home, moveInHomeGrid(action, service: service, columns: gridColumns) {
            return
        }
        let count = contentItemCount(for: service)
        let isGrid = (selectedTab == .playlists || selectedTab == .albums)

        switch action {
        case .back:
            focusZone = .sidebar
        case .left:
            if isGrid && contentIndex % gridColumns > 0 {
                contentIndex -= 1
            } else {
                focusZone = .sidebar
            }
        case .right:
            if isGrid && contentIndex + 1 < count {
                contentIndex += 1
            }
        case .up:
            let step = isGrid ? gridColumns : 1
            if contentIndex - step >= 0 {
                contentIndex -= step
            } else if selectedTab == .search {
                focusZone = .searchKeyboard
            }
        case .down:
            let step = isGrid ? gridColumns : 1
            if contentIndex + step < count {
                contentIndex += step
            }
        case .confirm:
            activateContentItem(at: contentIndex, service: service)
        case .tertiary: // Y -> add track to queue
            if let track = trackAtContentIndex(contentIndex, service: service) {
                Task { _ = await service.addToQueue(track) }
            }
        default:
            break
        }
    }

    /// Home sections share one focus index. Arrows follow the rows as drawn (grid rows and horizontal shelves),
    /// so a short last grid row does not shift the column. Returns `false` for non-directional actions.
    private func moveInHomeGrid(_ action: GamepadAction, service: SpotifyService, columns: Int) -> Bool {
        switch action {
        case .left, .right, .up, .down: break
        default: return false
        }
        let rows = homeSections(for: service).rows(columns: columns)
        guard let rowIndex = rows.firstIndex(where: { $0.contains(contentIndex) }) else {
            contentIndex = 0
            return true
        }
        let row = rows[rowIndex]
        let column = contentIndex - row.lowerBound
        switch action {
        case .left:
            if column > 0 {
                contentIndex -= 1
            } else {
                focusZone = .sidebar
            }
        case .right:
            if contentIndex + 1 < row.upperBound {
                contentIndex += 1
            }
        case .up:
            if rowIndex > 0 {
                let target = rows[rowIndex - 1]
                contentIndex = min(target.lowerBound + column, target.upperBound - 1)
            }
        case .down:
            if rowIndex + 1 < rows.count {
                let target = rows[rowIndex + 1]
                contentIndex = min(target.lowerBound + column, target.upperBound - 1)
            }
        default:
            break
        }
        return true
    }

    private func handleDetailAction(_ action: GamepadAction, service: SpotifyService) {
        guard let collection = service.selectedCollection else {
            focusZone = .content
            return
        }
        let maxIndex = 1 + service.selectedCollectionTracks.count
        switch action {
        case .back:
            service.closeCollection()
            focusZone = .content
        case .left:
            if detailIndex == 1 {
                detailIndex = 0
            } else if detailIndex == 0 {
                service.closeCollection()
                focusZone = .sidebar
            }
        case .right:
            if detailIndex == 0 {
                detailIndex = 1
            }
        case .up:
            if detailIndex == 2 {
                detailIndex = 0
            } else if detailIndex > 0 {
                detailIndex -= 1
            }
        case .down:
            if detailIndex <= 1 && !service.selectedCollectionTracks.isEmpty {
                detailIndex = 2
            } else if detailIndex + 1 <= maxIndex {
                detailIndex += 1
            }
        case .confirm:
            if detailIndex == 0 {
                Task { await service.playCollection(collection, shuffle: false) }
            } else if detailIndex == 1 {
                Task { await service.playCollection(collection, shuffle: true) }
            } else {
                let idx = detailIndex - 2
                if service.selectedCollectionTracks.indices.contains(idx) {
                    let track = service.selectedCollectionTracks[idx]
                    Task { await service.playTrack(track, inContextURI: collection.uri) }
                }
            }
        case .tertiary: // Y -> add to queue
            let idx = detailIndex - 2
            if service.selectedCollectionTracks.indices.contains(idx) {
                let track = service.selectedCollectionTracks[idx]
                Task { _ = await service.addToQueue(track) }
            }
        default:
            break
        }
    }

    private func handleKeyboardAction(_ action: GamepadAction, service: SpotifyService) {
        let rows = Self.keyboardRows
        switch action {
        case .back:
            focusZone = .sidebar
        case .left:
            if keyCol > 0 {
                keyCol -= 1
            } else {
                focusZone = .sidebar
            }
        case .right:
            if keyCol + 1 < rows[keyRow].count {
                keyCol += 1
            }
        case .up:
            if keyRow > 0 {
                keyRow -= 1
                keyCol = min(keyCol, rows[keyRow].count - 1)
            }
        case .down:
            if keyRow + 1 < rows.count {
                keyRow += 1
                keyCol = min(keyCol, rows[keyRow].count - 1)
            } else if contentItemCount(for: service) > 0 {
                contentIndex = 0
                focusZone = .content
            }
        case .confirm:
            pressVirtualKey(rows[keyRow][keyCol], service: service)
        default:
            break
        }
    }

    func pressVirtualKey(_ key: String, service: SpotifyService) {
        switch key {
        case "ESP":
            service.searchQuery.append(" ")
        case "⌫":
            if !service.searchQuery.isEmpty {
                service.searchQuery.removeLast()
            }
        case "LIMPIAR":
            service.searchQuery = ""
            service.searchTracks = []
            service.searchCollections = []
        case "BUSCAR":
            Task { await service.performSearch() }
            focusZone = .content
            contentIndex = 0
        default:
            service.searchQuery.append(key.lowercased())
        }
    }

    func openDevicePicker(service: SpotifyService) {
        devicePickerIndex = Self.visibleDevices(for: service).firstIndex(where: \.isActive) ?? 0
        isShowingDevicePicker = true
    }

    func toggleLyrics(service: SpotifyService) {
        showLyrics.toggle()
        userPinnedLyrics = showLyrics
        if showLyrics {
            service.loadLyricsIfNeeded(for: service.nowPlayingTrack)
        }
    }

    private func handleNowPlayingAction(_ action: GamepadAction, service: SpotifyService, onReturnToHub: () -> Void) {
        if isShowingDevicePicker {
            let devices = Self.visibleDevices(for: service)
            let totalRows = devices.count + 1 // last row = start/update local receiver
            switch action {
            case .up:
                if devicePickerIndex > 0 { devicePickerIndex -= 1 }
            case .down:
                if devicePickerIndex + 1 < totalRows { devicePickerIndex += 1 }
            case .confirm:
                if devices.indices.contains(devicePickerIndex) {
                    let chosen = devices[devicePickerIndex]
                    let shouldPlay = service.playback?.isPlaying ?? true
                    isShowingDevicePicker = false
                    Task { await service.transferPlayback(to: chosen, play: shouldPlay) }
                } else {
                    Task {
                        _ = await service.wakeLocalReceiverAndWaitForDevice()
                        await service.refreshPlaybackState(includeDevices: true)
                    }
                }
            case .back:
                isShowingDevicePicker = false
            default:
                break
            }
            return
        }

        let controls = Self.nowPlayingControls(for: service)
        // The control set changes with the playback mode (e.g. Devices ↔ Open Spotify); recover a valid focus.
        var currentIndex = controls.firstIndex(of: nowPlayingControl)
        if currentIndex == nil {
            nowPlayingControl = .playPause
            currentIndex = controls.firstIndex(of: .playPause)
        }
        switch action {
        case .back:
            if service.isLocalOnly {
                onReturnToHub()
            } else {
                focusZone = service.selectedCollection != nil ? .detail : .content
            }
        case .left:
            if let currentIndex, currentIndex > 0 {
                nowPlayingControl = controls[currentIndex - 1]
            }
        case .right:
            if let currentIndex, currentIndex + 1 < controls.count {
                nowPlayingControl = controls[currentIndex + 1]
            }
        case .up:
            Task { await service.seekRelative(deltaMs: 10_000) }
        case .down:
            Task { await service.seekRelative(deltaMs: -10_000) }
        case .tertiary:
            if service.isLocalOnly {
                onOpenSpotifyApp?()
            } else {
                Task { await service.toggleLikeCurrentTrack() }
            }
        case .confirm:
            switch nowPlayingControl {
            case .shuffle: Task { await service.toggleShuffle() }
            case .previous: Task { await service.previousTrack() }
            case .playPause: Task { await service.togglePlayPause() }
            case .next: Task { await service.nextTrack() }
            case .repeatMode: Task { await service.cycleRepeat() }
            case .like: Task { await service.toggleLikeCurrentTrack() }
            case .lyrics: toggleLyrics(service: service)
            case .devices: openDevicePicker(service: service)
            case .openApp: onOpenSpotifyApp?()
            }
        default:
            break
        }
    }

    func contentItemCount(for service: SpotifyService) -> Int {
        switch selectedTab {
        case .home:
            return homeSections(for: service).count
        case .playlists:
            return service.playlists.count
        case .liked:
            return service.likedTracks.count
        case .albums:
            return service.albums.count
        case .search:
            return service.searchTracks.count + service.searchCollections.count
        case .settings:
            return Self.settingsEntries(for: service).count
        }
    }

    private func trackAtContentIndex(_ index: Int, service: SpotifyService) -> SpotifyTrack? {
        switch selectedTab {
        case .home:
            guard case .recentTrack(let trackIdx)? = homeSections(for: service).item(at: index),
                  service.recentTracks.indices.contains(trackIdx) else { return nil }
            return service.recentTracks[trackIdx]
        case .liked:
            return service.likedTracks.indices.contains(index) ? service.likedTracks[index] : nil
        case .search:
            return service.searchTracks.indices.contains(index) ? service.searchTracks[index] : nil
        default:
            return nil
        }
    }

    func activateContentItem(at index: Int, service: SpotifyService) {
        switch selectedTab {
        case .home:
            switch homeSections(for: service).item(at: index) {
            case .shortcut(let collection):
                openHomeShortcut(collection, service: service)
            case .recentTrack(let trackIdx):
                Task { await service.playTracks(service.recentTracks, startingAt: trackIdx) }
            case .artist(let artist):
                Task { await service.playArtist(artist) }
            case .reconnectForTopArtists:
                onSetupConnect?()
            case nil:
                break
            }
        case .playlists:
            if service.playlists.indices.contains(index) {
                openDetail(service.playlists[index], service: service)
            }
        case .liked:
            if service.likedTracks.indices.contains(index) {
                Task { await service.playLikedTrack(at: index) }
            }
        case .albums:
            if service.albums.indices.contains(index) {
                openDetail(service.albums[index], service: service)
            }
        case .search:
            if service.searchTracks.indices.contains(index) {
                Task { await service.playTracks(service.searchTracks, startingAt: index) }
            } else {
                let colIdx = index - service.searchTracks.count
                if service.searchCollections.indices.contains(colIdx) {
                    openDetail(service.searchCollections[colIdx], service: service)
                }
            }
        case .settings:
            let entries = Self.settingsEntries(for: service)
            guard entries.indices.contains(index) else { return }
            switch entries[index] {
            case .homeLayout:
                onCycleHomeLayout?()
            case .audioEngine:
                onCycleAudioEngine?()
            case .wakeReceiver:
                Task {
                    _ = await service.wakeLocalReceiverAndWaitForDevice()
                    await service.refreshPlaybackState(includeDevices: true)
                }
            case .audioQuality:
                onOpenAudioQualitySettings?()
            case .device(let device):
                Task { await service.transferPlayback(to: device, play: true) }
            case .signOut:
                service.signOut()
            }
        }
    }

    func openDetail(_ collection: SpotifyCollection, service: SpotifyService) {
        detailIndex = 0
        focusZone = .detail
        Task { await service.openCollection(collection) }
    }

    /// Opens a Home tile: Liked Songs goes to its tab, an artist starts playing (there is no artist page), and
    /// playlists/albums open their detail.
    func openHomeShortcut(_ collection: SpotifyCollection, service: SpotifyService) {
        if collection.isLikedSongs {
            selectedTab = .liked
            contentIndex = 0
            focusZone = .content
            service.errorMessage = nil
        } else if collection.isArtist {
            focusZone = .content
            Task { await service.playCollection(collection) }
        } else {
            openDetail(collection, service: service)
        }
    }
}

/// Native 10-foot Spotify interface inside Slumber (console / Apple TV style).
/// Fully navigable with a gamepad, keyboard, and mouse. Uses the active palette with Spotify green accent `#1DB954`.
struct SpotifyConsoleView: View {
    private static let spotifyGreen = Color(hex: 0x1DB954)

    @Bindable var service: SpotifyService
    @Bindable var ui: SpotifyConsoleController
    @Bindable var settings: AppSettingsStore
    let launcher: AppLauncherService
    let displayMode: ActiveDisplayMode
    let onReturnToHub: () -> Void
    let onOpenQuickMenu: () -> Void

    @FocusState private var searchFieldFocused: Bool
    @State private var copiedRedirectURI: Bool = false
    @Environment(\.slumberTopSafeInset) private var topSafeInset

    private var theme: SlumberTheme { settings.theme }
    private var isTV: Bool { displayMode == .tv }
    private var gridColumns: Int { isTV ? 4 : 4 }

    /// Now Playing fills the screen when expanded (R3) and is the whole UI in account-less mode.
    private var isShowingNowPlaying: Bool {
        service.isLocalOnly || ui.focusZone == .nowPlaying
    }

    /// The full device list is only polled while the Settings tab or the floating device list is visible.
    private var isDeviceListVisible: Bool {
        service.supportsConnectFeatures
            && ((ui.selectedTab == .settings && ui.focusZone != .nowPlaying) || ui.isShowingDevicePicker)
    }

    var body: some View {
        Group {
            if !service.isAvailable {
                setupView
            } else if isShowingNowPlaying {
                nowPlayingView
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        sidebar
                        Divider().opacity(0.12)
                        mainContentArea
                    }

                    // Observes `nowPlayingTrack` (changes once per song); progress updates stay inside the bar.
                    if service.nowPlayingTrack != nil {
                        SpotifyMiniPlayerBar(service: service, theme: theme, accentColor: Self.spotifyGreen) {
                            ui.nowPlayingControl = .playPause
                            ui.focusZone = .nowPlaying
                        }
                        .padding(.horizontal, 28)
                        .padding(.bottom, 10)
                    }

                    footerBar
                        .padding(.horizontal, 28)
                        .padding(.bottom, 18)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if service.isAvailable && isShowingNowPlaying {
                let track = service.nowPlayingTrack
                SpotifyBlurredBackdrop(artworkURL: track?.thumbnailURL ?? track?.artworkURL)
                    .equatable()
            } else {
                SlumberBackdrop(theme: theme, focusedAccentGlow: Self.spotifyGreen.opacity(0.20))
            }
        }
        .onAppear {
            service.setClientID(settings.spotifyClientID)
            service.isLocalModeEnabled = settings.spotifyLocalModeEnabled
            service.setConsoleVisible(true)
            ui.onOpenAudioQualitySettings = { openPreferredReceiverForQuality() }
            ui.onCycleAudioEngine = { cycleAudioEngine() }
            ui.onCycleHomeLayout = { cycleHomeLayout() }
            ui.homeLayout = settings.spotifyHomeLayout
            ui.onOpenSpotifyApp = { openOfficialSpotifyApp() }
            ui.onSetupConnect = { service.startSignIn(withClientID: settings.spotifyClientID) }
            ui.onSetupUseLocalMode = { enableLocalMode() }
            ui.resetToHubEntry()
            service.setDeviceListVisible(isDeviceListVisible)
            if isShowingNowPlaying && ui.showLyrics {
                service.loadLyricsIfNeeded(for: service.nowPlayingTrack)
            }
        }
        .onDisappear {
            service.setConsoleVisible(false)
            service.setDeviceListVisible(false)
            ui.isEditingTextField = false
        }
        .onChange(of: searchFieldFocused) { _, focused in
            ui.isEditingTextField = focused
        }
        .onChange(of: isDeviceListVisible) { _, visible in
            service.setDeviceListVisible(visible)
        }
        .onChange(of: settings.spotifyHomeLayout) { _, layout in
            ui.homeLayout = layout
        }
        .onChange(of: isShowingNowPlaying) { _, showing in
            if showing && ui.showLyrics {
                service.loadLyricsIfNeeded(for: service.nowPlayingTrack)
            }
        }
        .onChange(of: service.nowPlayingTrack?.id) { _, _ in
            if isShowingNowPlaying && ui.showLyrics {
                service.loadLyricsIfNeeded(for: service.nowPlayingTrack)
            }
        }
    }

    private func enableLocalMode() {
        service.cancelSignIn()
        settings.spotifyLocalModeEnabled = true
        service.isLocalModeEnabled = true
        service.errorMessage = nil
        service.statusMessage = nil
        ui.nowPlayingControl = .playPause
    }

    private func leaveLocalModeToLinkAccount() {
        settings.spotifyLocalModeEnabled = false
        service.isLocalModeEnabled = false
        ui.resetToHubEntry()
    }

    private func cycleHomeLayout() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
            settings.spotifyHomeLayout = settings.spotifyHomeLayout.next
        }
    }

    /// Same cycle as the Spotify options in the Hub: Spotifast → official Spotify → Connect only.
    private func cycleAudioEngine() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
            settings.spotifyAudioReceiver = settings.spotifyAudioReceiver?.next ?? .spotifast
        }
    }

    private func openOfficialSpotifyApp() {
        switch launcher.launchSpotifyExternalApp(preference: .spotify, forceFullScreen: settings.forceExternalAppsFullScreen) {
        case .launched:
            service.errorMessage = nil
        case .notInstalled, .failed:
            service.errorMessage = SpotifyService.localAppMissingMessage
        }
    }

    // MARK: - Setup / PKCE Connect View

    private var setupView: some View {
        let receiverLabel = effectiveReceiverLabel
        return VStack(spacing: 22) {
            HStack {
                Button(action: onReturnToHub) {
                    HStack(spacing: 7) {
                        Image(systemName: "chevron.left")
                        Text(tr("Back to Hub", "Volver al Hub"))
                    }
                    .font(.system(size: 13.5, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .background(theme.surfacePill, in: Capsule())
                    .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.horizontal, 44)
            .padding(.top, max(28, topSafeInset + 8))

            Spacer()

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Self.spotifyGreen)
                            .frame(width: 52, height: 52)
                            .shadow(color: Self.spotifyGreen.opacity(0.45), radius: 14)
                        Image(systemName: "waveform")
                            .font(.system(size: 24, weight: .heavy))
                            .foregroundStyle(.black)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Connect Spotify Console", "Conectar Spotify Consola"))
                            .font(.system(size: 24, weight: .bold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                        Text(tr("Spotify Free or Premium · Local OAuth PKCE · Does not modify Spotify or Spotifast", "Spotify Free o Premium · OAuth PKCE local · No modifica tu app de Spotify ni Spotifast"))
                            .font(.system(size: 13, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    stepRow("1", tr("Open the Spotify Developer Dashboard and create an app (you do not need to save a Client Secret).", "Abre Spotify Developer Dashboard y crea una app (no hace falta guardar ningún Client Secret).")) {
                        Button {
                            NSWorkspace.shared.open(SpotifyService.developerDashboardURL)
                        } label: {
                            Label(tr("Open Dashboard", "Abrir Dashboard"), systemImage: "safari.fill")
                                .font(.system(size: 12, weight: .bold, design: .default))
                                .foregroundStyle(theme.activeBadgeForeground)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(theme.activeBadgeBackground, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    stepRow("2", tr("Paste this exact loopback address in Redirect URIs (Spotify 2026 does not support localhost):", "En Redirect URIs pega exactamente esta dirección loopback (Spotify 2026 no admite localhost):")) {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(SpotifyService.redirectURI, forType: .string)
                            copiedRedirectURI = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(2))
                                copiedRedirectURI = false
                            }
                        } label: {
                            Label(copiedRedirectURI ? tr("Copied!", "¡Copiada!") : SpotifyService.redirectURI, systemImage: copiedRedirectURI ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(copiedRedirectURI ? .black : theme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(copiedRedirectURI ? Self.spotifyGreen : theme.surfacePill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("3. Paste your Client ID (saved in Settings; tokens are stored in the macOS Keychain):", "3. Pega tu Client ID (se guarda en tus ajustes; los tokens van al Llavero de macOS):"))
                            .font(.system(size: 13, weight: .semibold, design: .default))
                            .foregroundStyle(theme.textPrimary)

                        TextField(tr("e.g. 9f3c2a1b4d5e6f708192a3b4c5d6e7f8", "Ej. 9f3c2a1b4d5e6f708192a3b4c5d6e7f8"), text: $settings.spotifyClientID)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(theme.backgroundBase.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(theme.borderElevated, lineWidth: 1)
                            )
                            .focused($searchFieldFocused)
                    }
                }

                // Local audio receiver selector
                HStack(spacing: 12) {
                    Image(systemName: "hifispeaker.fill")
                        .foregroundStyle(Self.spotifyGreen)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Audio Engine on This Mac", "Motor de audio en este Mac"))
                            .font(.system(size: 13, weight: .bold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                        Text(tr("Starts in the background when no other Spotify Connect device is active", "Se inicia oculto en segundo plano si no hay otro dispositivo Spotify Connect activo"))
                            .font(.system(size: 11.5, weight: .medium, design: .default))
                            .foregroundStyle(theme.textMuted)
                    }
                    Spacer()
                    Button {
                        settings.spotifyAudioReceiver = settings.spotifyAudioReceiver?.next ?? .spotifast
                    } label: {
                        Text(receiverLabel)
                            .font(.system(size: 12, weight: .bold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(theme.surfacePill, in: Capsule())
                            .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(theme.backgroundBase.opacity(0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                if let error = service.errorMessage {
                    Text(error)
                        .font(.system(size: 12.5, weight: .semibold, design: .default))
                        .foregroundStyle(Color(hex: 0xFCA5A5))
                } else if let status = service.statusMessage {
                    Text(status)
                        .font(.system(size: 12.5, weight: .semibold, design: .default))
                        .foregroundStyle(Self.spotifyGreen)
                }

                HStack(spacing: 12) {
                    Spacer()
                    if service.isAuthenticating {
                        Button(tr("Cancel", "Cancelar")) {
                            service.cancelSignIn()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 13.5, weight: .bold, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(theme.surfacePill, in: Capsule())
                    }

                    Button {
                        service.startSignIn(withClientID: settings.spotifyClientID)
                    } label: {
                        HStack(spacing: 8) {
                            if service.isAuthenticating {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "link.circle.fill")
                            }
                            Text(service.isAuthenticating ? tr("Waiting for authorization…", "Esperando autorización…") : tr("Connect to Spotify", "Conectar con Spotify"))
                        }
                        .font(.system(size: 14, weight: .bold, design: .default))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 11)
                        .background(Self.spotifyGreen, in: Capsule())
                        .shadow(color: Self.spotifyGreen.opacity(0.45), radius: 12)
                    }
                    .buttonStyle(.plain)
                    .disabled(service.isAuthenticating)
                }

                localModeCard
            }
            .padding(28)
            .frame(maxWidth: 680)
            .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(theme.borderElevated, lineWidth: 1.2)
            )

            Spacer()

            HStack(spacing: 18) {
                ConsoleKeycapHint(button: .a, label: tr("Connect account", "Conectar cuenta"), theme: theme, emphasized: true)
                ConsoleKeycapHint(button: .y, label: tr("Use without account", "Usar sin cuenta"), theme: theme)
                ConsoleKeycapHint(button: .b, label: "Hub", theme: theme)
            }
            .padding(.bottom, 24)
        }
    }

    /// Account-less path. Since February 2026 Spotify only keeps Developer Dashboard apps working when their owner
    /// has Premium, so most Spotify Free users cannot create their own Client ID.
    private var localModeCard: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "macbook.and.iphone")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Self.spotifyGreen)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 5) {
                Text(tr("On Spotify Free?", "¿Tienes Spotify Free?"))
                    .font(.system(size: 13.5, weight: .bold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                Text(tr(
                    "Spotify only lets Premium accounts own a working Client ID. Without one, Slumber can control the official Spotify app on this Mac with your controller: play/pause, skip, seek, shuffle, and synced lyrics.",
                    "Spotify solo permite que las cuentas Premium tengan un Client ID que funcione. Sin él, Slumber puede controlar la app oficial de Spotify de este Mac con tu mando: reproducir/pausar, saltar, avanzar, aleatorio y letras sincronizadas."
                ))
                .font(.system(size: 12, weight: .medium, design: .default))
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                if !service.isOfficialSpotifyInstalled {
                    Text(tr("Install the official Spotify app from Packages first.", "Primero instala la app oficial de Spotify desde Paquetes."))
                        .font(.system(size: 11.5, weight: .semibold, design: .default))
                        .foregroundStyle(Color(hex: 0xFCD34D))
                }
            }
            Spacer(minLength: 8)
            Button {
                enableLocalMode()
            } label: {
                Text(tr("Use Spotify app (Y)", "Usar app de Spotify (Y)"))
                    .font(.system(size: 12.5, weight: .bold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(theme.surfacePill, in: Capsule())
                    .overlay(Capsule().strokeBorder(Self.spotifyGreen.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(theme.backgroundBase.opacity(0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func stepRow<Trailing: View>(_ number: String, _ text: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(number). \(text)")
                .font(.system(size: 13, weight: .semibold, design: .default))
                .foregroundStyle(theme.textPrimary)
            trailing()
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Self.spotifyGreen)
                        .frame(width: 34, height: 34)
                    Image(systemName: "waveform")
                        .font(.system(size: 16, weight: .heavy))
                        .foregroundStyle(.black)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Spotify")
                        .font(theme.titleFont(size: 18, weight: .bold))
                        .foregroundStyle(theme.textPrimary)
                    if let user = service.userProfile {
                        Text(user.displayName)
                            .font(.system(size: 11, weight: .medium, design: .default))
                            .foregroundStyle(theme.textMuted)
                            .lineLimit(1)
                    }
                    if service.isFreeAccount {
                        Text("Spotify Free")
                            .font(.system(size: 9.5, weight: .heavy, design: .default))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: 0xFCD34D), in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)

            ForEach(SpotifyConsoleTab.allCases) { tab in
                let isSelected = ui.selectedTab == tab
                let isFocused = ui.focusZone == .sidebar && isSelected
                Button {
                    ui.selectedTab = tab
                    ui.contentIndex = 0
                    ui.focusZone = (tab == .search) ? .searchKeyboard : .content
                    service.errorMessage = nil
                    service.closeCollection()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(
                                isFocused ? .black : (isSelected ? Self.spotifyGreen : theme.textSecondary)
                            )
                            .frame(width: 22)
                        Text(tab.title)
                            .font(.system(size: 14.5, weight: .bold, design: .default))
                            .foregroundStyle(isFocused ? .black : theme.textPrimary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        isFocused
                            ? Self.spotifyGreen
                            : (isSelected ? theme.surfacePill : Color.clear),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isFocused ? theme.accentPrimary : Color.clear, lineWidth: 1.5)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Button(action: onOpenQuickMenu) {
                HStack(spacing: 8) {
                    Image(systemName: "slider.horizontal.3")
                    Text(tr("Quick Menu", "Menú rápido"))
                }
                .font(.system(size: 12.5, weight: .semibold, design: .default))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.surfacePanel, in: Capsule())
            }
            .buttonStyle(.plain)

            Button(action: onReturnToHub) {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                    Text(tr("Back to Hub", "Volver al Hub"))
                }
                .font(.system(size: 12.5, weight: .semibold, design: .default))
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(theme.surfacePill, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, max(26, topSafeInset + 8))
        .padding(.bottom, 26)
        .padding(.horizontal, 18)
        .frame(width: isTV ? 250 : 224)
        .background(theme.isLight ? Color.black.opacity(0.05) : Color.black.opacity(0.22))
    }

    // MARK: - Main Content Area

    @ViewBuilder
    private var mainContentArea: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = service.errorMessage {
                bannerPill(error, isError: true)
            } else if let status = service.statusMessage {
                bannerPill(status, isError: false)
            }

            if let collection = service.selectedCollection, ui.focusZone == .detail {
                collectionDetailView(collection)
            } else {
                switch ui.selectedTab {
                case .home: homeTabView
                case .playlists: collectionsGridView(title: tr("Your Playlists", "Tus Playlists"), items: service.playlists, emptyText: tr("No playlists found.", "No se encontraron playlists."))
                case .liked: tracksListView(title: tr("Liked Songs", "Canciones que te gustan"), tracks: service.likedTracks, contextURI: nil, isLikedList: true, emptyText: tr("You have no saved songs yet.", "Aún no tienes canciones guardadas."))
                case .albums: collectionsGridView(title: tr("Saved Albums", "Álbumes guardados"), items: service.albums, emptyText: tr("You have no saved albums yet.", "Aún no tienes álbumes guardados."))
                case .search: searchTabView
                case .settings: settingsTabView
                }
            }
        }
        .padding(.horizontal, 34)
        .padding(.top, max(26, topSafeInset + 8))
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func bannerPill(_ text: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? Color(hex: 0xF87171) : Self.spotifyGreen)
            Text(text)
                .font(.system(size: 12.5, weight: .semibold, design: .default))
                .foregroundStyle(theme.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder((isError ? Color(hex: 0xF87171) : Self.spotifyGreen).opacity(0.4), lineWidth: 1)
        )
    }

    /// Spotify-style Home.
    /// - Minimized: greeting, shortcut tiles, a "Recently played" songs shelf, and "Your top artists".
    /// - Maximized: greeting and recently played as big Hub-style covers (first row inside a Dock panel).
    private var homeTabView: some View {
        let sections = ui.homeSections(for: service)
        let nowPlaying = service.nowPlayingTrack
        let focusedIndex: Int? = ui.focusZone == .content ? ui.contentIndex : nil
        let columns = Array(repeating: GridItem(.flexible(), spacing: isTV ? 18 : 14), count: gridColumns)

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    homeGreetingHeader(language: settings.appLanguage)

                    if service.isFreeAccount {
                        freeAccountInfo
                    }

                    if ui.homeLayout == .maximized {
                        maximizedRecents(sections, nowPlaying: nowPlaying, focusedIndex: focusedIndex)
                    } else {
                        if !sections.shortcuts.isEmpty {
                            LazyVGrid(columns: columns, spacing: isTV ? 14 : 12) {
                                ForEach(Array(sections.shortcuts.enumerated()), id: \.element.id) { idx, col in
                                    homeTile(
                                        title: col.name,
                                        subtitle: nil,
                                        artworkURL: col.thumbnailURL ?? col.artworkURL,
                                        fallbackSymbol: col.isAlbum ? "opticaldisc.fill" : "music.note.list",
                                        isCurrent: col.isAlbum && nowPlaying?.albumURI == col.uri,
                                        showsPlayOnFocus: false,
                                        isFocused: focusedIndex == idx
                                    ) {
                                        ui.contentIndex = idx
                                        ui.openHomeShortcut(col, service: service)
                                    }
                                    .id(Self.homeItemID(idx))
                                }
                            }
                        }

                        if !sections.recentTracks.isEmpty {
                            homeShelf(
                                title: tr("Recently played", "Escuchado recientemente"),
                                anchorID: Self.homeRecentRowID,
                                range: sections.recentStart..<sections.artistsStart
                            ) {
                                ForEach(Array(sections.recentTracks.enumerated()), id: \.element.id) { offset, track in
                                    let idx = sections.recentStart + offset
                                    homeSongCard(track, isCurrent: nowPlaying?.id == track.id, isFocused: focusedIndex == idx) {
                                        ui.contentIndex = idx
                                        ui.focusZone = .content
                                        Task { await service.playTracks(service.recentTracks, startingAt: offset) }
                                    }
                                    .id(Self.homeItemID(idx))
                                }
                            }
                        }

                        if sections.artistRowCount > 0 {
                            homeShelf(
                                title: tr("Your top artists", "Tus artistas favoritos"),
                                anchorID: Self.homeArtistsRowID,
                                range: sections.artistsStart..<sections.count
                            ) {
                                ForEach(Array(sections.artists.enumerated()), id: \.element.id) { offset, artist in
                                    let idx = sections.artistsStart + offset
                                    homeArtistCard(artist, isFocused: focusedIndex == idx) {
                                        ui.contentIndex = idx
                                        ui.focusZone = .content
                                        Task { await service.playArtist(artist) }
                                    }
                                    .id(Self.homeItemID(idx))
                                }
                                if sections.showsTopArtistsReconnect {
                                    let idx = sections.artistsStart + sections.artists.count
                                    homeReconnectCard(isFocused: focusedIndex == idx) {
                                        ui.contentIndex = idx
                                        service.startSignIn(withClientID: settings.spotifyClientID)
                                    }
                                    .id(Self.homeItemID(idx))
                                }
                            }
                        }
                    }

                    if sections.count == 0 && !service.isLoadingLibrary {
                        Text(tr("Your library is empty or still loading. Press Menu or reload.", "Tu biblioteca está vacía o aún cargando. Pulsa Menú o recarga."))
                            .font(.system(size: 14, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .padding(.horizontal, -8)
            .onChange(of: ui.contentIndex) { _, target in
                guard ui.focusZone == .content, ui.selectedTab == .home else { return }
                // Shelves scroll sideways on their own; vertically the whole shelf is brought into view.
                let anchor: String = if target >= sections.recentStart && target < sections.artistsStart {
                    Self.homeRecentRowID
                } else if target >= sections.artistsStart {
                    Self.homeArtistsRowID
                } else {
                    Self.homeItemID(target)
                }
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(anchor, anchor: .center)
                }
            }
        }
    }

    private static let homeRecentRowID = "home-row-recent"
    private static let homeArtistsRowID = "home-row-artists"

    private static func homeItemID(_ index: Int) -> String {
        "home-\(index)"
    }

    /// Greeting that follows the time of day and the app language (Spanish greetings follow Spanish meal times).
    private func homeGreetingHeader(language: AppLanguage) -> some View {
        HStack(alignment: .center) {
            TimelineView(.everyMinute) { context in
                Text(Self.homeGreeting(at: context.date, language: language))
                    .font(.system(size: isTV ? 38 : 32, weight: .bold, design: .default))
                    .tracking(-0.5)
                    .foregroundStyle(theme.textPrimary)
            }
            Spacer()
            if service.isLoadingLibrary {
                ProgressView().controlSize(.small).tint(Self.spotifyGreen)
            }
        }
    }

    private static func homeGreeting(at date: Date, language: AppLanguage) -> String {
        let hour = Calendar.current.component(.hour, from: date)
        switch language {
        case .spanish:
            switch hour {
            case 6..<14: return "Buenos días"
            case 14..<21: return "Buenas tardes"
            default: return "Buenas noches"
            }
        case .english:
            switch hour {
            case 5..<12: return "Good morning"
            case 12..<18: return "Good afternoon"
            default: return "Good evening"
            }
        }
    }

    private func homeSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: isTV ? 25 : 22, weight: .bold, design: .default))
            .tracking(-0.3)
            .foregroundStyle(theme.textPrimary)
    }

    /// Horizontal shelf (Spotify's "Recently played" / "Your top artists") that scrolls sideways to the focused card.
    private func homeShelf<Content: View>(
        title: String,
        anchorID: String,
        range: Range<Int>,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let cards = content()
        return VStack(alignment: .leading, spacing: 6) {
            homeSectionHeader(title)
                .padding(.top, 10)
            ScrollViewReader { rowProxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: isTV ? 14 : 10) {
                        cards
                    }
                    .padding(.vertical, 8)
                }
                .padding(.horizontal, -10)
                .onChange(of: ui.contentIndex) { _, target in
                    guard ui.focusZone == .content, ui.selectedTab == .home, range.contains(target) else { return }
                    withAnimation(.easeOut(duration: 0.18)) {
                        rowProxy.scrollTo(Self.homeItemID(target), anchor: .center)
                    }
                }
            }
        }
        .id(anchorID)
    }

    /// Maximized Home: the 8 most recent playlists/albums/Liked Songs/artists as big 1.62:1 covers like the Slumber
    /// Hub. The first row of four sits inside a Dock panel, the second row below it.
    @ViewBuilder
    private func maximizedRecents(_ sections: SpotifyHomeSections, nowPlaying: SpotifyTrack?, focusedIndex: Int?) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: isTV ? 30 : 22), count: gridColumns)
        let items = Array(sections.shortcuts.enumerated())
        let firstRow = Array(items.prefix(gridColumns))
        let otherRows = Array(items.dropFirst(gridColumns))

        if !items.isEmpty {
            homeSectionHeader(tr("Recently played", "Escuchado recientemente"))

            LazyVGrid(columns: columns, spacing: isTV ? 30 : 22) {
                ForEach(firstRow, id: \.element.id) { index, collection in
                    maximizedCover(collection, index: index, nowPlaying: nowPlaying, focusedIndex: focusedIndex)
                }
            }
            .padding(.horizontal, isTV ? 24 : 18)
            .padding(.top, isTV ? 22 : 16)
            .padding(.bottom, isTV ? 16 : 12)
            .slumberMacOSPanelSurface(theme: theme, cornerRadius: isTV ? 28 : 24, fill: theme.dockSurface)

            if !otherRows.isEmpty {
                LazyVGrid(columns: columns, spacing: isTV ? 30 : 24) {
                    ForEach(otherRows, id: \.element.id) { index, collection in
                        maximizedCover(collection, index: index, nowPlaying: nowPlaying, focusedIndex: focusedIndex)
                    }
                }
                .padding(.horizontal, isTV ? 24 : 18)
                .padding(.top, 8)
            }
        }
    }

    private func maximizedCover(_ collection: SpotifyCollection, index: Int, nowPlaying: SpotifyTrack?, focusedIndex: Int?) -> some View {
        homeCoverCard(
            collection,
            isCurrent: collection.isAlbum && nowPlaying?.albumURI == collection.uri,
            isFocused: focusedIndex == index
        ) {
            ui.contentIndex = index
            ui.focusZone = .content
            ui.openHomeShortcut(collection, service: service)
        }
        .id(Self.homeItemID(index))
    }

    private var freeAccountInfo: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Color(hex: 0xFCD34D))
            Text(tr(
                "Spotify Free: music plays in the Spotify app on this Mac (with ads). The queue and switching to other devices require Premium.",
                "Spotify Free: la música suena en la app de Spotify de este Mac (con anuncios). La cola y cambiar a otros dispositivos requieren Premium."
            ))
            .font(.system(size: 12.5, weight: .medium, design: .default))
            .foregroundStyle(theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func collectionsGridView(title: String, items: [SpotifyCollection], emptyText: String) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    Text(title)
                        .font(.system(size: 28, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)

                    if items.isEmpty {
                        Text(service.isLoadingLibrary ? tr("Loading…", "Cargando…") : emptyText)
                            .font(.system(size: 14, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    } else {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 20), count: gridColumns),
                            spacing: 24
                        ) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, col in
                                collectionCard(col, isFocused: ui.focusZone == .content && ui.contentIndex == idx) {
                                    ui.contentIndex = idx
                                    ui.openDetail(col, service: service)
                                }
                                .id(idx)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .padding(.horizontal, -14)
            .onChange(of: ui.contentIndex) { _, target in
                if ui.focusZone == .content {
                    withAnimation(.easeOut(duration: 0.16)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
    }

    private func tracksListView(title: String, tracks: [SpotifyTrack], contextURI: String?, isLikedList: Bool = false, emptyText: String) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .font(.system(size: 28, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)

                    if tracks.isEmpty {
                        Text(service.isLoadingLibrary ? tr("Loading…", "Cargando…") : emptyText)
                            .font(.system(size: 14, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                                trackRow(
                                    track,
                                    isPlaying: service.nowPlayingTrack?.id == track.id,
                                    isFocused: ui.focusZone == .content && ui.contentIndex == idx
                                ) {
                                    ui.contentIndex = idx
                                    ui.focusZone = .content
                                    Task {
                                        if isLikedList {
                                            await service.playLikedTrack(at: idx)
                                        } else if let contextURI {
                                            await service.playTrack(track, inContextURI: contextURI)
                                        } else {
                                            await service.playTracks(tracks, startingAt: idx)
                                        }
                                    }
                                }
                                .id(idx)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .padding(.horizontal, -8)
            .onChange(of: ui.contentIndex) { _, target in
                if ui.focusZone == .content {
                    withAnimation(.easeOut(duration: 0.16)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
    }

    private func collectionDetailView(_ collection: SpotifyCollection) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 22) {
                        artworkImage(collection.artworkURL, size: isTV ? 168 : 138, cornerRadius: 18)
                            .shadow(color: .black.opacity(0.45), radius: 16, y: 8)

                        VStack(alignment: .leading, spacing: 8) {
                            Text(collection.isAlbum ? tr("ALBUM", "ÁLBUM") : "PLAYLIST")
                                .font(.system(size: 11.5, weight: .heavy, design: .default))
                                .tracking(1.2)
                                .foregroundStyle(Self.spotifyGreen)
                            Text(collection.name)
                                .font(.system(size: isTV ? 30 : 25, weight: .bold, design: .default))
                                .foregroundStyle(theme.textPrimary)
                                .lineLimit(2)
                            Text(collection.subtitle)
                                .font(.system(size: 13.5, weight: .medium, design: .default))
                                .foregroundStyle(theme.textSecondary)

                            HStack(spacing: 12) {
                                detailButton(title: tr("Play", "Reproducir"), icon: "play.fill", isFocused: ui.detailIndex == 0, emphasized: true) {
                                    Task { await service.playCollection(collection, shuffle: false) }
                                }
                                .id(0)

                                detailButton(title: tr("Shuffle", "Aleatorio"), icon: "shuffle", isFocused: ui.detailIndex == 1, emphasized: false) {
                                    Task { await service.playCollection(collection, shuffle: true) }
                                }
                                .id(1)
                            }
                            .padding(.top, 4)
                        }
                        Spacer()
                    }

                    if service.isLoadingCollection {
                        ProgressView(tr("Loading tracks…", "Cargando pistas…")).tint(Self.spotifyGreen)
                    } else if let note = service.selectedCollectionNote {
                        Text(note)
                            .font(.system(size: 13, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                            .padding(14)
                            .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    LazyVStack(spacing: 8) {
                        ForEach(Array(service.selectedCollectionTracks.enumerated()), id: \.element.id) { idx, track in
                            let focusID = idx + 2
                            trackRow(
                                track,
                                isPlaying: service.nowPlayingTrack?.id == track.id,
                                isFocused: ui.detailIndex == focusID
                            ) {
                                ui.detailIndex = focusID
                                Task { await service.playTrack(track, inContextURI: collection.uri) }
                            }
                            .id(focusID)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .padding(.horizontal, -8)
            .onChange(of: ui.detailIndex) { _, target in
                withAnimation(.easeOut(duration: 0.16)) {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
        }
    }

    private func detailButton(title: String, icon: String, isFocused: Bool, emphasized: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13.5, weight: .bold, design: .default))
                .foregroundStyle((isFocused || emphasized) ? .black : theme.textPrimary)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(
                    isFocused ? Self.spotifyGreen : (emphasized ? Self.spotifyGreen.opacity(0.82) : theme.surfacePill),
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(isFocused ? theme.accentPrimary : theme.borderSubtle, lineWidth: isFocused ? 2 : 1)
                )
        }
        .buttonStyle(.plain)
    }

    private var searchTabView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Self.spotifyGreen)
                TextField(tr("Search songs, albums, or playlists…", "Buscar canciones, álbumes o playlists…"), text: $service.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .focused($searchFieldFocused)
                    .onSubmit {
                        searchFieldFocused = false
                        Task { await service.performSearch() }
                        ui.focusZone = .content
                        ui.contentIndex = 0
                    }
                if service.isSearching {
                    ProgressView().controlSize(.small).tint(Self.spotifyGreen)
                } else {
                    Button(tr("Search", "Buscar")) {
                        searchFieldFocused = false
                        Task { await service.performSearch() }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .bold, design: .default))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Self.spotifyGreen, in: Capsule())
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.borderElevated, lineWidth: 1))

            // Compact on-screen keyboard navigable with a controller
            VStack(spacing: 6) {
                ForEach(Array(SpotifyConsoleController.keyboardRows.enumerated()), id: \.offset) { rIdx, row in
                    HStack(spacing: 6) {
                        ForEach(Array(row.enumerated()), id: \.offset) { cIdx, key in
                            let isFocused = ui.focusZone == .searchKeyboard && ui.keyRow == rIdx && ui.keyCol == cIdx
                            let isAction = (key == "BUSCAR")
                            let keyLabel: String = switch key {
                            case "ESP": tr("Space", "Espacio")
                            case "LIMPIAR": tr("Clear", "Limpiar")
                            case "BUSCAR": tr("Search", "Buscar")
                            default: key
                            }
                            Button {
                                ui.focusZone = .searchKeyboard
                                ui.keyRow = rIdx
                                ui.keyCol = cIdx
                                ui.pressVirtualKey(key, service: service)
                            } label: {
                                Text(keyLabel)
                                    .font(.system(size: key.count > 2 ? 11.5 : 13.5, weight: .bold, design: .default))
                                    .foregroundStyle(isFocused || isAction ? .black : theme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 36)
                                    .background(
                                        isFocused ? theme.activeBadgeBackground : (isAction ? Self.spotifyGreen : theme.surfacePill),
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(10)
            .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if !service.searchTracks.isEmpty {
                            sectionLabel(tr("Songs", "Canciones"))
                            ForEach(Array(service.searchTracks.enumerated()), id: \.element.id) { idx, track in
                                trackRow(
                                    track,
                                    isPlaying: service.nowPlayingTrack?.id == track.id,
                                    isFocused: ui.focusZone == .content && ui.contentIndex == idx
                                ) {
                                    ui.focusZone = .content
                                    ui.contentIndex = idx
                                    Task { await service.playTracks(service.searchTracks, startingAt: idx) }
                                }
                                .id(idx)
                            }
                        }

                        if !service.searchCollections.isEmpty {
                            sectionLabel(tr("Albums & Playlists", "Álbumes y playlists"))
                            ForEach(Array(service.searchCollections.enumerated()), id: \.element.id) { offset, col in
                                let idx = service.searchTracks.count + offset
                                collectionRow(col, isFocused: ui.focusZone == .content && ui.contentIndex == idx) {
                                    ui.contentIndex = idx
                                    ui.openDetail(col, service: service)
                                }
                                .id(idx)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
                .padding(.horizontal, -8)
                .onChange(of: ui.contentIndex) { _, target in
                    if ui.focusZone == .content && ui.selectedTab == .search {
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    /// Spotify Console settings (formerly "Devices"): audio engine, Spotify Connect devices, account,
    /// and the module version at the top right.
    private var settingsTabView: some View {
        let receiverLabel = effectiveReceiverLabel
        let isFree = service.usesLocalPlayback
        let entries = SpotifyConsoleController.settingsEntries(for: service)
        let devices = SpotifyConsoleController.visibleDevices(for: service)
        let focusedEntry: SpotifySettingsEntry? = (ui.focusZone == .content && entries.indices.contains(ui.contentIndex))
            ? entries[ui.contentIndex]
            : nil

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 12) {
                        Text(tr("Settings", "Ajustes"))
                            .font(.system(size: 28, weight: .bold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                        Spacer()
                        spotifyConsoleVersionBadge
                    }

                    sectionLabel(tr("Appearance", "Apariencia"))

                    actionDeviceRow(
                        title: tr("Home Layout", "Diseño de Inicio"),
                        subtitle: settings.spotifyHomeLayout == .minimized
                            ? tr("Shortcuts, recently played songs, and your top artists · \(buttonName(.a)) to change", "Accesos directos, canciones recientes y tus artistas favoritos · \(buttonName(.a)) para cambiar")
                            : tr("Recently played as big covers, like the Slumber Hub · \(buttonName(.a)) to change", "Escuchado recientemente con carátulas grandes, como el Hub de Slumber · \(buttonName(.a)) para cambiar"),
                        icon: settings.spotifyHomeLayout == .minimized ? "square.grid.3x2.fill" : "rectangle.grid.2x2.fill",
                        badge: settings.spotifyHomeLayout.label,
                        isActive: false,
                        isDestructive: false,
                        isFocused: focusedEntry == .homeLayout
                    ) {
                        cycleHomeLayout()
                    }
                    .id(SpotifySettingsEntry.homeLayout.id)

                    sectionLabel(tr("Playback", "Reproducción"))
                        .padding(.top, 8)

                    if entries.contains(.audioEngine) {
                        actionDeviceRow(
                            title: tr("Audio Engine on This Mac", "Motor de audio en este Mac"),
                            subtitle: tr("Plays the music when no other Spotify Connect device is active · \(buttonName(.a)) to change", "Reproduce la música si no hay otro dispositivo Spotify Connect activo · \(buttonName(.a)) para cambiar"),
                            icon: "hifispeaker.fill",
                            badge: receiverLabel,
                            isActive: false,
                            isDestructive: false,
                            isFocused: focusedEntry == .audioEngine
                        ) {
                            cycleAudioEngine()
                        }
                        .id(SpotifySettingsEntry.audioEngine.id)
                    }

                    actionDeviceRow(
                        title: service.isWakingReceiver
                            ? tr("Starting receiver…", "Iniciando receptor…")
                            : (isFree
                                ? tr("Start Spotify on This Mac / Refresh", "Iniciar Spotify en este Mac / Actualizar")
                                : tr("Start \(receiverLabel) in Background / Refresh", "Iniciar \(receiverLabel) en segundo plano / Actualizar")),
                        subtitle: isFree
                            ? tr("Opens the official Spotify app hidden, without leaving Slumber", "Abre la app oficial de Spotify oculta, sin salir de Slumber")
                            : tr("Wake the hidden audio engine on this Mac without leaving Slumber", "Despierta el motor de audio oculto en este Mac sin salir de Slumber"),
                        icon: "bolt.horizontal.circle.fill",
                        badge: service.isWakingReceiver ? "…" : tr("Start", "Iniciar"),
                        isActive: false,
                        isDestructive: false,
                        isFocused: focusedEntry == .wakeReceiver
                    ) {
                        Task {
                            _ = await service.wakeLocalReceiverAndWaitForDevice()
                            await service.refreshPlaybackState(includeDevices: true)
                        }
                    }
                    .id(SpotifySettingsEntry.wakeReceiver.id)

                    actionDeviceRow(
                        title: tr("Audio Quality (managed by receiver)", "Calidad de audio (gestionada por el receptor)"),
                        subtitle: isFree
                            ? tr("Set it in the official Spotify app (Settings → Audio quality).", "Ajústala en la app oficial de Spotify (Ajustes → Calidad del audio).")
                            : tr("Spotify Web API does not expose bitrate. Set it in Spotifast (up to 320 kbps) or the official Spotify app (Very High / Lossless).", "Spotify Web API no expone el bitrate. Ajústalo en Spotifast (hasta 320 kbps) o en Spotify oficial (Muy alta / Lossless)."),
                        icon: "slider.horizontal.3",
                        badge: preferredExternalReceiver != nil ? tr("Open App", "Abrir app") : tr("Connect Only", "Solo Connect"),
                        isActive: false,
                        isDestructive: false,
                        isFocused: focusedEntry == .audioQuality
                    ) {
                        openPreferredReceiverForQuality()
                    }
                    .id(SpotifySettingsEntry.audioQuality.id)

                    sectionLabel(tr("Spotify Connect Devices", "Dispositivos Spotify Connect"))
                        .padding(.top, 8)

                    Text(isFree
                        ? tr("With Spotify Free, music plays in the official Spotify app on this Mac. Switching to phones, speakers, or TVs requires Premium.", "Con Spotify Free, la música suena en la app oficial de Spotify de este Mac. Cambiar a móviles, altavoces o TV requiere Premium.")
                        : tr("Choose where music plays (Spotifast, Spotify on this Mac, phone, speakers, or TV).", "Elige dónde suena la música (Spotifast, Spotify en este Mac, móvil, altavoces o TV)."))
                        .font(.system(size: 13.5, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if !isFree {
                        if devices.isEmpty {
                            Text(tr("No active Spotify Connect devices detected right now.", "No se detectan dispositivos Spotify Connect activos ahora mismo."))
                                .font(.system(size: 13, weight: .medium, design: .default))
                                .foregroundStyle(theme.textMuted)
                                .padding(.vertical, 6)
                        } else {
                            ForEach(devices) { device in
                                let entry = SpotifySettingsEntry.device(device)
                                actionDeviceRow(
                                    title: device.displayName,
                                    subtitle: device.displayDetail,
                                    icon: device.systemImage,
                                    badge: device.isActive ? tr("Active", "Activo") : tr("Transfer", "Transferir"),
                                    isActive: device.isActive,
                                    isDestructive: false,
                                    isFocused: focusedEntry == entry
                                ) {
                                    Task { await service.transferPlayback(to: device, play: true) }
                                }
                                .id(entry.id)
                            }
                        }
                    }

                    sectionLabel(tr("Account", "Cuenta"))
                        .padding(.top, 8)

                    actionDeviceRow(
                        title: tr("Disconnect Spotify Account", "Desconectar cuenta de Spotify"),
                        subtitle: service.userProfile.map { tr("Signed in as \($0.displayName) (\($0.productLabel))", "Conectado como \($0.displayName) (\($0.productLabel))") } ?? tr("Sign out and remove tokens from Keychain", "Cierra sesión y borra los tokens del Llavero"),
                        icon: "rectangle.portrait.and.arrow.right",
                        badge: tr("Sign Out", "Cerrar sesión"),
                        isActive: false,
                        isDestructive: true,
                        isFocused: focusedEntry == .signOut
                    ) {
                        service.signOut()
                    }
                    .id(SpotifySettingsEntry.signOut.id)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .padding(.horizontal, -8)
            .onChange(of: ui.contentIndex) { _, target in
                guard ui.focusZone == .content, ui.selectedTab == .settings,
                      entries.indices.contains(target) else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    proxy.scrollTo(entries[target].id, anchor: .center)
                }
            }
        }
    }

    /// Spotify Console module version (raised by `.githooks/pre-commit` on commits that change Spotify files).
    private var spotifyConsoleVersionBadge: some View {
        HStack(spacing: 7) {
            Image(systemName: "waveform")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(Self.spotifyGreen)
            Text("Spotify Console \(SlumberVersion.spotifyConsoleVersion)")
                .font(.system(size: 12.5, weight: .bold, design: .default))
                .foregroundStyle(theme.textPrimary)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(Self.spotifyGreen.opacity(0.45), lineWidth: 1))
        .fixedSize()
    }

    // MARK: - Full-Screen Now Playing

    private var nowPlayingView: some View {
        let playback = service.playback
        let track = playback?.track
        let hasLyrics = service.currentLyrics?.hasAnyText == true
        let showLyricsColumn = ui.showLyrics && (hasLyrics || service.isLoadingLyrics || ui.userPinnedLyrics)

        return GeometryReader { geo in
            let availW = geo.size.width
            let availH = geo.size.height

            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Button {
                        if service.isLocalOnly {
                            onReturnToHub()
                        } else {
                            ui.focusZone = service.selectedCollection != nil ? .detail : .content
                        }
                    } label: {
                        Label(service.isLocalOnly ? tr("Hub (B)", "Hub (B)") : tr("Library (B)", "Biblioteca (B)"), systemImage: "chevron.left")
                            .font(.system(size: 13.5, weight: .semibold, design: .default))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 8)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    if service.isLocalOnly {
                        Button {
                            leaveLocalModeToLinkAccount()
                        } label: {
                            Label(tr("Link Spotify account", "Vincular cuenta de Spotify"), systemImage: "link")
                                .font(.system(size: 12.5, weight: .semibold, design: .default))
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 13)
                                .padding(.vertical, 8)
                                .background(.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    if let error = service.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12, weight: .semibold, design: .default))
                            .foregroundStyle(Color(hex: 0xFCA5A5))
                            .lineLimit(2)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.45), in: Capsule())
                    } else if let status = service.statusMessage {
                        Label(status, systemImage: "info.circle.fill")
                            .font(.system(size: 12, weight: .semibold, design: .default))
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(2)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.45), in: Capsule())
                    }

                    if service.isAdvertisementPlaying {
                        Text(tr("Ad", "Anuncio"))
                            .font(.system(size: 11.5, weight: .heavy, design: .default))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(hex: 0xFCD34D), in: Capsule())
                    }

                    if let device = playback?.device {
                        Label(device.displayName, systemImage: device.systemImage)
                            .font(.system(size: 12.5, weight: .semibold, design: .default))
                            .foregroundStyle(Self.spotifyGreen)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.black.opacity(0.35), in: Capsule())
                            .overlay(Capsule().strokeBorder(Self.spotifyGreen.opacity(0.4), lineWidth: 1))
                    }
                }
                .padding(.horizontal, 44)
                .padding(.top, max(26, topSafeInset + 8))

                Spacer(minLength: 12)

                if track == nil {
                    nowPlayingEmptyState
                        .transition(.opacity)
                } else if showLyricsColumn {
                    let artSize = min(isTV ? 420 : 350, max(220, availH * 0.44), max(220, availW * 0.34))
                    HStack(alignment: .center, spacing: isTV ? 56 : 38) {
                        VStack(spacing: isTV ? 22 : 16) {
                            artworkImage(track?.artworkURL, size: artSize, cornerRadius: 26)
                                .shadow(color: .black.opacity(0.6), radius: 34, y: 16)
                                .scaleEffect(playback?.isPlaying == true ? 1.0 : 0.94)
                                .animation(.spring(response: 0.4, dampingFraction: 0.78), value: playback?.isPlaying)

                            VStack(spacing: 5) {
                                Text(track?.name ?? tr("Nothing Playing", "Nada reproduciéndose"))
                                    .font(.system(size: isTV ? 30 : 25, weight: .bold, design: .default))
                                    .foregroundStyle(.white)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                Text(track?.artistsText ?? "")
                                    .font(.system(size: isTV ? 18 : 15.5, weight: .semibold, design: .default))
                                    .foregroundStyle(.white.opacity(0.78))
                                    .lineLimit(1)
                                if let album = track?.albumName, !album.isEmpty {
                                    Text(album)
                                        .font(.system(size: 13, weight: .medium, design: .default))
                                        .foregroundStyle(.white.opacity(0.5))
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 12)

                            if let playback, playback.durationMs > 0 {
                                SpotifyProgressBarView(playback: playback, accentColor: Self.spotifyGreen)
                            }

                            nowPlayingTransportRow(playback: playback, compact: true)
                        }
                        .frame(maxWidth: availW * 0.44)

                        SpotifySyncedLyricsView(
                            lyrics: service.currentLyrics,
                            isLoading: service.isLoadingLyrics,
                            playback: playback,
                            isTV: isTV
                        )
                        .frame(maxWidth: availW * 0.48, maxHeight: max(260, availH - 210))
                    }
                    .padding(.horizontal, 44)
                    .transition(.opacity)
                } else {
                    let artSize = min(isTV ? 500 : 410, max(240, availH * 0.50))
                    VStack(spacing: isTV ? 26 : 20) {
                        artworkImage(track?.artworkURL, size: artSize, cornerRadius: 28)
                            .shadow(color: .black.opacity(0.62), radius: 38, y: 18)
                            .scaleEffect(playback?.isPlaying == true ? 1.0 : 0.94)
                            .animation(.spring(response: 0.4, dampingFraction: 0.78), value: playback?.isPlaying)

                        VStack(spacing: 6) {
                            Text(track?.name ?? tr("Nothing Playing", "Nada reproduciéndose"))
                                .font(.system(size: isTV ? 40 : 34, weight: .bold, design: .default))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(track?.artistsText ?? "")
                                .font(.system(size: isTV ? 22 : 19, weight: .semibold, design: .default))
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(1)
                            if let album = track?.albumName, !album.isEmpty {
                                Text(album)
                                    .font(.system(size: 14.5, weight: .medium, design: .default))
                                    .foregroundStyle(.white.opacity(0.5))
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 60)

                        if let playback, playback.durationMs > 0 {
                            SpotifyProgressBarView(playback: playback, accentColor: Self.spotifyGreen)
                                .frame(maxWidth: 700)
                                .padding(.horizontal, 40)
                        }

                        nowPlayingTransportRow(playback: playback, compact: false)
                    }
                    .transition(.opacity)
                }

                Spacer(minLength: 12)

                HStack(spacing: 18) {
                    ConsoleKeycapHint(key: "←→", label: tr("Control", "Control"), theme: theme)
                    ConsoleKeycapHint([.button(.lt), .text("/"), .button(.rt)], label: "±10 s", theme: theme)
                    ConsoleKeycapHint([.button(.lb), .text("/"), .button(.rb)], label: tr("Track", "Pista"), theme: theme)
                    ConsoleKeycapHint([.button(.a), .text("/"), .button(.x)], label: tr("Play / Pause", "Reproducir / Pausa"), theme: theme, emphasized: true)
                    if service.isLocalOnly {
                        ConsoleKeycapHint(button: .y, label: tr("Open Spotify", "Abrir Spotify"), theme: theme)
                        ConsoleKeycapHint(button: .b, label: "Hub", theme: theme)
                    } else {
                        ConsoleKeycapHint(button: .y, label: tr("Like", "Me gusta"), theme: theme)
                        ConsoleKeycapHint(button: .b, label: tr("Back", "Volver"), theme: theme)
                    }
                }
                .padding(.bottom, 24)
            }
            .frame(width: availW, height: availH)
            .overlay {
                if ui.isShowingDevicePicker {
                    nowPlayingDevicePickerOverlay
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .animation(.easeInOut(duration: 0.24), value: ui.isShowingDevicePicker)
            .animation(.easeInOut(duration: 0.28), value: showLyricsColumn)
        }
    }

    /// Shown when nothing is loaded: typical in account-less mode before picking music in the Spotify app.
    private var nowPlayingEmptyState: some View {
        VStack(spacing: 18) {
            Image(systemName: service.usesLocalPlayback ? "macbook" : "music.note")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(Self.spotifyGreen)
            Text(tr("Nothing playing", "No suena nada"))
                .font(.system(size: isTV ? 34 : 28, weight: .bold, design: .default))
                .foregroundStyle(.white)
            Group {
                if !service.usesLocalPlayback {
                    Text(tr("Pick something from your library, or press \(buttonName(.x)) to resume.", "Elige algo de tu biblioteca o pulsa \(buttonName(.x)) para reanudar."))
                } else if !service.isOfficialSpotifyInstalled {
                    Text(SpotifyService.localAppMissingMessage)
                } else if service.isLocalOnly {
                    Text(tr(
                        "Press \(buttonName(.a)) to resume your last song in Spotify, or \(buttonName(.y)) to open Spotify and choose music. Then come back with \(buttonName(.view)) + \(buttonName(.menu)).",
                        "Pulsa \(buttonName(.a)) para reanudar tu última canción en Spotify, o \(buttonName(.y)) para abrir Spotify y elegir música. Después vuelve con \(buttonName(.view)) + \(buttonName(.menu))."
                    ))
                } else {
                    Text(tr(
                        "Pick something from your library, or press \(buttonName(.a)) to resume your last song in Spotify.",
                        "Elige algo de tu biblioteca o pulsa \(buttonName(.a)) para reanudar tu última canción en Spotify."
                    ))
                }
            }
            .font(.system(size: isTV ? 18 : 15.5, weight: .medium, design: .default))
            .foregroundStyle(.white.opacity(0.72))
            .multilineTextAlignment(.center)
            .frame(maxWidth: 620)
            .fixedSize(horizontal: false, vertical: true)

            nowPlayingTransportRow(playback: nil, compact: false)
                .padding(.top, 6)
        }
        .padding(.horizontal, 44)
    }

    private var nowPlayingDevicePickerOverlay: some View {
        let receiverLabel = effectiveReceiverLabel
        let devices = SpotifyConsoleController.visibleDevices(for: service)
        return ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture {
                    ui.isShowingDevicePicker = false
                }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "hifispeaker.2.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Self.spotifyGreen)
                    Text(tr("Change Device", "Cambiar dispositivo"))
                        .font(.system(size: 19, weight: .bold, design: .default))
                        .foregroundStyle(.white)
                    Spacer()
                    if service.isWakingReceiver {
                        ProgressView().controlSize(.small).tint(Self.spotifyGreen)
                    }
                }

                if devices.isEmpty {
                    Text(tr("No active Spotify Connect devices detected.", "No se detectan dispositivos Spotify Connect activos."))
                        .font(.system(size: 13, weight: .medium, design: .default))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.vertical, 6)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 8) {
                            ForEach(Array(devices.enumerated()), id: \.element.id) { idx, device in
                                let isFocused = ui.devicePickerIndex == idx
                                Button {
                                    ui.isShowingDevicePicker = false
                                    Task { await service.transferPlayback(to: device, play: service.playback?.isPlaying ?? true) }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: device.systemImage)
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(isFocused ? .black : (device.isActive ? Self.spotifyGreen : .white))
                                            .frame(width: 24)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(device.displayName)
                                                .font(.system(size: 14, weight: .bold, design: .default))
                                                .foregroundStyle(isFocused ? .black : .white)
                                                .lineLimit(1)
                                            Text(device.displayDetail)
                                                .font(.system(size: 11.5, weight: .medium, design: .default))
                                                .foregroundStyle(isFocused ? .black.opacity(0.7) : .white.opacity(0.6))
                                        }
                                        Spacer()
                                        if device.isActive {
                                            Text(tr("Active", "Activo"))
                                                .font(.system(size: 11, weight: .bold, design: .default))
                                                .foregroundStyle(isFocused ? .black : Self.spotifyGreen)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(isFocused ? .black.opacity(0.12) : Self.spotifyGreen.opacity(0.18), in: Capsule())
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(
                                        isFocused ? Self.spotifyGreen : Color.white.opacity(0.08),
                                        in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    )
                                }
                                .buttonStyle(.plain)
                                .onHover { if $0 { ui.devicePickerIndex = idx } }
                            }
                        }
                    }
                    .frame(maxHeight: 240)
                }

                let wakeIdx = devices.count
                let wakeFocused = ui.devicePickerIndex == wakeIdx
                Button {
                    Task {
                        _ = await service.wakeLocalReceiverAndWaitForDevice()
                        await service.refreshPlaybackState(includeDevices: true)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(wakeFocused ? .black : Self.spotifyGreen)
                        Text(service.isWakingReceiver ? tr("Starting receiver…", "Iniciando receptor…") : tr("Start \(receiverLabel) / Refresh", "Iniciar \(receiverLabel) / Actualizar"))
                            .font(.system(size: 13.5, weight: .bold, design: .default))
                            .foregroundStyle(wakeFocused ? .black : .white)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        wakeFocused ? .white : Color.white.opacity(0.1),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .onHover { if $0 { ui.devicePickerIndex = wakeIdx } }

                if let status = service.statusMessage, !status.isEmpty {
                    Text(status)
                        .font(.system(size: 11.5, weight: .medium, design: .default))
                        .foregroundStyle(.white.opacity(0.75))
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 16) {
                    Spacer()
                    ConsoleKeycapHint(key: "↑↓", label: tr("Choose", "Elegir"), theme: theme)
                    ConsoleKeycapHint(button: .a, label: tr("Activate", "Activar"), theme: theme, emphasized: true)
                    ConsoleKeycapHint(button: .b, label: tr("Close", "Cerrar"), theme: theme)
                    Spacer()
                }
                .padding(.top, 2)
            }
            .padding(22)
            .frame(width: 440)
            .background(Color(hex: 0x11161D).opacity(0.94), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Self.spotifyGreen.opacity(0.45), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.65), radius: 30, y: 12)
        }
    }

    private func nowPlayingTransportRow(playback: SpotifyPlaybackState?, compact: Bool) -> some View {
        let lyricsActive = ui.showLyrics && (service.currentLyrics?.hasAnyText == true || ui.userPinnedLyrics)
        let controls = SpotifyConsoleController.nowPlayingControls(for: service)
        return HStack(spacing: compact ? (isTV ? 14 : 10) : (isTV ? 22 : 16)) {
            ForEach(controls, id: \.self) { control in
                switch control {
                case .shuffle:
                    transportButton(.shuffle, icon: "shuffle", active: playback?.shuffleState == true, compact: compact) {
                        Task { await service.toggleShuffle() }
                    }
                case .previous:
                    transportButton(.previous, icon: "backward.end.fill", active: false, compact: compact) {
                        Task { await service.previousTrack() }
                    }
                case .playPause:
                    transportButton(.playPause, icon: playback?.isPlaying == true ? "pause.fill" : "play.fill", active: true, large: true, compact: compact) {
                        Task { await service.togglePlayPause() }
                    }
                case .next:
                    transportButton(.next, icon: "forward.end.fill", active: false, compact: compact) {
                        Task { await service.nextTrack() }
                    }
                case .repeatMode:
                    transportButton(.repeatMode, icon: (playback?.repeatState ?? .off).symbolName, active: (playback?.repeatState ?? .off) != .off, compact: compact) {
                        Task { await service.cycleRepeat() }
                    }
                case .like:
                    transportButton(.like, icon: service.isCurrentTrackLiked ? "heart.fill" : "heart", active: service.isCurrentTrackLiked, compact: compact) {
                        Task { await service.toggleLikeCurrentTrack() }
                    }
                case .lyrics:
                    transportButton(.lyrics, icon: ui.showLyrics ? "quote.bubble.fill" : "quote.bubble", active: lyricsActive, compact: compact) {
                        ui.toggleLyrics(service: service)
                    }
                case .devices:
                    transportButton(.devices, icon: "hifispeaker.2.fill", active: ui.isShowingDevicePicker, compact: compact) {
                        ui.openDevicePicker(service: service)
                    }
                case .openApp:
                    transportButton(.openApp, icon: "arrow.up.forward.app.fill", active: false, compact: compact) {
                        openOfficialSpotifyApp()
                    }
                }
            }
        }
    }

    private func transportButton(_ control: SpotifyNowPlayingControl, icon: String, active: Bool, large: Bool = false, compact: Bool = false, action: @escaping () -> Void) -> some View {
        let isFocused = ui.nowPlayingControl == control
        let size: CGFloat = large
            ? (isTV ? (compact ? 62 : 74) : (compact ? 54 : 64))
            : (isTV ? (compact ? 42 : 52) : (compact ? 38 : 46))
        let iconSize: CGFloat = large
            ? (compact ? 22 : 27)
            : (compact ? 15.5 : 18.5)
        return Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .bold))
                .foregroundStyle(isFocused || large ? .black : (active ? Self.spotifyGreen : .white))
                .frame(width: size, height: size)
                .background(
                    isFocused ? .white : (large ? Self.spotifyGreen : .white.opacity(0.14)),
                    in: Circle()
                )
                .overlay(Circle().strokeBorder(isFocused ? Self.spotifyGreen : .clear, lineWidth: 3))
                .scaleEffect(isFocused ? 1.12 : 1.0)
                .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isFocused)
        }
        .buttonStyle(.plain)
        .onHover { if $0 { ui.nowPlayingControl = control } }
    }

    // MARK: - Mini-Player & Footer

    private var footerBar: some View {
        HStack(spacing: 14) {
            ConsoleKeycapHint(key: "↑↓←→", label: tr("Move", "Mover"), theme: theme)
            ConsoleKeycapHint(button: .a, label: tr("Open / Play", "Abrir / Reproducir"), theme: theme, emphasized: true)
            ConsoleKeycapHint(button: .b, label: ui.focusZone == .sidebar ? "Hub" : tr("Back", "Atrás"), theme: theme)
            ConsoleKeycapHint(button: .x, label: tr("Play / Pause", "Reproducir / Pausa"), theme: theme)
            ConsoleKeycapHint([.button(.lb), .text("/"), .button(.rb)], label: tr("Track", "Pista"), theme: theme)
            if service.supportsConnectFeatures {
                ConsoleKeycapHint(button: .y, label: tr("Queue", "Cola"), theme: theme)
            }
            Spacer()
            ConsoleKeycapHint(button: .menu, label: tr("Audio / Quit", "Audio / Salir"), theme: theme)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(theme.surfacePanel, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    // MARK: - Reusable Rows & Cards

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12.5, weight: .bold, design: .default))
            .tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(theme.textSecondary)
    }

    /// Home tile: square artwork flush on the left and a bold title. A green badge marks what is playing
    /// (waveform) or, for songs, that A plays it (play icon on focus).
    private func homeTile(
        title: String,
        subtitle: String?,
        artworkURL: URL?,
        fallbackSymbol: String,
        isCurrent: Bool,
        showsPlayOnFocus: Bool,
        isFocused: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let height: CGFloat = isTV ? 76 : 64
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let restFill = theme.isLight ? Color.black.opacity(0.05) : Color.white.opacity(0.07)
        let focusFill = theme.isLight ? Color.black.opacity(0.11) : Color.white.opacity(0.16)
        let showsBadge = isCurrent || (isFocused && showsPlayOnFocus)

        return Button(action: action) {
            HStack(spacing: 0) {
                CachedSpotifyArtwork(
                    url: artworkURL,
                    fallbackSymbol: fallbackSymbol,
                    fallbackBackground: theme.surfacePill,
                    fallbackForeground: theme.textMuted
                )
                .frame(width: height, height: height)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: isTV ? 17 : 15, weight: .bold, design: .default))
                        .foregroundStyle(isCurrent ? Self.spotifyGreen : theme.textPrimary)
                        .lineLimit(subtitle == nil ? 2 : 1)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: isTV ? 13 : 12, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 14)

                Spacer(minLength: 0)

                if showsBadge {
                    Image(systemName: isCurrent ? "waveform" : "play.fill")
                        .font(.system(size: isTV ? 15 : 13, weight: .heavy))
                        .foregroundStyle(.black)
                        .frame(width: isTV ? 38 : 32, height: isTV ? 38 : 32)
                        .background(Self.spotifyGreen, in: Circle())
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                        .padding(.trailing, 12)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
            .background(isFocused ? focusFill : restFill)
            .clipShape(shape)
            .overlay(shape.strokeBorder(isFocused ? Self.spotifyGreen : Color.clear, lineWidth: 2))
            .shadow(
                color: isFocused ? Color.black.opacity(theme.isLight ? 0.12 : 0.32) : .clear,
                radius: isFocused ? 10 : 0,
                y: isFocused ? 4 : 0
            )
            .scaleEffect(isFocused ? 1.02 : 1.0)
            .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        }
        .buttonStyle(.plain)
    }

    /// Green circle badge: waveform on what is playing, play icon on the focused card (A plays it).
    private func homePlayBadge(isCurrent: Bool, size: CGFloat) -> some View {
        Image(systemName: isCurrent ? "waveform" : "play.fill")
            .font(.system(size: size * 0.4, weight: .heavy))
            .foregroundStyle(.black)
            .frame(width: size, height: size)
            .background(Self.spotifyGreen, in: Circle())
            .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    /// Shared focus treatment for shelf cards: lighter rounded background, green outline, and a small lift.
    private func homeShelfCard<Content: View>(isFocused: Bool, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let focusFill = theme.isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.10)
        let card = content()
        return Button(action: action) {
            card
                .padding(10)
                .background(isFocused ? focusFill : Color.clear, in: shape)
                .overlay(shape.strokeBorder(isFocused ? Self.spotifyGreen : Color.clear, lineWidth: 2))
                .scaleEffect(isFocused ? 1.03 : 1.0)
                .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        }
        .buttonStyle(.plain)
    }

    private var homeShelfArtSize: CGFloat { isTV ? 172 : 148 }

    /// "Recently played" song card: square cover, bold title, artist.
    private func homeSongCard(_ track: SpotifyTrack, isCurrent: Bool, isFocused: Bool, action: @escaping () -> Void) -> some View {
        let side = homeShelfArtSize
        return homeShelfCard(isFocused: isFocused, action: action) {
            VStack(alignment: .leading, spacing: 8) {
                CachedSpotifyArtwork(
                    url: track.thumbnailURL ?? track.artworkURL,
                    fallbackSymbol: "music.note",
                    fallbackBackground: theme.surfacePill,
                    fallbackForeground: theme.textMuted
                )
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .shadow(color: isFocused ? .black.opacity(0.4) : .clear, radius: isFocused ? 10 : 0, y: isFocused ? 5 : 0)
                .overlay(alignment: .bottomTrailing) {
                    if isCurrent || isFocused {
                        homePlayBadge(isCurrent: isCurrent, size: isTV ? 42 : 36)
                            .padding(8)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name)
                        .font(.system(size: isTV ? 16 : 14.5, weight: .bold, design: .default))
                        .foregroundStyle(isCurrent ? Self.spotifyGreen : theme.textPrimary)
                        .lineLimit(1)
                    Text(track.artistsText)
                        .font(.system(size: isTV ? 13.5 : 12.5, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: side, alignment: .leading)
            }
            .opacity(track.isPlayable ? 1.0 : 0.45)
        }
    }

    /// "Your top artists" card: round photo, name, and "Artist".
    private func homeArtistCard(_ artist: SpotifyArtist, isFocused: Bool, action: @escaping () -> Void) -> some View {
        let side = homeShelfArtSize
        return homeShelfCard(isFocused: isFocused, action: action) {
            VStack(alignment: .leading, spacing: 8) {
                CachedSpotifyArtwork(
                    url: artist.thumbnailURL ?? artist.imageURL,
                    fallbackSymbol: "person.fill",
                    fallbackBackground: theme.surfacePill,
                    fallbackForeground: theme.textMuted
                )
                .frame(width: side, height: side)
                .clipShape(Circle())
                .shadow(color: isFocused ? .black.opacity(0.4) : .clear, radius: isFocused ? 10 : 0, y: isFocused ? 5 : 0)
                .overlay(alignment: .bottomTrailing) {
                    if isFocused {
                        homePlayBadge(isCurrent: false, size: isTV ? 42 : 36)
                            .padding(4)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(artist.name)
                        .font(.system(size: isTV ? 16 : 14.5, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    Text(tr("Artist", "Artista"))
                        .font(.system(size: isTV ? 13.5 : 12.5, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                }
                .frame(width: side, alignment: .leading)
            }
        }
    }

    /// Shown in "Your top artists" when the account was linked before Slumber asked for `user-top-read`.
    private func homeReconnectCard(isFocused: Bool, action: @escaping () -> Void) -> some View {
        let side = homeShelfArtSize
        return homeShelfCard(isFocused: isFocused, action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    Circle().fill(theme.surfacePill)
                    Image(systemName: "link.circle.fill")
                        .font(.system(size: side * 0.32, weight: .semibold))
                        .foregroundStyle(Self.spotifyGreen)
                }
                .frame(width: side, height: side)
                .overlay(Circle().strokeBorder(Self.spotifyGreen.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))

                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Reconnect Spotify", "Reconecta Spotify"))
                        .font(.system(size: isTV ? 16 : 14.5, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    Text(tr("\(buttonName(.a)) to allow top artists", "\(buttonName(.a)) para ver tus artistas"))
                        .font(.system(size: isTV ? 13.5 : 12.5, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                .frame(width: side, alignment: .leading)
            }
        }
    }

    /// Spotify's Liked Songs cover colors (indigo to mint).
    private static let likedSongsGradient = LinearGradient(
        colors: [Color(hex: 0x450AF5), Color(hex: 0x8E8EE5), Color(hex: 0xC4EFD9)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Maximized Home cover, styled like a Slumber Hub tile (1.62:1, hairline rim, focus lift): the blurred cover
    /// fills the card and the sharp cover sits in the middle (round for artists, the gradient heart for Liked Songs).
    private func homeCoverCard(_ collection: SpotifyCollection, isCurrent: Bool, isFocused: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: isTV ? 22 : 18, style: .continuous)
        let rimTop: Color = isFocused
            ? (theme.isLight ? theme.accentPrimary.opacity(0.75) : Color.white.opacity(0.36))
            : (theme.isLight ? Color.white.opacity(0.86) : Color.white.opacity(0.10))
        let rimBottom: Color = isFocused
            ? (theme.isLight ? theme.borderElevated.opacity(0.65) : Color.white.opacity(0.08))
            : (theme.isLight ? theme.borderSubtle.opacity(0.65) : Color.white.opacity(0.04))
        let artURL = collection.thumbnailURL ?? collection.artworkURL
        let fallbackSymbol = collection.isArtist ? "person.fill" : (collection.isAlbum ? "opticaldisc.fill" : "music.note.list")

        return Button(action: action) {
            VStack(alignment: .leading, spacing: isTV ? 12 : 9) {
                ZStack {
                    if collection.isLikedSongs {
                        Self.likedSongsGradient
                            .overlay(Color.black.opacity(0.30))
                    } else {
                        CachedSpotifyArtwork(url: artURL, fallbackSymbol: "", fallbackBackground: theme.surfacePill)
                            .blur(radius: 26, opaque: true)
                            .overlay(Color.black.opacity(theme.isLight ? 0.10 : 0.28))
                    }
                    GeometryReader { geo in
                        let side = geo.size.height * 0.78
                        homeCoverArt(collection, url: artURL, fallbackSymbol: fallbackSymbol, side: side)
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                }
                .aspectRatio(1.62, contentMode: .fit)
                .clipShape(shape)
                .overlay(alignment: .topTrailing) {
                    if isCurrent {
                        homePlayBadge(isCurrent: true, size: isTV ? 34 : 30)
                            .padding(isTV ? 12 : 10)
                    }
                }
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(colors: [rimTop, rimBottom], startPoint: .top, endPoint: .bottom),
                        lineWidth: isFocused ? 1.25 : 1
                    )
                )
                .shadow(
                    color: isFocused ? Color.black.opacity(theme.isLight ? 0.16 : 0.42) : .clear,
                    radius: isFocused ? 8 : 0,
                    y: isFocused ? 4 : 0
                )
                .scaleEffect(isFocused ? 1.035 : 1.0)

                VStack(alignment: .leading, spacing: 2) {
                    Text(collection.name)
                        .font(.system(size: isTV ? 16 : 14, weight: .bold, design: .default))
                        .foregroundStyle(isCurrent ? Self.spotifyGreen : theme.textPrimary)
                        .lineLimit(1)
                    Text(Self.homeCoverSubtitle(collection))
                        .font(.system(size: isTV ? 13.5 : 12, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 4)
                .opacity(isFocused ? 1.0 : 0.82)
            }
            .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        }
        .buttonStyle(.plain)
    }

    /// The sharp cover in the middle of a Maximized tile.
    @ViewBuilder
    private func homeCoverArt(_ collection: SpotifyCollection, url: URL?, fallbackSymbol: String, side: CGFloat) -> some View {
        let square = RoundedRectangle(cornerRadius: isTV ? 12 : 10, style: .continuous)
        if collection.isLikedSongs {
            ZStack {
                Self.likedSongsGradient
                Image(systemName: "heart.fill")
                    .font(.system(size: side * 0.36, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: side, height: side)
            .clipShape(square)
            .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
        } else if collection.isArtist {
            CachedSpotifyArtwork(url: url, fallbackSymbol: fallbackSymbol, fallbackBackground: theme.surfacePill, fallbackForeground: theme.textMuted)
                .frame(width: side, height: side)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
        } else {
            CachedSpotifyArtwork(url: url, fallbackSymbol: fallbackSymbol, fallbackBackground: theme.surfacePill, fallbackForeground: theme.textMuted)
                .frame(width: side, height: side)
                .clipShape(square)
                .shadow(color: .black.opacity(0.45), radius: 12, y: 6)
        }
    }

    /// "Playlist · owner", "Album · artist", "Artist", or "Your saved songs", like Spotify's recents.
    private static func homeCoverSubtitle(_ collection: SpotifyCollection) -> String {
        if collection.isLikedSongs || collection.isArtist {
            return collection.subtitle
        }
        if collection.isAlbum {
            return collection.detail.isEmpty
                ? tr("Album", "Álbum")
                : tr("Album · \(collection.detail)", "Álbum · \(collection.detail)")
        }
        return collection.detail.isEmpty ? "Playlist" : "Playlist · \(collection.detail)"
    }

    private func collectionCard(_ col: SpotifyCollection, isFocused: Bool, action: @escaping () -> Void) -> some View {
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                CachedSpotifyArtwork(
                    url: col.thumbnailURL ?? col.artworkURL,
                    fallbackSymbol: col.isAlbum ? "opticaldisc.fill" : "music.note",
                    fallbackBackground: theme.surfacePill,
                    fallbackForeground: theme.textMuted
                )
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                Text(col.name)
                    .font(.system(size: 14, weight: .bold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
                Text(col.subtitle)
                    .font(.system(size: 11.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }
            .padding(10)
            .slumberMacOSCardSurface(theme: theme, cornerRadius: 18, isFocused: isFocused, fill: isFocused ? theme.surfaceCardFocusedBottom : theme.surfacePanel)
            .scaleEffect(isFocused ? 1.008 : 1.0)
            .animation(.easeOut(duration: 1.0 / 6.0), value: isFocused)
        }
        .buttonStyle(.plain)
    }

    private func collectionRow(_ col: SpotifyCollection, isFocused: Bool, action: @escaping () -> Void) -> some View {
        return Button(action: action) {
            HStack(spacing: 12) {
                artworkImage(col.thumbnailURL ?? col.artworkURL, size: 42, cornerRadius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text(col.name)
                        .font(.system(size: 14.5, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    Text(col.subtitle)
                        .font(.system(size: 12, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(isFocused ? theme.accentPrimary : theme.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .slumberMacOSCardSurface(theme: theme, cornerRadius: 14, isFocused: isFocused, fill: isFocused ? theme.surfaceCardFocusedBottom : theme.surfacePanel)
        }
        .buttonStyle(.plain)
    }

    private func trackRow(_ track: SpotifyTrack, isPlaying: Bool, isFocused: Bool, action: @escaping () -> Void) -> some View {
        return Button(action: action) {
            HStack(spacing: 12) {
                artworkImage(track.thumbnailURL ?? track.artworkURL, size: 40, cornerRadius: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name)
                        .font(.system(size: 14, weight: .bold, design: .default))
                        .foregroundStyle(isPlaying ? Self.spotifyGreen : theme.textPrimary)
                        .lineLimit(1)
                    Text("\(track.artistsText)\(track.albumName.isEmpty ? "" : " · \(track.albumName)")")
                        .font(.system(size: 12, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                if isPlaying {
                    Image(systemName: "waveform")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Self.spotifyGreen)
                }
                Text(track.durationFormatted)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .slumberMacOSCardSurface(theme: theme, cornerRadius: 13, isFocused: isFocused, fill: isFocused ? theme.surfaceCardFocusedBottom : theme.backgroundBase.opacity(0.35))
            .opacity(track.isPlayable ? 1.0 : 0.45)
        }
        .buttonStyle(.plain)
    }

    private func actionDeviceRow(
        title: String,
        subtitle: String,
        icon: String,
        badge: String,
        isActive: Bool,
        isDestructive: Bool,
        isFocused: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        return Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(isDestructive ? Color(hex: 0xF87171) : (isActive ? Self.spotifyGreen : theme.accentPrimary))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14.5, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                }
                Spacer()
                Text(badge)
                    .font(.system(size: 12, weight: .bold, design: .default))
                    .foregroundStyle(isFocused ? .black : (isActive ? Self.spotifyGreen : theme.textPrimary))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        isFocused ? (isDestructive ? Color(hex: 0xF87171) : Self.spotifyGreen) : theme.surfacePill,
                        in: Capsule()
                    )
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(isFocused ? theme.surfaceCardFocusedBottom : theme.surfacePanel, in: shape)
            .overlay(shape.strokeBorder(isFocused ? theme.accentPrimary : theme.borderSubtle, lineWidth: isFocused ? 2 : 1))
        }
        .buttonStyle(.plain)
    }

    private func artworkImage(_ url: URL?, size: CGFloat, cornerRadius: CGFloat) -> some View {
        CachedSpotifyArtwork(
            url: url,
            fallbackSymbol: "music.note",
            fallbackBackground: theme.surfacePill,
            fallbackForeground: theme.textMuted
        )
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var effectiveReceiverLabel: String {
        if let chosen = settings.spotifyAudioReceiver {
            return chosen.shortLabel
        }
        if launcher.isSpotifastInstalled { return "Auto (Spotifast)" }
        if launcher.isSpotifyOfficialInstalled { return "Auto (Spotify)" }
        return tr("Auto (Connect only)", "Auto (Solo Connect)")
    }

    private var preferredExternalReceiver: SpotifyAudioReceiverPreference? {
        if service.usesLocalPlayback {
            return launcher.isSpotifyOfficialInstalled ? .spotify : nil
        }
        if let chosen = settings.spotifyAudioReceiver {
            switch chosen {
            case .spotifast:
                return launcher.isSpotifastInstalled ? .spotifast : (launcher.isSpotifyOfficialInstalled ? .spotify : nil)
            case .spotify:
                return launcher.isSpotifyOfficialInstalled ? .spotify : (launcher.isSpotifastInstalled ? .spotifast : nil)
            case .connectOnly:
                return nil
            }
        }
        if launcher.isSpotifastInstalled { return .spotifast }
        if launcher.isSpotifyOfficialInstalled { return .spotify }
        return nil
    }

    private func openPreferredReceiverForQuality() {
        if service.usesLocalPlayback {
            openOfficialSpotifyApp()
            return
        }
        guard let target = preferredExternalReceiver else {
            service.statusMessage = tr("Change audio quality in the Spotify Connect app you are using.", "Cambia la calidad de audio directamente desde la app Spotify Connect que estés usando.")
            return
        }
        switch launcher.launchSpotifyExternalApp(preference: target, forceFullScreen: false) {
        case .launched(let message):
            service.statusMessage = message
        case .notInstalled(let message), .failed(let message):
            service.errorMessage = message
        }
    }
}

// MARK: - Isolated Mini-Player

/// Mini-player as its own view: it is the only part of the browsing UI that observes the full playback state,
/// so progress/play-state polls re-render just this bar instead of the sidebar and lists.
struct SpotifyMiniPlayerBar: View {
    let service: SpotifyService
    let theme: SlumberTheme
    let accentColor: Color
    let onExpand: () -> Void

    var body: some View {
        let playback = service.playback
        let track = playback?.track
        Button(action: onExpand) {
            HStack(spacing: 14) {
                CachedSpotifyArtwork(
                    url: track?.thumbnailURL ?? track?.artworkURL,
                    fallbackSymbol: "music.note",
                    fallbackBackground: theme.surfacePill,
                    fallbackForeground: theme.textMuted
                )
                .frame(width: 46, height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(track?.name ?? "")
                        .font(.system(size: 14, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    Text("\(track?.artistsText ?? "")\(playback?.device.map { " · \($0.name)" } ?? "")")
                        .font(.system(size: 12, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                if let playback, playback.durationMs > 0 {
                    TimelineView(.animation(minimumInterval: 1.0, paused: !playback.isPlaying)) { ctx in
                        let ms = playback.interpolatedProgressMs(at: ctx.date)
                        ProgressView(value: Double(ms), total: Double(playback.durationMs))
                            .tint(accentColor)
                            .frame(width: 180)
                    }
                }

                Image(systemName: playback?.isPlaying == true ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(accentColor)

                Text(tr("R3 · Expand", "R3 · Expandir"))
                    .font(.system(size: 11, weight: .bold, design: .default))
                    .foregroundStyle(theme.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.borderElevated, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Artwork Cache & Isolated Now Playing Components

/// Decoded bitmap handed from the background decoder to the main actor.
private nonisolated struct DecodedArtwork: @unchecked Sendable {
    let cgImage: CGImage
}

@MainActor
final class SpotifyImageCache {
    static let shared = SpotifyImageCache()

    /// Spotify artwork is at most 640 px; decoding to that size keeps RAM bounded even for large sources.
    private nonisolated static let maxPixelSize = 640

    private let memoryCache: NSCache<NSURL, NSImage>
    private let session: URLSession
    private var inFlight: [URL: Task<NSImage?, Never>] = [:]

    private init() {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 160
        // Cost = decoded bytes (w × h × 4). ~64 MB keeps a few hundred thumbnails plus large covers.
        cache.totalCostLimit = 64 * 1024 * 1024
        memoryCache = cache

        let config = URLSessionConfiguration.default
        // The decoded bitmaps live in `memoryCache`; the URL cache only needs a small RAM tier plus disk.
        config.urlCache = URLCache(memoryCapacity: 4_000_000, diskCapacity: 200_000_000)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: config)
    }

    func cachedImage(for url: URL) -> NSImage? {
        memoryCache.object(forKey: url as NSURL)
    }

    func image(for url: URL) async -> NSImage? {
        if let cached = memoryCache.object(forKey: url as NSURL) {
            return cached
        }
        if let existing = inFlight[url] {
            return await existing.value
        }

        let session = self.session
        let task = Task<NSImage?, Never> {
            // Download and decode off the main thread, so scrolling never waits on JPEG decoding at draw time.
            let decoded = await Task.detached(priority: .userInitiated) { () -> DecodedArtwork? in
                guard let (data, response) = try? await session.data(from: url) else { return nil }
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    return nil
                }
                return Self.decode(data)
            }.value
            guard let decoded else { return nil }
            let cg = decoded.cgImage
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            memoryCache.setObject(image, forKey: url as NSURL, cost: cg.width * cg.height * 4)
        }
        return image
    }

    private nonisolated static func decode(_ data: Data) -> DecodedArtwork? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return DecodedArtwork(cgImage: image)
    }
}

struct CachedSpotifyArtwork: View {
    let url: URL?
    let fallbackSymbol: String
    var fallbackBackground: Color = Color.white.opacity(0.08)
    var fallbackForeground: Color = Color.white.opacity(0.45)

    @State private var loadedImage: NSImage?
    @State private var loadedURL: URL?

    var body: some View {
        let displayImage: NSImage? = {
            guard let url else { return nil }
            if loadedURL == url, let loadedImage { return loadedImage }
            return SpotifyImageCache.shared.cachedImage(for: url)
        }()

        GeometryReader { geo in
            if let displayImage {
                Image(nsImage: displayImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            } else {
                ZStack {
                    fallbackBackground
                    if !fallbackSymbol.isEmpty {
                        Image(systemName: fallbackSymbol)
                            .font(.system(size: max(14, min(geo.size.width, geo.size.height) * 0.36), weight: .semibold))
                            .foregroundStyle(fallbackForeground)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .task(id: url) {
            guard let url else {
                loadedImage = nil
                loadedURL = nil
                return
            }
            if let cached = SpotifyImageCache.shared.cachedImage(for: url) {
                loadedImage = cached
                loadedURL = url
                return
            }
            loadedImage = nil
            loadedURL = nil
            if let fetched = await SpotifyImageCache.shared.image(for: url), !Task.isCancelled {
                loadedImage = fetched
                loadedURL = url
            }
        }
    }
}

struct SpotifyBlurredBackdrop: View, Equatable {
    let artworkURL: URL?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.artworkURL == rhs.artworkURL
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(hex: 0x0B0F14)
                if let artworkURL {
                    CachedSpotifyArtwork(
                        url: artworkURL,
                        fallbackSymbol: "",
                        fallbackBackground: .clear,
                        fallbackForeground: .clear
                    )
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(1.18)
                    .blur(radius: 46)
                    .opacity(0.48)
                    .clipped()
                }
                LinearGradient(
                    colors: [Color.black.opacity(0.42), Color.black.opacity(0.70), Color.black.opacity(0.88)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .drawingGroup(opaque: true)
        .ignoresSafeArea()
    }
}

struct SpotifyProgressBarView: View {
    let playback: SpotifyPlaybackState
    let accentColor: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !playback.isPlaying)) { ctx in
            let currentMs = playback.interpolatedProgressMs(at: ctx.date)
            let fraction = playback.durationMs > 0 ? Double(currentMs) / Double(playback.durationMs) : 0
            VStack(spacing: 6) {
                ProgressView(value: fraction, total: 1.0)
                    .tint(accentColor)
                HStack {
                    Text(SpotifyTrack.formatMilliseconds(currentMs))
                    Spacer()
                    Text(SpotifyTrack.formatMilliseconds(playback.durationMs))
                }
                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.68))
            }
        }
    }
}

struct SpotifySyncedLyricsView: View {
    let lyrics: SpotifyLyrics?
    let isLoading: Bool
    let playback: SpotifyPlaybackState?
    let isTV: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text(tr("Searching for lyrics…", "Buscando letra…"))
                            .font(.system(size: isTV ? 17 : 15, weight: .semibold, design: .default))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let lyrics {
                    if lyrics.isInstrumental {
                        Text(tr("♪ Instrumental ♪", "♪ Instrumental ♪"))
                            .font(.system(size: isTV ? 28 : 24, weight: .bold, design: .default))
                            .foregroundStyle(.white.opacity(0.72))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if lyrics.hasSynced {
                        TimelineView(.animation(minimumInterval: 0.25, paused: !(playback?.isPlaying ?? false))) { ctx in
                            let currentMs = playback?.interpolatedProgressMs(at: ctx.date) ?? 0
                            let activeIndex = lyrics.activeLineIndex(atMs: currentMs)
                            SpotifySyncedLyricsList(
                                lines: lyrics.syncedLines,
                                activeIndex: activeIndex,
                                isTV: isTV
                            )
                        }
                    } else if !lyrics.plainLines.isEmpty {
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: isTV ? 16 : 13) {
                                ForEach(Array(lyrics.plainLines.enumerated()), id: \.offset) { _, line in
                                    Text(line)
                                        .font(.system(size: isTV ? 22 : 18.5, weight: .semibold, design: .default))
                                        .foregroundStyle(.white.opacity(0.84))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.vertical, 48)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .mask(lyricsVerticalMask)
                    } else {
                        unavailablePlaceholder
                    }
                } else {
                    unavailablePlaceholder
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if lyrics?.hasAnyText == true {
                Text(tr("Lyrics by LRCLIB", "Letra vía LRCLIB"))
                    .font(.system(size: 11, weight: .semibold, design: .default))
                    .foregroundStyle(.white.opacity(0.38))
                    .padding(.leading, 10)
            }
        }
    }

    private var unavailablePlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "quote.bubble")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
            Text(tr("Lyrics are not available on LRCLIB for this song", "Letra no disponible en LRCLIB para esta canción"))
                .font(.system(size: isTV ? 17 : 15, weight: .semibold, design: .default))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var lyricsVerticalMask: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .black, location: 0.12),
                .init(color: .black, location: 0.88),
                .init(color: .clear, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct SpotifySyncedLyricsList: View, Equatable {
    let lines: [SpotifyLyricLine]
    let activeIndex: Int?
    let isTV: Bool

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.activeIndex == rhs.activeIndex && lhs.isTV == rhs.isTV && lhs.lines == rhs.lines
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: isTV ? 22 : 17) {
                    Spacer().frame(height: 110)
                    ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                        let isActive = idx == activeIndex
                        let isPast = activeIndex.map { idx < $0 } ?? false
                        Text(line.text)
                            .font(.system(
                                size: isActive ? (isTV ? 26 : 22) : (isTV ? 20 : 17),
                                weight: isActive ? .bold : .semibold,
                                design: .default
                            ))
                            .foregroundStyle(.white.opacity(isActive ? 0.98 : (isPast ? 0.34 : 0.62)))
                            .scaleEffect(isActive ? 1.0 : 0.98, anchor: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .animation(.easeOut(duration: 0.22), value: isActive)
                            .id(line.id)
                    }
                    Spacer().frame(height: 140)
                }
                .padding(.horizontal, 10)
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.14),
                        .init(color: .black, location: 0.86),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .onAppear {
                if let activeIndex, lines.indices.contains(activeIndex) {
                    proxy.scrollTo(lines[activeIndex].id, anchor: .center)
                }
            }
            .onChange(of: activeIndex) { _, newIndex in
                guard let newIndex, lines.indices.contains(newIndex) else { return }
                withAnimation(.easeInOut(duration: 0.35)) {
                    proxy.scrollTo(lines[newIndex].id, anchor: .center)
                }
            }
        }
    }
}
