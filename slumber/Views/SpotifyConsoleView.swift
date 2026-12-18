import AppKit
import Foundation
import Observation
import SwiftUI

enum SpotifyConsoleTab: Int, CaseIterable, Identifiable, Equatable, Sendable {
    case home = 0
    case playlists = 1
    case liked = 2
    case albums = 3
    case search = 4
    case devices = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: tr("Home", "Inicio")
        case .playlists: "Playlists"
        case .liked: tr("Liked Songs", "Me gusta")
        case .albums: tr("Albums", "Álbumes")
        case .search: tr("Search", "Buscar")
        case .devices: tr("Devices", "Dispositivos")
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house.fill"
        case .playlists: "music.note.list"
        case .liked: "heart.fill"
        case .albums: "square.stack.fill"
        case .search: "magnifyingglass"
        case .devices: "hifispeaker.2.fill"
        }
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

    var selectedTab: SpotifyConsoleTab = .home
    var focusZone: SpotifyFocusZone = .sidebar
    var contentIndex: Int = 0
    var detailIndex: Int = 0 // 0 = Reproducir, 1 = Aleatorio, 2+ = pistas
    var keyRow: Int = 0
    var keyCol: Int = 0
    var nowPlayingControl: SpotifyNowPlayingControl = .playPause
    var isShowingDevicePicker: Bool = false
    var devicePickerIndex: Int = 0
    var showLyrics: Bool = true
    var userPinnedLyrics: Bool = false
    var isEditingTextField: Bool = false
    @ObservationIgnored var onOpenAudioQualitySettings: (() -> Void)?

    func resetToHubEntry() {
        focusZone = .sidebar
        contentIndex = 0
        detailIndex = 0
        isShowingDevicePicker = false
        devicePickerIndex = 0
        isEditingTextField = false
    }

    func handleAction(
        _ action: GamepadAction,
        service: SpotifyService,
        gridColumns: Int,
        onReturnToHub: () -> Void
    ) {
        guard service.isAuthenticated else {
            if action == .back {
                service.cancelSignIn()
                onReturnToHub()
            }
            return
        }

        // Controles globales de reproducción mientras navegas por la consola de Spotify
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
            handleNowPlayingAction(action, service: service)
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
                if selectedTab == .devices {
                    Task { await service.refreshPlaybackState() }
                }
            }
        case .down:
            if selectedTab.rawValue + 1 < tabs.count {
                selectedTab = tabs[selectedTab.rawValue + 1]
                contentIndex = 0
                service.errorMessage = nil
                if selectedTab == .devices {
                    Task { await service.refreshPlaybackState() }
                }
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
        case .tertiary: // Y -> añadir pista a la cola
            if let track = trackAtContentIndex(contentIndex, service: service) {
                Task { _ = await service.addToQueue(track) }
            }
        default:
            break
        }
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
        case .tertiary: // Y -> añadir a la cola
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

    private func handleNowPlayingAction(_ action: GamepadAction, service: SpotifyService) {
        if isShowingDevicePicker {
            let totalRows = service.devices.count + 1 // última fila = iniciar/actualizar receptor local
            switch action {
            case .up:
                if devicePickerIndex > 0 { devicePickerIndex -= 1 }
            case .down:
                if devicePickerIndex + 1 < totalRows { devicePickerIndex += 1 }
            case .confirm:
                if service.devices.indices.contains(devicePickerIndex) {
                    let chosen = service.devices[devicePickerIndex]
                    let shouldPlay = service.playback?.isPlaying ?? true
                    isShowingDevicePicker = false
                    Task { await service.transferPlayback(to: chosen, play: shouldPlay) }
                } else {
                    Task {
                        _ = await service.wakeLocalReceiverAndWaitForDevice()
                        await service.refreshPlaybackState()
                    }
                }
            case .back:
                isShowingDevicePicker = false
            default:
                break
            }
            return
        }

        let controls = SpotifyNowPlayingControl.allCases
        switch action {
        case .back:
            focusZone = service.selectedCollection != nil ? .detail : .content
        case .left:
            if nowPlayingControl.rawValue > 0 {
                nowPlayingControl = controls[nowPlayingControl.rawValue - 1]
            }
        case .right:
            if nowPlayingControl.rawValue + 1 < controls.count {
                nowPlayingControl = controls[nowPlayingControl.rawValue + 1]
            }
        case .up:
            Task { await service.seekRelative(deltaMs: 10_000) }
        case .down:
            Task { await service.seekRelative(deltaMs: -10_000) }
        case .tertiary:
            Task { await service.toggleLikeCurrentTrack() }
        case .confirm:
            switch nowPlayingControl {
            case .shuffle: Task { await service.toggleShuffle() }
            case .previous: Task { await service.previousTrack() }
            case .playPause: Task { await service.togglePlayPause() }
            case .next: Task { await service.nextTrack() }
            case .repeatMode: Task { await service.cycleRepeat() }
            case .like: Task { await service.toggleLikeCurrentTrack() }
            case .lyrics:
                showLyrics.toggle()
                userPinnedLyrics = showLyrics
                if showLyrics {
                    service.loadLyricsIfNeeded(for: service.playback?.track)
                }
            case .devices:
                devicePickerIndex = service.devices.firstIndex(where: \.isActive) ?? 0
                isShowingDevicePicker = true
                Task { await service.refreshPlaybackState() }
            }
        default:
            break
        }
    }

    func contentItemCount(for service: SpotifyService) -> Int {
        switch selectedTab {
        case .home:
            let featuredPlaylists = min(service.playlists.count, 6)
            return featuredPlaylists + min(service.recentTracks.count, 16)
        case .playlists:
            return service.playlists.count
        case .liked:
            return service.likedTracks.count
        case .albums:
            return service.albums.count
        case .search:
            return service.searchTracks.count + service.searchCollections.count
        case .devices:
            // 0 = Iniciar/actualizar receptor local, 1 = Calidad de audio, 2...N+1 = dispositivos, N+2 = Desconectar
            return 3 + service.devices.count
        }
    }

    private func trackAtContentIndex(_ index: Int, service: SpotifyService) -> SpotifyTrack? {
        switch selectedTab {
        case .home:
            let featuredPlaylists = min(service.playlists.count, 6)
            let trackIdx = index - featuredPlaylists
            return service.recentTracks.indices.contains(trackIdx) ? service.recentTracks[trackIdx] : nil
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
            let featuredPlaylists = min(service.playlists.count, 6)
            if index < featuredPlaylists {
                openDetail(service.playlists[index], service: service)
            } else {
                let trackIdx = index - featuredPlaylists
                if service.recentTracks.indices.contains(trackIdx) {
                    Task { await service.playTracks(service.recentTracks, startingAt: trackIdx) }
                }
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
        case .devices:
            if index == 0 {
                Task {
                    _ = await service.wakeLocalReceiverAndWaitForDevice()
                    await service.refreshPlaybackState()
                }
            } else if index == 1 {
                onOpenAudioQualitySettings?()
            } else if index - 2 < service.devices.count {
                let device = service.devices[index - 2]
                Task { await service.transferPlayback(to: device, play: true) }
            } else {
                service.signOut()
            }
        }
    }

    func openDetail(_ collection: SpotifyCollection, service: SpotifyService) {
        detailIndex = 0
        focusZone = .detail
        Task { await service.openCollection(collection) }
    }
}

/// Interfaz nativa 10-foot de Spotify dentro de Slumber (estilo consola / Apple TV).
/// 100 % navegable con mando, teclado y ratón. Usa la paleta activa con acento verde Spotify `#1DB954`.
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

    var body: some View {
        Group {
            if !service.isAuthenticated {
                setupView
            } else if ui.focusZone == .nowPlaying {
                nowPlayingView
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        sidebar
                        Divider().opacity(0.12)
                        mainContentArea
                    }

                    if let playback = service.playback, playback.track != nil {
                        miniPlayerBar(playback)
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
            if ui.focusZone == .nowPlaying, let track = service.playback?.track {
                SpotifyBlurredBackdrop(artworkURL: track.thumbnailURL ?? track.artworkURL)
                    .equatable()
            } else {
                SlumberBackdrop(theme: theme, focusedAccentGlow: Self.spotifyGreen.opacity(0.20))
            }
        }
        .onAppear {
            service.setClientID(settings.spotifyClientID)
            service.setConsoleVisible(true)
            ui.onOpenAudioQualitySettings = { openPreferredReceiverForQuality() }
            ui.resetToHubEntry()
        }
        .onDisappear {
            service.setConsoleVisible(false)
            ui.isEditingTextField = false
        }
        .onChange(of: searchFieldFocused) { _, focused in
            ui.isEditingTextField = focused
        }
        .onChange(of: ui.focusZone) { _, zone in
            if zone == .nowPlaying && ui.showLyrics {
                service.loadLyricsIfNeeded(for: service.playback?.track)
            }
        }
        .onChange(of: service.playback?.track?.id) { _, _ in
            if ui.focusZone == .nowPlaying && ui.showLyrics {
                service.loadLyricsIfNeeded(for: service.playback?.track)
            }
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
                        Text(tr("Requires Spotify Premium · Local OAuth PKCE · Does not modify Spotify or Spotifast", "Requiere Spotify Premium · OAuth PKCE local · No modifica tu app de Spotify ni Spotifast"))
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
            }
            .padding(28)
            .frame(maxWidth: 680)
            .background(theme.surfacePanel, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(theme.borderElevated, lineWidth: 1.2)
            )

            Spacer()
        }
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
                    if tab == .devices {
                        Task { await service.refreshPlaybackState() }
                    }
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
                case .devices: devicesTabView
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

    private var homeTabView: some View {
        let featured = Array(service.playlists.prefix(6))
        let recents = Array(service.recentTracks.prefix(16))

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    HStack {
                        Text(tr("Home", "Inicio"))
                            .font(.system(size: 28, weight: .bold, design: .default))
                            .foregroundStyle(theme.textPrimary)
                        Spacer()
                        if service.isLoadingLibrary {
                            ProgressView().controlSize(.small).tint(Self.spotifyGreen)
                        }
                    }

                    if !featured.isEmpty {
                        sectionLabel(tr("Your Playlists", "Tus playlists"))
                        LazyVStack(spacing: 8) {
                            ForEach(Array(featured.enumerated()), id: \.element.id) { idx, col in
                                collectionRow(col, isFocused: ui.focusZone == .content && ui.contentIndex == idx) {
                                    ui.contentIndex = idx
                                    ui.openDetail(col, service: service)
                                }
                                .id(idx)
                            }
                        }
                    }

                    if !recents.isEmpty {
                        sectionLabel(tr("Recently Played", "Escuchado recientemente"))
                        LazyVStack(spacing: 8) {
                            ForEach(Array(recents.enumerated()), id: \.element.id) { offset, track in
                                let idx = featured.count + offset
                                trackRow(
                                    track,
                                    isPlaying: service.playback?.track?.id == track.id,
                                    isFocused: ui.focusZone == .content && ui.contentIndex == idx
                                ) {
                                    ui.contentIndex = idx
                                    ui.focusZone = .content
                                    Task { await service.playTracks(service.recentTracks, startingAt: offset) }
                                }
                                .id(idx)
                            }
                        }
                    }

                    if featured.isEmpty && recents.isEmpty && !service.isLoadingLibrary {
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
                if ui.focusZone == .content && ui.selectedTab == .home {
                    withAnimation(.easeOut(duration: 0.16)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
            }
        }
    }

    private func collectionsGridView(title: String, items: [SpotifyCollection], emptyText: String) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    Text(title)
                        .font(.system(size: 28, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)

                    if items.isEmpty {
                        Text(service.isLoadingLibrary ? "Cargando…" : emptyText)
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
                        Text(service.isLoadingLibrary ? "Cargando…" : emptyText)
                            .font(.system(size: 14, weight: .medium, design: .default))
                            .foregroundStyle(theme.textSecondary)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                                trackRow(
                                    track,
                                    isPlaying: service.playback?.track?.id == track.id,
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
                                isPlaying: service.playback?.track?.id == track.id,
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
                                    isPlaying: service.playback?.track?.id == track.id,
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

    private var devicesTabView: some View {
        let receiverLabel = effectiveReceiverLabel
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Text(tr("Spotify Connect Devices", "Dispositivos Spotify Connect"))
                    .font(.system(size: 28, weight: .bold, design: .default))
                    .foregroundStyle(theme.textPrimary)

                Text(tr("Choose where music plays (Spotifast, Spotify on this Mac, phone, speakers, or TV).", "Elige dónde suena la música (Spotifast, Spotify en este Mac, móvil, altavoces o TV)."))
                    .font(.system(size: 13.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textSecondary)

                actionDeviceRow(
                    title: service.isWakingReceiver ? tr("Starting receiver…", "Iniciando receptor…") : tr("Start \(receiverLabel) in Background / Refresh", "Iniciar \(receiverLabel) en segundo plano / Actualizar"),
                    subtitle: tr("Wake the hidden audio engine on this Mac without leaving Slumber (change it with View (-) in the Hub)", "Despierta el motor de audio oculto en este Mac sin salir de Slumber (cámbialo con View (-) en el Hub)"),
                    icon: "bolt.horizontal.circle.fill",
                    badge: service.isWakingReceiver ? "…" : tr("Start", "Iniciar"),
                    isActive: false,
                    isDestructive: false,
                    isFocused: ui.focusZone == .content && ui.contentIndex == 0
                ) {
                    Task {
                        _ = await service.wakeLocalReceiverAndWaitForDevice()
                        await service.refreshPlaybackState()
                    }
                }

                actionDeviceRow(
                    title: tr("Audio Quality (managed by receiver)", "Calidad de audio (gestionada por el receptor)"),
                    subtitle: tr("Spotify Web API does not expose bitrate. Set it in Spotifast (up to 320 kbps) or the official Spotify app (Very High / Lossless).", "Spotify Web API no expone el bitrate. Ajústalo en Spotifast (hasta 320 kbps) o en Spotify oficial (Muy alta / Lossless)."),
                    icon: "slider.horizontal.3",
                    badge: preferredExternalReceiver != nil ? tr("Open App", "Abrir app") : tr("Connect Only", "Solo Connect"),
                    isActive: false,
                    isDestructive: false,
                    isFocused: ui.focusZone == .content && ui.contentIndex == 1
                ) {
                    openPreferredReceiverForQuality()
                }

                if service.devices.isEmpty {
                    Text(tr("No active Spotify Connect devices detected right now.", "No se detectan dispositivos Spotify Connect activos ahora mismo."))
                        .font(.system(size: 13, weight: .medium, design: .default))
                        .foregroundStyle(theme.textMuted)
                        .padding(.vertical, 6)
                } else {
                    ForEach(Array(service.devices.enumerated()), id: \.element.id) { offset, device in
                        let idx = offset + 2
                        actionDeviceRow(
                            title: device.name,
                            subtitle: device.type,
                            icon: device.systemImage,
                            badge: device.isActive ? tr("Active", "Activo") : tr("Transfer", "Transferir"),
                            isActive: device.isActive,
                            isDestructive: false,
                            isFocused: ui.focusZone == .content && ui.contentIndex == idx
                        ) {
                            Task { await service.transferPlayback(to: device, play: true) }
                        }
                    }
                }

                let signOutIdx = 2 + service.devices.count
                actionDeviceRow(
                    title: tr("Disconnect Spotify Account", "Desconectar cuenta de Spotify"),
                    subtitle: service.userProfile.map { tr("Signed in as \($0.displayName) (\($0.product))", "Conectado como \($0.displayName) (\($0.product))") } ?? tr("Sign out and remove tokens from Keychain", "Cierra sesión y borra los tokens del Llavero"),
                    icon: "rectangle.portrait.and.arrow.right",
                    badge: tr("Sign Out", "Cerrar sesión"),
                    isActive: false,
                    isDestructive: true,
                    isFocused: ui.focusZone == .content && ui.contentIndex == signOutIdx
                ) {
                    service.signOut()
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .padding(.horizontal, -8)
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
                        ui.focusZone = service.selectedCollection != nil ? .detail : .content
                    } label: {
                        Label(tr("Library (B)", "Biblioteca (B)"), systemImage: "chevron.left")
                            .font(.system(size: 13.5, weight: .semibold, design: .default))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 8)
                            .background(.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    if let error = service.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 12, weight: .semibold, design: .default))
                            .foregroundStyle(Color(hex: 0xFCA5A5))
                            .lineLimit(1)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(.black.opacity(0.45), in: Capsule())
                    }

                    if let device = playback?.device {
                        Label(device.name, systemImage: device.systemImage)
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

                if showLyricsColumn {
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
                    ConsoleKeycapHint(key: "L2/R2", label: "±10 s", theme: theme)
                    ConsoleKeycapHint(key: "A / X", label: tr("Play / Pause", "Pulsar / Pausa"), theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "Y", label: tr("Like", "Me gusta"), theme: theme)
                    ConsoleKeycapHint(key: "B", label: tr("Back", "Volver"), theme: theme)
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

    private var nowPlayingDevicePickerOverlay: some View {
        let receiverLabel = effectiveReceiverLabel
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

                if service.devices.isEmpty {
                    Text(tr("No active Spotify Connect devices detected.", "No se detectan dispositivos Spotify Connect activos."))
                        .font(.system(size: 13, weight: .medium, design: .default))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.vertical, 6)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 8) {
                            ForEach(Array(service.devices.enumerated()), id: \.element.id) { idx, device in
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
                                            Text(device.name)
                                                .font(.system(size: 14, weight: .bold, design: .default))
                                                .foregroundStyle(isFocused ? .black : .white)
                                                .lineLimit(1)
                                            Text(device.type)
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

                let wakeIdx = service.devices.count
                let wakeFocused = ui.devicePickerIndex == wakeIdx
                Button {
                    Task {
                        _ = await service.wakeLocalReceiverAndWaitForDevice()
                        await service.refreshPlaybackState()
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
                    ConsoleKeycapHint(key: "A", label: tr("Activate", "Activar"), theme: theme, emphasized: true)
                    ConsoleKeycapHint(key: "B", label: tr("Close", "Cerrar"), theme: theme)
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
        return HStack(spacing: compact ? (isTV ? 14 : 10) : (isTV ? 22 : 16)) {
            transportButton(.shuffle, icon: "shuffle", active: playback?.shuffleState == true, compact: compact) {
                Task { await service.toggleShuffle() }
            }
            transportButton(.previous, icon: "backward.end.fill", active: false, compact: compact) {
                Task { await service.previousTrack() }
            }
            transportButton(.playPause, icon: playback?.isPlaying == true ? "pause.fill" : "play.fill", active: true, large: true, compact: compact) {
                Task { await service.togglePlayPause() }
            }
            transportButton(.next, icon: "forward.end.fill", active: false, compact: compact) {
                Task { await service.nextTrack() }
            }
            transportButton(.repeatMode, icon: (playback?.repeatState ?? .off).symbolName, active: (playback?.repeatState ?? .off) != .off, compact: compact) {
                Task { await service.cycleRepeat() }
            }
            transportButton(.like, icon: service.isCurrentTrackLiked ? "heart.fill" : "heart", active: service.isCurrentTrackLiked, compact: compact) {
                Task { await service.toggleLikeCurrentTrack() }
            }
            transportButton(.lyrics, icon: ui.showLyrics ? "quote.bubble.fill" : "quote.bubble", active: lyricsActive, compact: compact) {
                ui.showLyrics.toggle()
                ui.userPinnedLyrics = ui.showLyrics
                if ui.showLyrics {
                    service.loadLyricsIfNeeded(for: service.playback?.track)
                }
            }
            transportButton(.devices, icon: "hifispeaker.2.fill", active: ui.isShowingDevicePicker, compact: compact) {
                ui.devicePickerIndex = service.devices.firstIndex(where: \.isActive) ?? 0
                ui.isShowingDevicePicker = true
                Task { await service.refreshPlaybackState() }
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

    private func miniPlayerBar(_ playback: SpotifyPlaybackState) -> some View {
        let track = playback.track
        return Button {
            ui.nowPlayingControl = .playPause
            ui.focusZone = .nowPlaying
        } label: {
            HStack(spacing: 14) {
                artworkImage(track?.thumbnailURL ?? track?.artworkURL, size: 46, cornerRadius: 9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track?.name ?? "")
                        .font(.system(size: 14, weight: .bold, design: .default))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(1)
                    Text("\(track?.artistsText ?? "")\(playback.device.map { " · \($0.name)" } ?? "")")
                        .font(.system(size: 12, weight: .medium, design: .default))
                        .foregroundStyle(theme.textSecondary)
                        .lineLimit(1)
                }

                Spacer()

                if playback.durationMs > 0 {
                    TimelineView(.animation(minimumInterval: 1.0, paused: !playback.isPlaying)) { ctx in
                        let ms = playback.interpolatedProgressMs(at: ctx.date)
                        ProgressView(value: Double(ms), total: Double(playback.durationMs))
                            .tint(Self.spotifyGreen)
                            .frame(width: 180)
                    }
                }

                Image(systemName: playback.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Self.spotifyGreen)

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

    private var footerBar: some View {
        HStack(spacing: 14) {
            ConsoleKeycapHint(key: "↑↓←→", label: tr("Move", "Mover"), theme: theme)
            ConsoleKeycapHint(key: "A", label: tr("Open / Play", "Abrir / Play"), theme: theme, emphasized: true)
            ConsoleKeycapHint(key: "B", label: ui.focusZone == .sidebar ? "Hub" : tr("Back", "Atrás"), theme: theme)
            ConsoleKeycapHint(key: "X", label: tr("Play / Pause", "Play/Pausa"), theme: theme)
            ConsoleKeycapHint(key: "LB/RB", label: tr("Track", "Pista"), theme: theme)
            ConsoleKeycapHint(key: "Y", label: tr("Queue", "Cola"), theme: theme)
            Spacer()
            ConsoleKeycapHint(key: tr("Menu (+)", "Menú (+)"), label: tr("Audio / Quit", "Audio / Salir"), theme: theme)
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
        return "Auto (Solo Connect)"
    }

    private var preferredExternalReceiver: SpotifyAudioReceiverPreference? {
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

// MARK: - Artwork Cache & Isolated Now Playing Components

@MainActor
final class SpotifyImageCache {
    static let shared = SpotifyImageCache()

    private let memoryCache: NSCache<NSURL, NSImage>
    private let session: URLSession
    private var inFlight: [URL: Task<NSImage?, Never>] = [:]

    private init() {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 140
        memoryCache = cache

        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 50_000_000, diskCapacity: 200_000_000)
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
            guard let (data, response) = try? await session.data(from: url) else {
                return nil
            }
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return nil
            }
            return NSImage(data: data)
        }
        inFlight[url] = task
        let decoded = await task.value
        inFlight[url] = nil
        if let decoded {
            memoryCache.setObject(decoded, forKey: url as NSURL)
        }
        return decoded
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
