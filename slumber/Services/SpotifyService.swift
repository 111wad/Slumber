import AppKit
import CryptoKit
import Foundation
import Network
import Observation
import Security

nonisolated struct SpotifyTrack: Identifiable, Equatable, Hashable, Sendable, Codable {
    let id: String
    let uri: String
    let name: String
    let artistsText: String
    let albumName: String
    let albumURI: String?
    let artworkURL: URL?
    let thumbnailURL: URL?
    let durationMs: Int
    var isPlayable: Bool = true
    var collectionOffsetURI: String? = nil
    /// Playlist/album the track was played from (recently played only); builds the Home shortcuts.
    var playContextURI: String? = nil

    var durationFormatted: String {
        Self.formatMilliseconds(durationMs)
    }

    static func formatMilliseconds(_ ms: Int) -> String {
        let totalSeconds = max(0, ms / 1000)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

nonisolated struct SpotifyCollection: Identifiable, Equatable, Hashable, Sendable, Codable {
    let id: String
    let uri: String
    let name: String
    /// Playlist owner or album artists. The visible subtitle is built at display time so it follows the app language.
    let detail: String
    let trackCount: Int?
    let artworkURL: URL?
    let thumbnailURL: URL?
    let isAlbum: Bool

    /// Liked Songs as a play context (`spotify:user:{id}:collection`), as recently played reports it.
    var isLikedSongs: Bool { Self.isLikedSongsURI(uri) }
    /// An artist shown as a Home tile (Maximized recently played).
    var isArtist: Bool { uri.hasPrefix("spotify:artist:") }

    static func isLikedSongsURI(_ uri: String) -> Bool {
        uri.hasSuffix(":collection") || uri.hasPrefix("spotify:collection")
    }

    var subtitle: String {
        if isLikedSongs {
            return tr("Your saved songs", "Tus canciones guardadas")
        }
        if isArtist {
            return tr("Artist", "Artista")
        }
        if isAlbum {
            return detail.isEmpty ? tr("Album", "Álbum") : detail
        }
        guard let trackCount else { return detail }
        return tr("\(detail) · \(trackCount) songs", "\(detail) · \(trackCount) canciones")
    }
}

/// Artist from "Your top artists" (`/me/top/artists`). Popularity/followers are no longer returned on the Personal tier.
nonisolated struct SpotifyArtist: Identifiable, Equatable, Hashable, Sendable, Codable {
    let id: String
    let uri: String
    let name: String
    let imageURL: URL?
    let thumbnailURL: URL?
}

nonisolated struct SpotifyDevice: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let type: String
    let isActive: Bool
    let isRestricted: Bool
    let volumePercent: Int?

    /// Spotifast's Soloist player, the receiver Slumber starts on this Mac. Its Spotify Connect name is fixed inside
    /// Spotifast ("Spotifast Soloist (1a2b3c4d)", no setting or flag changes it), so Slumber shows it as "Slumber".
    /// Other Spotify apps (phone, desktop) still see the original name.
    var isSlumberReceiver: Bool {
        name.hasPrefix("Spotifast Soloist")
    }

    /// Name shown in Slumber.
    var displayName: String {
        isSlumberReceiver ? "Slumber" : name
    }

    /// Second line in device lists: the type, or where Slumber's receiver really comes from.
    var displayDetail: String {
        isSlumberReceiver ? tr("This Mac · Spotifast \(localizedType)", "Este Mac · \(localizedType) de Spotifast") : localizedType
    }

    var systemImage: String {
        switch type.lowercased() {
        case "computer": "laptopcomputer"
        case "smartphone": "iphone"
        case "tablet": "ipad"
        case "speaker": "hifispeaker.fill"
        case "tv": "tv"
        case "avr", "stb": "tv.and.mediabox"
        case "castaudio", "castvideo": "airplayaudio"
        case "automobile": "car.fill"
        case "gameconsole": "gamecontroller.fill"
        default: "speaker.wave.2.fill"
        }
    }

    /// Spotify reports device types in English (`Computer`, `Smartphone`…); show them in the app language.
    var localizedType: String {
        switch type.lowercased() {
        case "computer": tr("Computer", "Ordenador")
        case "smartphone": tr("Phone", "Móvil")
        case "tablet": "Tablet"
        case "speaker": tr("Speaker", "Altavoz")
        case "tv": tr("TV", "Televisor")
        case "avr": tr("AV receiver", "Receptor AV")
        case "stb": tr("Set-top box", "Decodificador")
        case "castaudio", "castvideo": "Google Cast"
        case "automobile": tr("Car", "Coche")
        case "gameconsole": tr("Game console", "Consola")
        default: type
        }
    }
}

nonisolated enum SpotifyRepeatMode: String, Equatable, Sendable {
    case off
    case context
    case track

    var next: SpotifyRepeatMode {
        switch self {
        case .off: .context
        case .context: .track
        case .track: .off
        }
    }

    var symbolName: String {
        switch self {
        case .off, .context: "repeat"
        case .track: "repeat.1"
        }
    }

    var label: String {
        switch self {
        case .off: tr("Repeat: off", "Repetir: no")
        case .context: tr("Repeat: context", "Repetir: lista")
        case .track: tr("Repeat: track", "Repetir: canción")
        }
    }
}

nonisolated struct SpotifyPlaybackState: Equatable, Sendable {
    var isPlaying: Bool
    var track: SpotifyTrack?
    var progressMs: Int
    var durationMs: Int
    var shuffleState: Bool
    var repeatState: SpotifyRepeatMode
    var device: SpotifyDevice?
    var fetchedAt: Date

    func interpolatedProgressMs(at date: Date) -> Int {
        guard durationMs > 0 else { return 0 }
        guard isPlaying else { return min(durationMs, max(0, progressMs)) }
        let elapsed = Int(date.timeIntervalSince(fetchedAt) * 1000)
        return min(durationMs, max(0, progressMs + elapsed))
    }

    /// `true` when `other` describes the same track/state and this state's interpolated position still matches it.
    /// Polls that only confirm what the UI already shows are then dropped instead of re-rendering the console.
    func isEquivalent(to other: SpotifyPlaybackState) -> Bool {
        guard isPlaying == other.isPlaying,
              track == other.track,
              durationMs == other.durationMs,
              shuffleState == other.shuffleState,
              repeatState == other.repeatState,
              device == other.device else {
            return false
        }
        return abs(interpolatedProgressMs(at: other.fetchedAt) - other.progressMs) < 1_200
    }
}

nonisolated struct SpotifyLyricLine: Identifiable, Equatable, Sendable {
    let id: Int
    let timeMs: Int
    let text: String
}

nonisolated struct SpotifyLyrics: Equatable, Sendable {
    let syncedLines: [SpotifyLyricLine]
    let plainLines: [String]
    let isInstrumental: Bool

    var hasSynced: Bool { !syncedLines.isEmpty }
    var hasAnyText: Bool { !syncedLines.isEmpty || !plainLines.isEmpty || isInstrumental }

    func activeLineIndex(atMs timeMs: Int) -> Int? {
        guard !syncedLines.isEmpty else { return nil }
        var low = 0
        var high = syncedLines.count - 1
        var answer: Int?
        while low <= high {
            let mid = (low + high) / 2
            if syncedLines[mid].timeMs <= timeMs + 180 {
                answer = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return answer
    }
}

nonisolated struct SpotifyUserProfile: Equatable, Sendable, Codable {
    let id: String
    let displayName: String
    let product: String
    let avatarURL: URL?

    var isPremium: Bool {
        product.lowercased() == "premium"
    }

    /// `free` / `open` (legacy) accounts. Unknown values are treated as Premium until the API says otherwise.
    var isFree: Bool {
        ["free", "open"].contains(product.lowercased())
    }

    var productLabel: String {
        isFree ? "Spotify Free" : (isPremium ? "Spotify Premium" : product.capitalized)
    }
}

/// Library snapshot cached on disk so the console shows the user's music instantly and refreshes it in the background.
/// It never contains tokens (those stay in the Keychain).
private nonisolated struct SpotifyLibraryCache: Codable, Sendable {
    var version: Int = 1
    var savedAt: Date
    var profile: SpotifyUserProfile?
    var recentTracks: [SpotifyTrack]
    var playlists: [SpotifyCollection]
    var likedTracks: [SpotifyTrack]
    var albums: [SpotifyCollection]
    /// Optional so caches written before top artists existed still load.
    var topArtists: [SpotifyArtist]? = nil
    /// Names and covers of recently played playlists/artists that are not in the library lists.
    var contextInfo: [SpotifyCollection]? = nil

    static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Slumber/SpotifyLibraryCache.json", isDirectory: false)
    }

    static func load() -> SpotifyLibraryCache? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SpotifyLibraryCache.self, from: data)
    }

    func save() {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func clear() {
        guard let url = fileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

private nonisolated struct StoredSpotifyTokens: Codable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
}

private nonisolated enum SpotifyKeychainStore {
    private static let service = "com.alvarowadpersonalteam.slumber.spotify"
    private static let account = "oauth-tokens-v1"

    static func load() -> StoredSpotifyTokens? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(StoredSpotifyTokens.self, from: data)
    }

    static func save(_ tokens: StoredSpotifyTokens) {
        guard let data = try? JSONEncoder().encode(tokens) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// Minimal HTTP loopback server at `127.0.0.1:43821` (complies with Spotify's 2025/2026 OAuth policy,
/// which prohibits `localhost` and requires a loopback IP + PKCE). It runs only during sign-in.
private nonisolated final class LoopbackOAuthServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.alvarowadpersonalteam.slumber.spotify.oauth")
    private let lock = NSLock()
    private var listener: NWListener?
    private var completed = false
    private var onCallback: (@Sendable (Result<(code: String, state: String?), Error>) -> Void)?

    func start(
        port: UInt16,
        onCallback: @escaping @Sendable (Result<(code: String, state: String?), Error>) -> Void
    ) throws {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "SlumberSpotify", code: 1, userInfo: [NSLocalizedDescriptionKey: tr("Invalid loopback port.", "Puerto loopback inválido.")])
        }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
        params.allowLocalEndpointReuse = true

        let listener = try NWListener(using: params)
        self.onCallback = onCallback
        self.listener = listener

        listener.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state {
                self?.finish(.failure(error))
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.handleConnection(connection)
        }

        listener.start(queue: queue)
    }

    func stop() {
        lock.lock()
        completed = true
        let activeListener = listener
        listener = nil
        onCallback = nil
        lock.unlock()
        activeListener?.cancel()
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, error in
            guard let self else {
                connection.cancel()
                return
            }
            if let error {
                connection.cancel()
                self.finish(.failure(error))
                return
            }
            guard let data, let requestText = String(data: data, encoding: .utf8),
                  let firstLine = requestText.split(separator: "\r\n").first ?? requestText.split(separator: "\n").first else {
                connection.cancel()
                return
            }

            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2 else {
                connection.cancel()
                return
            }

            let target = String(parts[1])
            guard target.hasPrefix("/callback"),
                  let components = URLComponents(string: "http://127.0.0.1\(target)") else {
                let notFound = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(content: notFound.data(using: .utf8), completion: .contentProcessed { _ in
                    connection.cancel()
                })
                return
            }

            let items = components.queryItems ?? []
            if let oauthError = items.first(where: { $0.name == "error" })?.value {
                self.sendHTML(
                    on: connection,
                    title: tr("Sign-in Cancelled", "Inicio de sesión cancelado"),
                    body: tr("Spotify returned: \(oauthError). You can close this tab and return to Slumber.", "Spotify devolvió: \(oauthError). Puedes cerrar esta pestaña y volver a Slumber.")
                )
                self.finish(.failure(NSError(
                    domain: "SlumberSpotify",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: tr("Spotify cancelled authorization (\(oauthError)).", "Spotify canceló la autorización (\(oauthError)).")]
                )))
                return
            }

            guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
                self.sendHTML(
                    on: connection,
                    title: tr("Incomplete Response", "Respuesta incompleta"),
                    body: tr("No authorization code was received. Try again from Slumber.", "No se recibió el código de autorización. Vuelve a intentarlo desde Slumber.")
                )
                return
            }

            let state = items.first(where: { $0.name == "state" })?.value
            self.sendHTML(
                on: connection,
                title: tr("Connected to Slumber!", "¡Conectado con Slumber!"),
                body: tr("Your Spotify account is linked. You can close this tab and return to Slumber.", "Tu cuenta de Spotify está vinculada. Puedes cerrar esta pestaña y volver a Slumber.")
            )
            self.finish(.success((code: code, state: state)))
        }
    }

    private func sendHTML(on connection: NWConnection, title: String, body: String) {
        let html = """
        <!doctype html><html lang="\(tr("en", "es"))"><head><meta charset="utf-8"><title>\(title)</title>
        <style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#12161c;color:#f3f4f6;font-family:-apple-system,system-ui,sans-serif}
        .card{max-width:440px;padding:32px 36px;border-radius:20px;background:#1b222c;border:1px solid rgba(255,255,255,.12);text-align:center}
        h1{margin:0 0 12px;font-size:22px;color:#1db954}p{margin:0;line-height:1.5;color:#cbd5e1}</style></head>
        <body><div class="card"><h1>\(title)</h1><p>\(body)</p></div></body></html>
        """
        let bodyData = Data(html.utf8)
        let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var response = Data(header.utf8)
        response.append(bodyData)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func finish(_ result: Result<(code: String, state: String?), Error>) {
        lock.lock()
        guard !completed else {
            lock.unlock()
            return
        }
        completed = true
        let callback = onCallback
        let activeListener = listener
        onCallback = nil
        listener = nil
        lock.unlock()

        activeListener?.cancel()
        callback?(result)
    }
}

/// Official Spotify Web API client (OAuth 2.0 PKCE + Spotify Connect), updated for the 2026 endpoints:
/// - Loopback redirect URI `http://127.0.0.1:43821/callback` (no `localhost`).
/// - Tokens encrypted in macOS Keychain (`Security.framework`, never in JSON or `UserDefaults`).
/// - `/playlists/{id}/items` (with `/tracks` as a fallback), `/search` with `limit=10`, `/me/library`, and `/me/library/contains`.
/// - Does not modify `Spotify.app` or `Spotifast.app`; uses them as optional Spotify Connect receivers in the background.
@MainActor
@Observable
final class SpotifyService {
    static let redirectPort: UInt16 = 43821
    static let redirectURI = "http://127.0.0.1:\(redirectPort)/callback"
    static let developerDashboardURL = URL(string: "https://developer.spotify.com/dashboard")!

    private static let apiBase = "https://api.spotify.com/v1"
    private static let scopes = [
        "user-read-private",
        "user-read-playback-state",
        "user-modify-playback-state",
        "user-read-currently-playing",
        "user-read-recently-played",
        "user-top-read",
        "playlist-read-private",
        "playlist-read-collaborative",
        "user-library-read",
        "user-library-modify",
    ].joined(separator: " ")

    var clientID: String = ""
    var isAuthenticated: Bool = false
    var isAuthenticating: Bool = false
    var isLoadingLibrary: Bool = false
    var isLoadingCollection: Bool = false
    var isSearching: Bool = false
    var isWakingReceiver: Bool = false
    var statusMessage: String?
    var errorMessage: String?

    var userProfile: SpotifyUserProfile?
    var recentTracks: [SpotifyTrack] = []
    var playlists: [SpotifyCollection] = []
    var likedTracks: [SpotifyTrack] = []
    var albums: [SpotifyCollection] = []
    var topArtists: [SpotifyArtist] = []
    /// The account was linked before Slumber asked for `user-top-read`: top artists need a one-time reconnect.
    var topArtistsNeedsReconnect: Bool = false
    /// Recently played playlists/artists outside the library lists (followed playlists past the first page, artists
    /// outside the top list), looked up by URI so Maximized Home can show their real name and cover.
    var recentContextInfo: [String: SpotifyCollection] = [:]
    /// Context lookups that failed this session (editorial playlists are not readable in Personal mode).
    @ObservationIgnored private var failedContextLookups: Set<String> = []

    var selectedCollection: SpotifyCollection?
    var selectedCollectionTracks: [SpotifyTrack] = []
    var selectedCollectionNote: String?

    var searchQuery: String = ""
    var searchTracks: [SpotifyTrack] = []
    var searchCollections: [SpotifyCollection] = []

    /// Full playback state (position, shuffle, device…). Only written when something visible changed.
    var playback: SpotifyPlaybackState?
    /// Current track only; it changes once per song, so lists and backdrops can observe it without
    /// re-rendering on every progress poll.
    var nowPlayingTrack: SpotifyTrack?
    var isAdvertisementPlaying: Bool = false
    var devices: [SpotifyDevice] = []
    var isCurrentTrackLiked: Bool = false

    var currentLyrics: SpotifyLyrics?
    var isLoadingLyrics: Bool = false
    var lyricsTrackID: String?

    /// Account-less mode: Slumber drives the official Spotify app on this Mac through Apple Events.
    /// This is the path for Spotify Free users, who cannot own a working Developer Dashboard Client ID since February 2026.
    var isLocalModeEnabled: Bool = false {
        didSet {
            guard oldValue != isLocalModeEnabled else { return }
            if !isAvailable {
                applyPlayback(nil)
                errorMessage = nil
                statusMessage = nil
            }
            if isConsoleVisible {
                setConsoleVisible(true) // starts or stops polling for the new mode
            }
        }
    }
    /// Set when the Web API answered `PREMIUM_REQUIRED` even though the profile did not say Free (or was not loaded yet).
    var premiumRequiredDetected: Bool = false

    /// Starts `Spotifast` or `Spotify` in the background when no Connect device is active.
    @ObservationIgnored var onRequestWakeAudioReceiver: (() -> (name: String, wasAlreadyRunning: Bool)?)?
    /// Optional fallback in Auto mode (e.g. official Spotify if Spotifast does not register with the Connect cloud).
    @ObservationIgnored var onRequestWakeFallbackReceiver: (() -> (name: String, wasAlreadyRunning: Bool)?)?
    /// Starts the official Spotify app hidden (Free / account-less playback).
    @ObservationIgnored var onRequestLaunchOfficialSpotify: (() -> (name: String, wasAlreadyRunning: Bool)?)?
    /// Fired after a successful sign-in so the persisted account-less mode can be turned off.
    @ObservationIgnored var onSignedIn: (() -> Void)?

    @ObservationIgnored private let localPlayer = SpotifyLocalPlayer()
    @ObservationIgnored private var tokens: StoredSpotifyTokens?
    @ObservationIgnored private var oauthServer: LoopbackOAuthServer?
    @ObservationIgnored private var oauthTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var pendingCodeVerifier: String?
    @ObservationIgnored private var pendingOAuthState: String?
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var pollingGeneration: Int = 0
    @ObservationIgnored private var isConsoleVisible: Bool = false
    @ObservationIgnored private var wantsDeviceList: Bool = false
    @ObservationIgnored private var lastPlaybackRefreshAt: Date = .distantPast
    @ObservationIgnored private var lastWebPlaybackSuccessAt: Date = .distantPast
    @ObservationIgnored private var localNotificationObserver: NSObjectProtocol?
    @ObservationIgnored private var notificationRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var hasVerifiedLocalAutomation: Bool = false
    @ObservationIgnored private var automationHintTask: Task<Void, Never>?
    @ObservationIgnored private var didLoadLibraryCache: Bool = false
    @ObservationIgnored private var activeRefreshTask: Task<String, Error>?
    @ObservationIgnored private var lastCheckedLikedURI: String?
    @ObservationIgnored private var lyricsCache: [String: SpotifyLyrics?] = [:]
    @ObservationIgnored private var lyricsFetchTask: Task<Void, Never>?

    init() {
        if let saved = SpotifyKeychainStore.load() {
            tokens = saved
            isAuthenticated = true
        }
    }

    func setClientID(_ raw: String) {
        clientID = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Playback Mode

    /// The console can be used (linked account, or account-less local mode).
    var isAvailable: Bool { isAuthenticated || isLocalModeEnabled }
    /// Account-less mode without a linked account: Now Playing remote for the Spotify app on this Mac.
    var isLocalOnly: Bool { !isAuthenticated && isLocalModeEnabled }
    /// Linked Spotify Free account: library/search come from the Web API, playback from the Spotify app on this Mac.
    var isFreeAccount: Bool { isAuthenticated && (premiumRequiredDetected || userProfile?.isFree == true) }
    /// Playback commands and state go through the official Spotify app instead of Spotify Connect.
    var usesLocalPlayback: Bool { isLocalOnly || isFreeAccount }
    /// Spotify Connect device switching and the queue (Premium-only Web API features).
    var supportsConnectFeatures: Bool { isAuthenticated && !usesLocalPlayback }
    var isOfficialSpotifyInstalled: Bool { localPlayer.isInstalled }

    static var premiumRequiredMessage: String {
        tr(
            "This needs Spotify Premium. On Spotify Free, Slumber plays music through the Spotify app on this Mac.",
            "Esto requiere Spotify Premium. Con Spotify Free, Slumber reproduce la música en la app de Spotify de este Mac."
        )
    }

    static var localAppMissingMessage: String {
        tr(
            "Spotify Free playback needs the official Spotify app on this Mac. Install it from Packages.",
            "Para reproducir con Spotify Free hace falta la app oficial de Spotify en este Mac. Instálala desde Paquetes."
        )
    }

    private static var automationHintMessage: String {
        tr(
            "If macOS asks, allow Slumber to control Spotify (use the mouse or keyboard on that dialog).",
            "Si macOS lo pregunta, permite que Slumber controle Spotify (usa el ratón o el teclado en ese aviso)."
        )
    }

    // MARK: - Polling Lifecycle (0% CPU/network outside the Spotify view)

    func setConsoleVisible(_ visible: Bool) {
        isConsoleVisible = visible
        guard visible && isAvailable else {
            stopPolling()
            return
        }
        loadLibraryCacheIfNeeded()
        startObservingLocalPlayerNotifications()
        startPolling()
        Task { @MainActor in
            // The profile decides whether playback goes through Spotify Connect (Premium) or the local app (Free).
            if isAuthenticated && userProfile == nil {
                await fetchCurrentUser()
            }
            async let playbackRefresh: Void = refreshPlaybackState()
            if isAuthenticated && (playlists.isEmpty && recentTracks.isEmpty && likedTracks.isEmpty || isLibraryCacheStale) {
                await loadLibrary()
            }
            await playbackRefresh
        }
    }

    /// Called by the console when the Settings tab (device list) or the floating device list is shown or hidden,
    /// so the full device list is only polled while someone is looking at it.
    func setDeviceListVisible(_ visible: Bool) {
        guard wantsDeviceList != visible else { return }
        wantsDeviceList = visible
        if visible && isConsoleVisible {
            Task { await refreshPlaybackState(includeDevices: true) }
        }
    }

    private func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
        notificationRefreshTask?.cancel()
        notificationRefreshTask = nil
        if let observer = localNotificationObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            localNotificationObserver = nil
        }
    }

    private func startPolling() {
        guard pollingTask == nil else { return }
        pollingGeneration += 1
        let generation = pollingGeneration
        pollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let delay = self?.nextPollDelay() ?? .seconds(5)
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let self, self.isAvailable else { break }
                await self.refreshPlaybackState()
            }
            if self?.pollingGeneration == generation {
                self?.pollingTask = nil
            }
        }
    }

    /// Adaptive polling: fast only while music plays, slow when paused/idle, and an extra wake-up right
    /// when the current song should end so the next one shows up without waiting a full cycle.
    private func nextPollDelay() -> Duration {
        let local = usesLocalPlayback
        guard let playback, playback.track != nil else {
            return .seconds(local ? 5 : 8)
        }
        guard playback.isPlaying else {
            return .seconds(local ? 6 : 10)
        }
        // The local app also pushes instant updates through distributed notifications; polling only corrects drift.
        let base: Double = local ? 8 : 5
        let remainingMs = playback.durationMs - playback.interpolatedProgressMs(at: Date())
        if remainingMs > 0, Double(remainingMs) / 1000 + 0.8 < base {
            return .milliseconds(remainingMs + 800)
        }
        return .seconds(base)
    }

    /// The official Spotify app posts `com.spotify.client.PlaybackStateChanged` on every play/pause/track change
    /// (including media keys and changes made in its own window). Reacting to it avoids aggressive polling.
    private func startObservingLocalPlayerNotifications() {
        guard localNotificationObserver == nil else { return }
        localNotificationObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.scheduleNotificationRefresh()
            }
        }
    }

    private func scheduleNotificationRefresh() {
        guard isConsoleVisible, isAvailable else { return }
        notificationRefreshTask?.cancel()
        let local = usesLocalPlayback
        notificationRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(local ? 120 : 600))
            guard !Task.isCancelled, let self else { return }
            // Web API mode: skip if a command just refreshed the state anyway.
            if !local && Date().timeIntervalSince(self.lastPlaybackRefreshAt) < 1.0 { return }
            await self.refreshPlaybackState()
        }
    }

    // MARK: - Library Cache (instant startup)

    private var isLibraryCacheStale: Bool {
        guard let savedAt = librarySavedAt else { return true }
        return Date().timeIntervalSince(savedAt) > 10 * 60
    }

    @ObservationIgnored private var librarySavedAt: Date?

    private func loadLibraryCacheIfNeeded() {
        guard isAuthenticated, !didLoadLibraryCache else { return }
        didLoadLibraryCache = true
        guard playlists.isEmpty && recentTracks.isEmpty && likedTracks.isEmpty,
              let cache = SpotifyLibraryCache.load() else { return }
        librarySavedAt = cache.savedAt
        if userProfile == nil { userProfile = cache.profile }
        recentTracks = cache.recentTracks
        playlists = cache.playlists
        likedTracks = cache.likedTracks
        albums = cache.albums
        topArtists = cache.topArtists ?? []
        recentContextInfo = Dictionary(
            (cache.contextInfo ?? []).map { ($0.uri, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func saveLibraryCache() {
        let cache = SpotifyLibraryCache(
            savedAt: Date(),
            profile: userProfile,
            recentTracks: recentTracks,
            playlists: playlists,
            likedTracks: likedTracks,
            albums: albums,
            topArtists: topArtists,
            contextInfo: Array(recentContextInfo.values)
        )
        librarySavedAt = cache.savedAt
        Task.detached(priority: .utility) {
            cache.save()
        }
    }

    // MARK: - OAuth 2.0 PKCE Sign-In

    func startSignIn(withClientID rawClientID: String) {
        let trimmed = rawClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = tr("First enter your Client ID from the Spotify Developer Dashboard.", "Introduce primero tu Client ID del Spotify Developer Dashboard.")
            return
        }
        clientID = trimmed
        cancelSignIn()
        errorMessage = nil
        statusMessage = tr("Open your browser to authorize Slumber…", "Abre tu navegador para autorizar Slumber…")
        isAuthenticating = true

        let verifier = Self.generateRandomURLSafeString(byteCount: 48)
        let challenge = Self.pkceChallenge(for: verifier)
        let state = Self.generateRandomURLSafeString(byteCount: 24)
        pendingCodeVerifier = verifier
        pendingOAuthState = state

        let server = LoopbackOAuthServer()
        do {
            try server.start(port: Self.redirectPort) { [weak self] result in
                Task { @MainActor [weak self] in
                    await self?.handleOAuthCallback(result)
                }
            }
            oauthServer = server
        } catch {
            isAuthenticating = false
            statusMessage = nil
            errorMessage = tr("Could not open local port 127.0.0.1:\(Self.redirectPort): \(error.localizedDescription)", "No se pudo abrir el puerto local 127.0.0.1:\(Self.redirectPort): \(error.localizedDescription)")
            return
        }

        oauthTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(180))
            guard !Task.isCancelled, let self, self.isAuthenticating else { return }
            self.cancelSignIn()
            self.errorMessage = tr("Spotify sign-in timed out.", "Tiempo de espera agotado al iniciar sesión en Spotify.")
        }

        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: trimmed),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "show_dialog", value: "false"),
        ]
        if let authURL = components.url {
            NSWorkspace.shared.open(authURL)
        }
    }

    func cancelSignIn() {
        oauthTimeoutTask?.cancel()
        oauthTimeoutTask = nil
        oauthServer?.stop()
        oauthServer = nil
        pendingCodeVerifier = nil
        pendingOAuthState = nil
        isAuthenticating = false
        statusMessage = nil
    }

    func signOut() {
        cancelSignIn()
        stopPolling()
        SpotifyKeychainStore.clear()
        SpotifyLibraryCache.clear()
        librarySavedAt = nil
        didLoadLibraryCache = false
        tokens = nil
        isAuthenticated = false
        premiumRequiredDetected = false
        nowPlayingTrack = nil
        isAdvertisementPlaying = false
        userProfile = nil
        recentTracks = []
        playlists = []
        likedTracks = []
        albums = []
        topArtists = []
        topArtistsNeedsReconnect = false
        recentContextInfo = [:]
        failedContextLookups = []
        selectedCollection = nil
        selectedCollectionTracks = []
        selectedCollectionNote = nil
        searchTracks = []
        searchCollections = []
        playback = nil
        devices = []
        isCurrentTrackLiked = false
        lastCheckedLikedURI = nil
        currentLyrics = nil
        lyricsTrackID = nil
        isLoadingLyrics = false
        lyricsFetchTask?.cancel()
        lyricsCache = [:]
        errorMessage = nil
        statusMessage = tr("Signed out of Spotify.", "Sesión de Spotify cerrada.")
        if isConsoleVisible && isLocalModeEnabled {
            setConsoleVisible(true)
        }
    }

    private func handleOAuthCallback(_ result: Result<(code: String, state: String?), Error>) async {
        oauthTimeoutTask?.cancel()
        oauthTimeoutTask = nil
        oauthServer?.stop()
        oauthServer = nil

        NSRunningApplication.current.activate(options: .activateAllWindows)
        NSApplication.shared.activate()

        switch result {
        case .failure(let error):
            isAuthenticating = false
            statusMessage = nil
            errorMessage = error.localizedDescription

        case .success(let payload):
            guard let expectedState = pendingOAuthState, payload.state == expectedState,
                  let verifier = pendingCodeVerifier else {
                isAuthenticating = false
                statusMessage = nil
                errorMessage = tr("Spotify callback CSRF (state) verification failed.", "Error de verificación CSRF (state) en el callback de Spotify.")
                return
            }
            pendingCodeVerifier = nil
            pendingOAuthState = nil
            statusMessage = tr("Exchanging access token…", "Intercambiando token de acceso…")

            do {
                let exchanged = try await exchangeAuthorizationCode(payload.code, verifier: verifier)
                tokens = exchanged
                SpotifyKeychainStore.save(exchanged)
                isLocalModeEnabled = false
                onSignedIn?()
                isAuthenticated = true
                isAuthenticating = false
                premiumRequiredDetected = false
                statusMessage = nil
                errorMessage = nil
                // Reset anything the account-less mode was showing before the account was linked.
                applyPlayback(nil)
                stopPolling()
                if isConsoleVisible {
                    startObservingLocalPlayerNotifications()
                    startPolling()
                }
                await fetchCurrentUser()
                await loadLibrary()
                await refreshPlaybackState()
            } catch {
                isAuthenticating = false
                statusMessage = nil
                errorMessage = tr("Could not connect to Spotify: \(error.localizedDescription)", "Error al conectar con Spotify: \(error.localizedDescription)")
            }
        }
    }

    private func exchangeAuthorizationCode(_ code: String, verifier: String) async throws -> StoredSpotifyTokens {
        let body = formEncoded([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": clientID,
            "code_verifier": verifier,
        ])
        return try await requestToken(formBody: body, fallbackRefreshToken: "")
    }

    private func ensureValidAccessToken() async throws -> String {
        if let current = tokens, current.expiresAt.timeIntervalSinceNow > 90 {
            return current.accessToken
        }
        if let existingTask = activeRefreshTask {
            return try await existingTask.value
        }
        guard let refreshToken = tokens?.refreshToken, !refreshToken.isEmpty else {
            signOut()
            throw NSError(domain: "SlumberSpotify", code: 401, userInfo: [NSLocalizedDescriptionKey: tr("Session expired. Reconnect Spotify.", "Sesión expirada. Vuelve a conectar Spotify.")])
        }
        guard !clientID.isEmpty else {
            throw NSError(domain: "SlumberSpotify", code: 400, userInfo: [NSLocalizedDescriptionKey: tr("Spotify Client ID is missing.", "Falta el Client ID de Spotify.")])
        }

        let task = Task<String, Error> { @MainActor [weak self] in
            guard let self else {
                throw CancellationError()
            }
            let body = self.formEncoded([
                "grant_type": "refresh_token",
                "refresh_token": refreshToken,
                "client_id": self.clientID,
            ])
            let updated = try await self.requestToken(formBody: body, fallbackRefreshToken: refreshToken)
            self.tokens = updated
            SpotifyKeychainStore.save(updated)
            return updated.accessToken
        }
        activeRefreshTask = task
        defer { activeRefreshTask = nil }
        do {
            return try await task.value
        } catch {
            signOut()
            throw error
        }
    }

    private func requestToken(formBody: Data, fallbackRefreshToken: String) async throws -> StoredSpotifyTokens {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formBody

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            let detail = Self.parseSpotifyError(from: data) ?? "HTTP \(status)"
            throw NSError(domain: "SlumberSpotify", code: status, userInfo: [NSLocalizedDescriptionKey: detail])
        }
        let refreshToken = (json["refresh_token"] as? String) ?? fallbackRefreshToken
        let expiresIn = (json["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        return StoredSpotifyTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: Date().addingTimeInterval(expiresIn)
        )
    }

    // MARK: - Library & Search

    func fetchCurrentUser() async {
        guard let (data, status) = try? await apiRequest(path: "/me"), (200...299).contains(status),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = json["id"] as? String else {
            return
        }
        let name = (json["display_name"] as? String) ?? id
        let product = (json["product"] as? String) ?? "unknown"
        let avatar = Self.bestImageURL(from: json["images"] as? [[String: Any]])
        userProfile = SpotifyUserProfile(id: id, displayName: name, product: product, avatarURL: avatar)
    }

    func loadLibrary() async {
        guard isAuthenticated else { return }
        isLoadingLibrary = true
        errorMessage = nil
        defer { isLoadingLibrary = false }

        async let recentTask = fetchRecentTracks()
        async let playlistsTask = fetchUserPlaylists()
        async let likedTask = fetchLikedTracks()
        async let albumsTask = fetchSavedAlbums()
        async let topArtistsTask = fetchTopArtists()

        // Only write arrays that actually changed (avoids re-rendering lists that are already on screen from the cache).
        let newRecent = await recentTask
        let newPlaylists = await playlistsTask
        let newLiked = await likedTask
        let newAlbums = await albumsTask
        let newTopArtists = await topArtistsTask
        if newRecent != recentTracks { recentTracks = newRecent }
        if newPlaylists != playlists { playlists = newPlaylists }
        if newLiked != likedTracks { likedTracks = newLiked }
        if newAlbums != albums { albums = newAlbums }
        if newTopArtists != topArtists { topArtists = newTopArtists }
        await resolveRecentContextInfo()
        saveLibraryCache()
    }

    private func fetchRecentTracks() async -> [SpotifyTrack] {
        guard let (data, status) = try? await apiRequest(path: "/me/player/recently-played?limit=50"),
              (200...299).contains(status),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return recentTracks
        }
        var seen: Set<String> = []
        var result: [SpotifyTrack] = []
        for entry in items {
            if let trackDict = entry["track"] as? [String: Any],
               var track = Self.parseTrack(trackDict),
               seen.insert(track.id).inserted {
                track.playContextURI = (entry["context"] as? [String: Any])?["uri"] as? String
                result.append(track)
            }
        }
        return result
    }

    /// Spotify-style Home shortcuts (the "Good afternoon" grid): playlists played most recently first, then the rest of
    /// the user's playlists and saved albums. Albums whose songs are in the first `recentShown` songs of "Recently
    /// played" are left out, so the grid and the songs row below never show the same thing twice.
    func homeShortcuts(limit: Int, recentShown: Int) -> [SpotifyCollection] {
        let playlistsByURI = Dictionary(playlists.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first })
        let recentAlbumURIs = Set(recentTracks.prefix(recentShown).compactMap(\.albumURI))
        var seen: Set<String> = []
        var result: [SpotifyCollection] = []
        func add(_ collection: SpotifyCollection) {
            guard result.count < limit, seen.insert(collection.uri).inserted else { return }
            result.append(collection)
        }

        for track in recentTracks where result.count < limit {
            if let context = track.playContextURI, let playlist = playlistsByURI[context] {
                add(playlist)
            }
        }
        for playlist in playlists where result.count < limit {
            add(playlist)
        }
        for album in albums where result.count < limit && !recentAlbumURIs.contains(album.uri) {
            add(album)
        }
        return result
    }

    /// Maximized Home: what was played recently, as things you can open again (playlists, albums, Liked Songs,
    /// artists) instead of single songs. Newest first, one tile per context; a song played outside any context counts
    /// as its album. With a short history the rest is filled with the user's playlists and saved albums.
    func recentContexts(limit: Int) -> [SpotifyCollection] {
        var seen: Set<String> = []
        var result: [SpotifyCollection] = []
        func add(_ collection: SpotifyCollection?) {
            guard let collection, result.count < limit, seen.insert(collection.uri).inserted else { return }
            result.append(collection)
        }

        let lookup = contextLookupTables()
        for track in recentTracks where result.count < limit {
            add(recentContext(for: track, lookup: lookup))
        }
        for playlist in playlists where result.count < limit {
            add(playlist)
        }
        for album in albums where result.count < limit {
            add(album)
        }
        return result
    }

    private struct ContextLookupTables {
        let playlists: [String: SpotifyCollection]
        let albums: [String: SpotifyCollection]
        let artists: [String: SpotifyArtist]
    }

    private func contextLookupTables() -> ContextLookupTables {
        ContextLookupTables(
            playlists: Dictionary(playlists.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first }),
            albums: Dictionary(albums.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first }),
            artists: Dictionary(topArtists.map { ($0.uri, $0) }, uniquingKeysWith: { first, _ in first })
        )
    }

    /// The tile a recently played song stands for. Unknown playlist/artist contexts fall back to the song's album
    /// until `resolveRecentContextInfo()` has looked them up.
    private func recentContext(for track: SpotifyTrack, lookup: ContextLookupTables) -> SpotifyCollection? {
        if let context = track.playContextURI {
            if SpotifyCollection.isLikedSongsURI(context) {
                return likedSongsCollection(uri: context)
            }
            if let playlist = lookup.playlists[context] ?? recentContextInfo[context] {
                return playlist
            }
            if let artist = lookup.artists[context] {
                return Self.artistCollection(artist)
            }
            if let album = lookup.albums[context] {
                return album
            }
        }
        guard let albumURI = track.albumURI, albumURI.hasPrefix("spotify:album:") else { return nil }
        if let album = lookup.albums[albumURI] {
            return album
        }
        return SpotifyCollection(
            id: Self.spotifyID(fromURI: albumURI),
            uri: albumURI,
            name: track.albumName,
            detail: track.artistsText,
            trackCount: nil,
            artworkURL: track.artworkURL,
            thumbnailURL: track.thumbnailURL,
            isAlbum: true
        )
    }

    /// Liked Songs as a Home tile. It has no cover: the view draws Spotify's gradient heart.
    private func likedSongsCollection(uri: String) -> SpotifyCollection {
        SpotifyCollection(
            id: "liked-songs",
            uri: uri,
            name: tr("Liked Songs", "Canciones que te gustan"),
            detail: "",
            trackCount: nil,
            artworkURL: nil,
            thumbnailURL: nil,
            isAlbum: false
        )
    }

    private static func artistCollection(_ artist: SpotifyArtist) -> SpotifyCollection {
        SpotifyCollection(
            id: artist.id,
            uri: artist.uri,
            name: artist.name,
            detail: "",
            trackCount: nil,
            artworkURL: artist.imageURL,
            thumbnailURL: artist.thumbnailURL,
            isAlbum: false
        )
    }

    private static func spotifyID(fromURI uri: String) -> String {
        uri.split(separator: ":").last.map(String.init) ?? uri
    }

    /// Looks up the playlists and artists among the newest recently played contexts that the library lists do not
    /// cover, so Maximized Home shows their real name and cover. At most a handful of small requests per refresh;
    /// failures are remembered for the session.
    private func resolveRecentContextInfo() async {
        let lookup = contextLookupTables()
        var distinctContexts: Set<String> = []
        var pending: [String] = []
        for track in recentTracks {
            guard let context = track.playContextURI ?? track.albumURI else { continue }
            guard distinctContexts.insert(context).inserted else { continue }
            // Maximized shows 8 tiles; look a little further so skipped contexts still leave 8.
            if distinctContexts.count > 12 { break }
            let isPlaylist = context.hasPrefix("spotify:playlist:")
            let isArtist = context.hasPrefix("spotify:artist:")
            guard isPlaylist || isArtist,
                  lookup.playlists[context] == nil,
                  lookup.artists[context] == nil,
                  recentContextInfo[context] == nil,
                  !failedContextLookups.contains(context) else { continue }
            pending.append(context)
        }

        for context in pending {
            let id = Self.spotifyID(fromURI: context)
            let isArtist = context.hasPrefix("spotify:artist:")
            let path = isArtist ? "/artists/\(id)" : "/playlists/\(id)?fields=id,uri,name,images,owner(display_name)"
            guard let (data, status) = try? await apiRequest(path: path),
                  (200...299).contains(status),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let collection = isArtist ? Self.parseArtist(dict).map(Self.artistCollection) : Self.parsePlaylist(dict) else {
                failedContextLookups.insert(context)
                continue
            }
            recentContextInfo[context] = collection
        }
    }

    private func fetchUserPlaylists() async -> [SpotifyCollection] {
        guard let (data, status) = try? await apiRequest(path: "/me/playlists?limit=30"),
              (200...299).contains(status),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return playlists
        }
        return items.compactMap(Self.parsePlaylist)
    }

    private func fetchLikedTracks() async -> [SpotifyTrack] {
        guard let (data, status) = try? await apiRequest(path: "/me/tracks?limit=50&market=from_token"),
              (200...299).contains(status),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return likedTracks
        }
        return items.compactMap { entry in
            (entry["track"] as? [String: Any]).flatMap { Self.parseTrack($0) }
        }
    }

    private func fetchSavedAlbums() async -> [SpotifyCollection] {
        guard let (data, status) = try? await apiRequest(path: "/me/albums?limit=30"),
              (200...299).contains(status),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return albums
        }
        return items.compactMap { entry in
            (entry["album"] as? [String: Any]).flatMap(Self.parseAlbum)
        }
    }

    /// "Your top artists" like stats.fm / the Spotify app: last ~4 weeks, falling back to ~6 months for new accounts.
    /// Accounts linked before `user-top-read` was requested answer 401/403 until they reconnect once.
    private func fetchTopArtists() async -> [SpotifyArtist] {
        for range in ["short_term", "medium_term"] {
            guard let (data, status) = try? await apiRequest(path: "/me/top/artists?limit=12&time_range=\(range)") else {
                return topArtists
            }
            if status == 401 || status == 403 {
                topArtistsNeedsReconnect = true
                return topArtists
            }
            guard (200...299).contains(status),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = root["items"] as? [[String: Any]] else {
                return topArtists
            }
            topArtistsNeedsReconnect = false
            let parsed = items.compactMap(Self.parseArtist)
            if !parsed.isEmpty { return parsed }
        }
        return []
    }

    func openCollection(_ collection: SpotifyCollection) async {
        selectedCollection = collection
        selectedCollectionTracks = []
        selectedCollectionNote = nil
        isLoadingCollection = true
        defer { isLoadingCollection = false }

        if collection.isAlbum {
            guard let (data, status) = try? await apiRequest(path: "/albums/\(collection.id)/tracks?limit=50"),
                  (200...299).contains(status),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = root["items"] as? [[String: Any]] else {
                selectedCollectionNote = tr("Album tracks could not be loaded, but you can play it directly.", "No se pudieron cargar las pistas del álbum, pero puedes reproducirlo directamente.")
                return
            }
            selectedCollectionTracks = items.compactMap { dict in
                Self.parseTrack(
                    dict,
                    fallbackAlbumName: collection.name,
                    fallbackAlbumURI: collection.uri,
                    fallbackArtworkURL: collection.artworkURL,
                    fallbackThumbnailURL: collection.thumbnailURL
                )
            }
            return
        }

        // 2026 endpoint `/playlists/{id}/items`, with the legacy `/tracks` endpoint as a fallback.
        let candidatePaths = [
            "/playlists/\(collection.id)/items?limit=50",
            "/playlists/\(collection.id)/tracks?limit=50",
        ]
        for path in candidatePaths {
            if let (data, status) = try? await apiRequest(path: path), (200...299).contains(status),
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = root["items"] as? [[String: Any]] {
                let parsed = items.compactMap { entry -> SpotifyTrack? in
                    if let itemDict = entry["item"] as? [String: Any] {
                        return Self.parseTrack(itemDict)
                    }
                    if let trackDict = entry["track"] as? [String: Any] {
                        return Self.parseTrack(trackDict)
                    }
                    return nil
                }
                selectedCollectionTracks = parsed
                if parsed.isEmpty {
                    selectedCollectionNote = tr("This playlist is empty or contains only items that cannot be played here.", "Esta playlist está vacía o solo contiene elementos no reproducibles aquí.")
                }
                return
            }
        }

        selectedCollectionNote = tr("Personal mode cannot show tracks from some editorial playlists, but you can play the playlist directly above.", "Spotify restringe ver el listado de algunas playlists editoriales en modo Personal, pero puedes reproducirla directamente arriba.")
    }

    func closeCollection() {
        selectedCollection = nil
        selectedCollectionTracks = []
        selectedCollectionNote = nil
    }

    func performSearch(_ rawQuery: String? = nil) async {
        let query = (rawQuery ?? searchQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        searchQuery = query
        guard !query.isEmpty else {
            searchTracks = []
            searchCollections = []
            return
        }
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return }
        isSearching = true
        errorMessage = nil
        defer { isSearching = false }

        // Maximum limit of 10 on the Spotify Web API Personal tier (February 2026 update).
        do {
            let (data, status) = try await apiRequest(path: "/search?q=\(encoded)&type=track,album,playlist&limit=10")
            guard (200...299).contains(status),
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                errorMessage = Self.parseSpotifyError(from: data)
                    ?? tr("Spotify search failed (HTTP \(status)).", "Error buscando en Spotify (HTTP \(status)).")
                return
            }
            let tracksObj = root["tracks"] as? [String: Any]
            let albumsObj = root["albums"] as? [String: Any]
            let playlistsObj = root["playlists"] as? [String: Any]

            searchTracks = (tracksObj?["items"] as? [[String: Any]] ?? []).compactMap { Self.parseTrack($0) }
            let foundAlbums = (albumsObj?["items"] as? [[String: Any]] ?? []).compactMap(Self.parseAlbum)
            let foundPlaylists = (playlistsObj?["items"] as? [[String: Any]] ?? []).compactMap(Self.parsePlaylist)
            searchCollections = foundAlbums + foundPlaylists
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Playback State (Spotify Connect for Premium · official Spotify app for Free / account-less)

    func refreshPlaybackState(includeDevices: Bool = false) async {
        guard isAvailable else { return }
        lastPlaybackRefreshAt = Date()
        if usesLocalPlayback {
            await refreshLocalPlayback()
        } else if includeDevices || wantsDeviceList {
            async let devicesTask = fetchDevices()
            async let playerTask = fetchPlayback()
            let newDevices = await devicesTask
            if newDevices != devices { devices = newDevices }
            applyPlayback(await playerTask)
        } else {
            // `/me/player` already includes the active device; the full list is only fetched when it is on screen.
            applyPlayback(await fetchPlayback())
        }
        await updateLikedStateIfNeeded()
    }

    /// Writes playback state only when it changed in a way the UI can see.
    private func applyPlayback(_ updated: SpotifyPlaybackState?) {
        if let updated, let current = playback, current.isEquivalent(to: updated) {
            // Same song/state and the interpolated position is still accurate: keep the current value.
        } else if playback != updated {
            playback = updated
        }
        let track = updated?.track
        if nowPlayingTrack != track { nowPlayingTrack = track }
        let isAd = track?.uri.hasPrefix("spotify:ad:") == true
        if isAdvertisementPlaying != isAd { isAdvertisementPlaying = isAd }
    }

    private func updateLikedStateIfNeeded() async {
        guard isAuthenticated, let uri = nowPlayingTrack?.uri,
              uri.hasPrefix("spotify:track:") || uri.hasPrefix("spotify:episode:") else {
            lastCheckedLikedURI = nil
            if isCurrentTrackLiked { isCurrentTrackLiked = false }
            return
        }
        guard uri != lastCheckedLikedURI else { return }
        lastCheckedLikedURI = uri
        let liked = await checkIfURILiked(uri)
        if isCurrentTrackLiked != liked { isCurrentTrackLiked = liked }
    }

    private func fetchDevices() async -> [SpotifyDevice] {
        guard let (data, status) = try? await apiRequest(path: "/me/player/devices"),
              (200...299).contains(status),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["devices"] as? [[String: Any]] else {
            return devices
        }
        return list.compactMap { d in
            guard let id = d["id"] as? String, !id.isEmpty,
                  let name = d["name"] as? String else { return nil }
            return SpotifyDevice(
                id: id,
                name: name,
                type: (d["type"] as? String) ?? "Speaker",
                isActive: (d["is_active"] as? Bool) ?? false,
                isRestricted: (d["is_restricted"] as? Bool) ?? false,
                volumePercent: (d["volume_percent"] as? NSNumber)?.intValue
            )
        }
    }

    private func fetchPlayback() async -> SpotifyPlaybackState? {
        guard let (data, status) = try? await apiRequest(path: "/me/player?additional_types=track,episode") else {
            return playback
        }
        if status == 204 || data.isEmpty {
            lastWebPlaybackSuccessAt = Date()
            return nil
        }
        guard (200...299).contains(status),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return playback
        }
        lastWebPlaybackSuccessAt = Date()
        let isPlaying = (root["is_playing"] as? Bool) ?? false
        let progressMs = (root["progress_ms"] as? NSNumber)?.intValue ?? 0
        let shuffle = (root["shuffle_state"] as? Bool) ?? false
        let repeatRaw = (root["repeat_state"] as? String) ?? "off"
        let repeatMode = SpotifyRepeatMode(rawValue: repeatRaw) ?? .off
        var track = (root["item"] as? [String: Any]).flatMap { Self.parseTrack($0) }
        let device: SpotifyDevice? = (root["device"] as? [String: Any]).flatMap { d in
            guard let id = d["id"] as? String, let name = d["name"] as? String else { return nil }
            return SpotifyDevice(
                id: id,
                name: name,
                type: (d["type"] as? String) ?? "Speaker",
                isActive: (d["is_active"] as? Bool) ?? false,
                isRestricted: (d["is_restricted"] as? Bool) ?? false,
                volumePercent: (d["volume_percent"] as? NSNumber)?.intValue
            )
        }
        // During track changes or when pausing in some clients, Spotify returns `item: null` for the same device.
        if track == nil, let previous = playback, previous.device?.id == device?.id,
           let prevTrack = previous.track, (root["currently_playing_type"] as? String) != "ad" {
            track = prevTrack
        }
        return SpotifyPlaybackState(
            isPlaying: isPlaying,
            track: track,
            progressMs: progressMs,
            durationMs: track?.durationMs ?? 0,
            shuffleState: shuffle,
            repeatState: repeatMode,
            device: device,
            fetchedAt: Date()
        )
    }

    // MARK: - Local Playback (official Spotify app via Apple Events · Free & account-less)

    private func refreshLocalPlayback() async {
        guard localPlayer.isRunning else {
            applyPlayback(nil)
            return
        }
        if !hasVerifiedLocalAutomation { scheduleAutomationHint() }
        do {
            let snapshot = try await localPlayer.fetchSnapshot()
            markLocalAutomationVerified()
            applyPlayback(snapshot.map(Self.playbackState(from:)))
        } catch SpotifyLocalPlayerError.notAuthorized {
            handleLocalError(.notAuthorized)
        } catch {
            // Transient (Spotify starting, quitting, busy, or the consent dialog still open): keep the last known state.
        }
    }

    private static func playbackState(from snapshot: SpotifyLocalSnapshot) -> SpotifyPlaybackState {
        let isAd = snapshot.isAdvertisement
        let uri = snapshot.trackURI ?? "spotify:local:\(snapshot.name)"
        let id = uri.split(separator: ":").last.map(String.init) ?? uri
        let track = SpotifyTrack(
            id: id,
            uri: uri,
            name: isAd
                ? tr("Advertisement", "Anuncio")
                : (snapshot.name.isEmpty ? tr("Unknown Track", "Canción desconocida") : snapshot.name),
            artistsText: isAd
                ? "Spotify"
                : (snapshot.artist.isEmpty ? tr("Unknown Artist", "Artista desconocido") : snapshot.artist),
            albumName: isAd ? "" : snapshot.album,
            albumURI: nil,
            artworkURL: snapshot.artworkURL,
            thumbnailURL: snapshot.artworkURL,
            durationMs: snapshot.durationMs,
            isPlayable: !isAd
        )
        let device = SpotifyDevice(
            id: SpotifyLocalPlayer.localDeviceID,
            name: tr("Spotify on this Mac", "Spotify en este Mac"),
            type: "Computer",
            isActive: true,
            isRestricted: false,
            volumePercent: snapshot.volume
        )
        return SpotifyPlaybackState(
            isPlaying: snapshot.isPlaying,
            track: track,
            progressMs: snapshot.positionMs,
            durationMs: snapshot.durationMs,
            shuffleState: snapshot.shuffling,
            repeatState: snapshot.repeating ? .context : .off,
            device: device,
            fetchedAt: Date()
        )
    }

    /// Shows the Automation hint only if the first Apple Event takes long enough to suggest macOS is showing its consent dialog.
    private func scheduleAutomationHint() {
        guard automationHintTask == nil else { return }
        automationHintTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard let self, !Task.isCancelled, !self.hasVerifiedLocalAutomation else { return }
            self.statusMessage = Self.automationHintMessage
        }
    }

    private func markLocalAutomationVerified() {
        automationHintTask?.cancel()
        automationHintTask = nil
        guard !hasVerifiedLocalAutomation else { return }
        hasVerifiedLocalAutomation = true
        if statusMessage == Self.automationHintMessage { statusMessage = nil }
        if errorMessage == SpotifyLocalPlayerError.notAuthorized.localizedMessage { errorMessage = nil }
    }

    private func handleLocalError(_ error: SpotifyLocalPlayerError) {
        automationHintTask?.cancel()
        automationHintTask = nil
        if statusMessage == Self.automationHintMessage { statusMessage = nil }
        switch error {
        case .notAuthorized:
            hasVerifiedLocalAutomation = false
            errorMessage = error.localizedMessage
        case .notInstalled:
            errorMessage = Self.localAppMissingMessage
        case .notRunning, .timedOut, .scriptFailed:
            errorMessage = error.localizedMessage
        }
    }

    /// Starts the official Spotify app hidden and waits until it answers Apple Events.
    private func launchLocalSpotifyAndWait() async -> Bool {
        guard let info = onRequestLaunchOfficialSpotify?() else {
            errorMessage = Self.localAppMissingMessage
            return false
        }
        if info.wasAlreadyRunning && localPlayer.isRunning { return true }
        let startingMessage = tr("Starting Spotify in the background…", "Iniciando Spotify en segundo plano…")
        isWakingReceiver = true
        errorMessage = nil
        statusMessage = startingMessage
        defer { isWakingReceiver = false }

        for _ in 0..<30 { // up to ~15 s on a cold start
            try? await Task.sleep(for: .milliseconds(500))
            guard localPlayer.isRunning else { continue }
            do {
                _ = try await localPlayer.fetchSnapshot()
                markLocalAutomationVerified()
                // Spotify answers Apple Events slightly before its player accepts commands.
                try? await Task.sleep(for: .milliseconds(900))
                if statusMessage == startingMessage { statusMessage = nil }
                return true
            } catch let error as SpotifyLocalPlayerError {
                if case .notAuthorized = error {
                    handleLocalError(error)
                    return false
                }
            } catch {}
        }
        if statusMessage == startingMessage { statusMessage = nil }
        errorMessage = tr(
            "Spotify took too long to start. Open it once, sign in, and try again.",
            "Spotify tardó demasiado en arrancar. Ábrelo una vez, inicia sesión y vuelve a intentarlo."
        )
        return false
    }

    /// Runs a command on the official Spotify app. With `launchIfNeeded`, Spotify is started hidden first
    /// (on Spotify Free there is no other way to make sound on this Mac).
    @discardableResult
    private func performLocal(
        launchIfNeeded: Bool = false,
        _ operation: (SpotifyLocalPlayer) async throws -> Void
    ) async -> Bool {
        if !localPlayer.isRunning {
            guard launchIfNeeded else {
                errorMessage = localPlayer.isInstalled
                    ? tr(
                        "Spotify isn't playing on this Mac yet. Press Play to start it.",
                        "Spotify aún no está sonando en este Mac. Pulsa Play para iniciarlo."
                    )
                    : Self.localAppMissingMessage
                return false
            }
            // The launcher also checks Slumber's custom install folder (e.g. an external SSD).
            guard await launchLocalSpotifyAndWait() else { return false }
        }
        if !hasVerifiedLocalAutomation { scheduleAutomationHint() }
        do {
            try await operation(localPlayer)
            markLocalAutomationVerified()
            errorMessage = nil
            try? await Task.sleep(for: .milliseconds(180))
            await refreshPlaybackState()
            return true
        } catch let error as SpotifyLocalPlayerError {
            handleLocalError(error)
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Sends an action through Spotify Connect, or through the Spotify app when the account is Free / not linked.
    /// If Spotify Connect answers `PREMIUM_REQUIRED` mid-session, the same action is replayed locally right away.
    @discardableResult
    private func routePlayback(web: () async -> Bool, local: () async -> Bool) async -> Bool {
        if usesLocalPlayback { return await local() }
        let wasFree = isFreeAccount
        let ok = await web()
        if !ok && !wasFree && isFreeAccount {
            return await local()
        }
        return ok
    }

    /// Ads cannot be skipped or seeked on Spotify Free; say so instead of silently ignoring the button.
    private func blockIfAdvertisement() -> Bool {
        guard isAdvertisementPlaying else { return false }
        errorMessage = tr("Ads can't be skipped on Spotify Free.", "Los anuncios no se pueden saltar en Spotify Free.")
        return true
    }

    // MARK: - Spotify Connect Targets

    private func resolveTargetDeviceID() async -> String? {
        // Fast path: the last successful `/me/player` poll already reported an active device, so skip a round trip.
        if let current = playback?.device, current.isActive, !current.isRestricted,
           current.id != SpotifyLocalPlayer.localDeviceID,
           Date().timeIntervalSince(lastWebPlaybackSuccessAt) < 30 {
            return current.id
        }
        let fresh = await fetchDevices()
        if fresh != devices { devices = fresh }
        if let active = devices.first(where: { $0.isActive && !$0.isRestricted }) {
            return active.id
        }
        if let computer = devices.first(where: { $0.type.lowercased() == "computer" && !$0.isRestricted }) {
            return computer.id
        }
        if let any = devices.first(where: { !$0.isRestricted }) {
            return any.id
        }
        // If no Connect device is available, start Spotifast or Spotify hidden on the Mac.
        return await wakeLocalReceiverAndWaitForDevice()
    }

    private func activeOrKnownDeviceID() -> String? {
        if let active = playback?.device, !active.isRestricted, active.id != SpotifyLocalPlayer.localDeviceID {
            return active.id
        }
        if let active = devices.first(where: { $0.isActive && !$0.isRestricted }) {
            return active.id
        }
        return devices.first(where: { !$0.isRestricted })?.id
    }

    private func waitForAnyConnectDevice(attempts: Int) async -> String? {
        for _ in 0..<attempts {
            try? await Task.sleep(for: .milliseconds(500))
            let fresh = await fetchDevices()
            if fresh != devices { devices = fresh }
            if let computer = devices.first(where: { !$0.isRestricted && ($0.isActive || $0.type.lowercased() == "computer") }) {
                return computer.id
            }
            if let any = devices.first(where: { !$0.isRestricted }) {
                return any.id
            }
        }
        return nil
    }

    private var noConnectDeviceMessage: String {
        tr(
            "No active Spotify Connect device found. Open Spotifast, Spotify, or the app on your phone.",
            "No se encontró ningún dispositivo Spotify Connect activo. Abre Spotifast, Spotify o la app en tu móvil."
        )
    }

    @discardableResult
    func wakeLocalReceiverAndWaitForDevice() async -> String? {
        if usesLocalPlayback {
            // Free / account-less: the only receiver is the official Spotify app on this Mac.
            guard await launchLocalSpotifyAndWait() else { return nil }
            await refreshPlaybackState()
            return SpotifyLocalPlayer.localDeviceID
        }
        guard let wakeInfo = onRequestWakeAudioReceiver?() else {
            return nil
        }
        let receiverName = wakeInfo.name
        isWakingReceiver = true
        errorMessage = nil
        statusMessage = tr(
            "Starting \(receiverName) in background…",
            "Iniciando \(receiverName) en segundo plano…"
        )
        defer { isWakingReceiver = false }

        // If Spotifast was already open but does not appear in Connect, do not wait the full 8 seconds before falling back.
        let primaryAttempts: Int = if receiverName == "Spotifast" {
            wakeInfo.wasAlreadyRunning ? 3 : 12
        } else {
            wakeInfo.wasAlreadyRunning ? 4 : 12
        }

        if let found = await waitForAnyConnectDevice(attempts: primaryAttempts) {
            statusMessage = nil
            return found
        }

        // If Spotifast did not appear in Auto mode (e.g. it only advertises through local Zeroconf without a cloud session),
        // try to wake the official Spotify app automatically.
        if receiverName == "Spotifast", let fallbackInfo = onRequestWakeFallbackReceiver?() {
            let fallbackName = fallbackInfo.name
            statusMessage = tr(
                "Spotifast isn't registered in Connect; trying \(fallbackName)…",
                "Spotifast no se registró en Connect; probando \(fallbackName)…"
            )
            if let found = await waitForAnyConnectDevice(attempts: fallbackInfo.wasAlreadyRunning ? 4 : 12) {
                statusMessage = nil
                return found
            }
        }

        if receiverName == "Spotifast" {
            statusMessage = tr(
                "Spotifast started, but Spotify doesn't see it in the cloud. Open Spotifast once to sign in, or switch the receiver to official Spotify (\(buttonName(.menu)) on Hub).",
                "Spotifast arrancó, pero Spotify no lo ve en la nube. Ábrelo una vez para iniciar sesión en Spotifast o cambia el receptor a Spotify oficial (\(buttonName(.menu)) en el Hub)."
            )
        } else {
            statusMessage = tr(
                "\(receiverName) hasn't appeared in Spotify Connect yet. Check that you're signed in and press Refresh.",
                "\(receiverName) no apareció aún en Spotify Connect. Revisa que tenga tu sesión iniciada y pulsa Actualizar."
            )
        }
        return nil
    }

    // MARK: - Play Actions

    func playTrack(_ track: SpotifyTrack, inContextURI contextURI: String? = nil) async {
        guard track.isPlayable else {
            errorMessage = tr("This song is a local file or is unavailable in your region.", "Esta canción es un archivo local o no está disponible en tu región.")
            return
        }
        await routePlayback(
            web: { await self.webPlayTrack(track, contextURI: contextURI) },
            local: { await self.performLocal(launchIfNeeded: true) { try await $0.play(uri: track.uri, inContext: contextURI) } }
        )
    }

    private func webPlayTrack(_ track: SpotifyTrack, contextURI: String?) async -> Bool {
        guard let deviceID = await resolveTargetDeviceID() else {
            errorMessage = noConnectDeviceMessage
            return false
        }
        var payload: [String: Any] = [:]
        if let contextURI {
            payload["context_uri"] = contextURI
            payload["offset"] = ["uri": track.uri]
        } else {
            payload["uris"] = [track.uri]
        }
        return await sendPlayWithTransferFallback(deviceID: deviceID, payload: payload)
    }

    /// Plays from "Liked Songs." First tries the native collection context
    /// (avoids `403 · Restriction violated` rejections for long `uris` lists and keeps the full library),
    /// then a filtered batch of playable URIs, then a single track, and finally its album.
    func playLikedTrack(at index: Int) async {
        guard likedTracks.indices.contains(index) else { return }
        let track = likedTracks[index]
        guard track.isPlayable else {
            errorMessage = tr("“\(track.name)” is a local file or cannot be played through the API.", "«\(track.name)» es un archivo local o no está disponible para reproducirse desde la API.")
            return
        }
        if userProfile == nil {
            await fetchCurrentUser()
        }
        let collectionURI = userProfile.map { "spotify:user:\($0.id):collection" }
        await routePlayback(
            web: { await self.webPlayLiked(track: track, index: index, collectionURI: collectionURI) },
            local: {
                await self.performLocal(launchIfNeeded: true) {
                    try await $0.play(uri: track.collectionOffsetURI ?? track.uri, inContext: collectionURI)
                }
            }
        )
    }

    private func webPlayLiked(track: SpotifyTrack, index: Int, collectionURI: String?) async -> Bool {
        guard let deviceID = await resolveTargetDeviceID() else {
            errorMessage = noConnectDeviceMessage
            return false
        }
        if let collectionURI {
            let collectionPayload: [String: Any] = if index == 0 {
                ["context_uri": collectionURI]
            } else {
                [
                    "context_uri": collectionURI,
                    "offset": ["uri": track.collectionOffsetURI ?? track.uri],
                ]
            }
            if await sendPlayWithTransferFallback(deviceID: deviceID, payload: collectionPayload, silentOnError: true) {
                return true
            }
            if premiumRequiredDetected { return false }
        }
        return await playFilteredBatchWithFallbacks(tracks: likedTracks, startingAt: index, deviceID: deviceID)
    }

    /// Plays from a track in a flat list (e.g. Recent or Search),
    /// queuing up to 30 consecutive playable tracks and falling back to a single track if the receiver rejects the batch.
    /// The Spotify app (Free) cannot take a custom list, so there the song plays inside its album.
    func playTracks(_ tracks: [SpotifyTrack], startingAt index: Int) async {
        guard tracks.indices.contains(index) else { return }
        let track = tracks[index]
        guard track.isPlayable else {
            errorMessage = tr("“\(track.name)” is a local file or cannot be played through the API.", "«\(track.name)» es un archivo local o no está disponible para reproducirse desde la API.")
            return
        }
        await routePlayback(
            web: {
                guard let deviceID = await self.resolveTargetDeviceID() else {
                    self.errorMessage = self.noConnectDeviceMessage
                    return false
                }
                return await self.playFilteredBatchWithFallbacks(tracks: tracks, startingAt: index, deviceID: deviceID)
            },
            local: { await self.performLocal(launchIfNeeded: true) { try await $0.play(uri: track.uri, inContext: track.albumURI) } }
        )
    }

    private func playFilteredBatchWithFallbacks(tracks: [SpotifyTrack], startingAt index: Int, deviceID: String) async -> Bool {
        let primary = tracks[index]
        var seen: Set<String> = []
        var uris: [String] = []
        for candidate in tracks[index...] {
            guard candidate.isPlayable, candidate.uri.hasPrefix("spotify:track:"),
                  seen.insert(candidate.uri).inserted else { continue }
            uris.append(candidate.uri)
            if uris.count >= 30 { break }
        }
        if uris.isEmpty {
            uris = [primary.uri]
        }

        if uris.count > 1,
           await sendPlayWithTransferFallback(deviceID: deviceID, payload: ["uris": uris], silentOnError: true) {
            return true
        }
        if premiumRequiredDetected { return false }

        let hasAlbumFallback = primary.albumURI?.isEmpty == false
        if await sendPlayWithTransferFallback(deviceID: deviceID, payload: ["uris": [primary.uri]], silentOnError: hasAlbumFallback) {
            return true
        }
        if premiumRequiredDetected { return false }

        if let albumURI = primary.albumURI, !albumURI.isEmpty {
            let albumPayload: [String: Any] = [
                "context_uri": albumURI,
                "offset": ["uri": primary.uri],
            ]
            return await sendPlayWithTransferFallback(deviceID: deviceID, payload: albumPayload, silentOnError: false)
        }
        return false
    }

    func playCollection(_ collection: SpotifyCollection, shuffle: Bool = false) async {
        await playContext(uri: collection.uri, shuffle: shuffle)
    }

    /// Plays an artist as a context (their popular songs), like pressing play on an artist in Spotify.
    func playArtist(_ artist: SpotifyArtist) async {
        await playContext(uri: artist.uri, shuffle: false)
    }

    private func playContext(uri: String, shuffle: Bool) async {
        await routePlayback(
            web: {
                guard let deviceID = await self.resolveTargetDeviceID() else {
                    self.errorMessage = self.noConnectDeviceMessage
                    return false
                }
                if shuffle {
                    _ = try? await self.apiRequest(method: "PUT", path: "/me/player/shuffle?state=true&device_id=\(deviceID)")
                }
                return await self.sendPlayWithTransferFallback(deviceID: deviceID, payload: ["context_uri": uri])
            },
            local: {
                await self.performLocal(launchIfNeeded: true) { player in
                    if shuffle {
                        try await player.setShuffling(true)
                    }
                    try await player.play(uri: uri)
                }
            }
        )
    }

    @discardableResult
    private func sendPlayWithTransferFallback(
        deviceID: String,
        payload: [String: Any],
        silentOnError: Bool = false
    ) async -> Bool {
        let isAlreadyActive = devices.first(where: { $0.id == deviceID })?.isActive == true
            || playback?.device?.id == deviceID
        let ok = await sendPlaybackCommand(
            method: "PUT",
            path: "/me/player/play?device_id=\(deviceID)",
            jsonBody: payload,
            silentOnError: silentOnError || !isAlreadyActive
        )
        if ok { return true }
        if premiumRequiredDetected { return false }
        // Some receivers (e.g. Spotifast/librespot) return 403/404 if the device
        // was not marked active yet; transfer playback first and retry once.
        if !isAlreadyActive {
            let transferBody: [String: Any] = ["device_ids": [deviceID], "play": false]
            if let bodyData = try? JSONSerialization.data(withJSONObject: transferBody),
               let (_, transferStatus) = try? await apiRequest(method: "PUT", path: "/me/player", body: bodyData),
               (200...299).contains(transferStatus) {
                try? await Task.sleep(for: .milliseconds(350))
                return await sendPlaybackCommand(
                    method: "PUT",
                    path: "/me/player/play?device_id=\(deviceID)",
                    jsonBody: payload,
                    silentOnError: silentOnError
                )
            }
            if !silentOnError {
                errorMessage = tr("Could not activate the selected Spotify Connect device.", "No se pudo activar el dispositivo Spotify Connect seleccionado.")
            }
        }
        return false
    }

    // MARK: - Transport

    func togglePlayPause() async {
        // Pausing/resuming is allowed during ads; only skipping and seeking are blocked.
        let wasPlaying = playback?.isPlaying == true
        setOptimisticPlaying(!wasPlaying)
        let ok = await routePlayback(
            web: { await self.webTogglePlayPause(wasPlaying: wasPlaying) },
            local: { await self.performLocal(launchIfNeeded: !wasPlaying) { try await $0.playPause() } }
        )
        if !ok { setOptimisticPlaying(wasPlaying) }
    }

    private func webTogglePlayPause(wasPlaying: Bool) async -> Bool {
        if wasPlaying {
            let suffix = activeOrKnownDeviceID().map { "?device_id=\($0)" } ?? ""
            return await sendPlaybackCommand(method: "PUT", path: "/me/player/pause\(suffix)")
        }
        guard let deviceID = await resolveTargetDeviceID() else {
            errorMessage = tr("No active Spotify Connect device. Check the Devices tab.", "No hay dispositivo Spotify Connect activo. Revisa la pestaña Dispositivos.")
            return false
        }
        return await sendPlaybackCommand(method: "PUT", path: "/me/player/play?device_id=\(deviceID)")
    }

    /// Flips play/pause instantly in the UI; the next refresh confirms (or the caller reverts on failure).
    private func setOptimisticPlaying(_ isPlaying: Bool) {
        guard var current = playback, current.track != nil, current.isPlaying != isPlaying else { return }
        let now = Date()
        current.progressMs = current.interpolatedProgressMs(at: now)
        current.isPlaying = isPlaying
        current.fetchedAt = now
        playback = current
    }

    func nextTrack() async {
        guard !blockIfAdvertisement() else { return }
        await routePlayback(
            web: { await self.webSkip("next") },
            local: { await self.performLocal { try await $0.nextTrack() } }
        )
    }

    func previousTrack() async {
        guard !blockIfAdvertisement() else { return }
        await routePlayback(
            web: { await self.webSkip("previous") },
            local: { await self.performLocal { try await $0.previousTrack() } }
        )
    }

    private func webSkip(_ endpoint: String) async -> Bool {
        let deviceID = activeOrKnownDeviceID()
        let suffix = deviceID.map { "?device_id=\($0)" } ?? ""
        let ok = await sendPlaybackCommand(method: "POST", path: "/me/player/\(endpoint)\(suffix)", silentOnError: deviceID == nil)
        if ok { return true }
        if !premiumRequiredDetected, deviceID == nil, let resolved = await resolveTargetDeviceID() {
            return await sendPlaybackCommand(method: "POST", path: "/me/player/\(endpoint)?device_id=\(resolved)")
        }
        return false
    }

    func seekRelative(deltaMs: Int) async {
        guard let current = playback, current.durationMs > 0 else { return }
        guard !blockIfAdvertisement() else { return }
        let now = Date()
        let target = max(0, min(current.durationMs - 500, current.interpolatedProgressMs(at: now) + deltaMs))
        // Optimistic update so two quick L2/R2 presses immediately add up to ±20 s.
        var optimistic = current
        optimistic.progressMs = target
        optimistic.fetchedAt = now
        playback = optimistic
        await routePlayback(
            web: {
                let suffix = self.activeOrKnownDeviceID().map { "&device_id=\($0)" } ?? ""
                return await self.sendPlaybackCommand(method: "PUT", path: "/me/player/seek?position_ms=\(target)\(suffix)")
            },
            local: { await self.performLocal { try await $0.seek(toMs: target) } }
        )
    }

    func seek(toMs targetMs: Int) async {
        guard !blockIfAdvertisement() else { return }
        let clamped = max(0, targetMs)
        await routePlayback(
            web: { await self.sendPlaybackCommand(method: "PUT", path: "/me/player/seek?position_ms=\(clamped)") },
            local: { await self.performLocal { try await $0.seek(toMs: clamped) } }
        )
    }

    func toggleShuffle() async {
        let previous = playback?.shuffleState ?? false
        let next = !previous
        setOptimisticShuffle(next)
        let ok = await routePlayback(
            web: { await self.sendPlaybackCommand(method: "PUT", path: "/me/player/shuffle?state=\(next ? "true" : "false")") },
            local: { await self.performLocal { try await $0.setShuffling(next) } }
        )
        if !ok { setOptimisticShuffle(previous) }
    }

    private func setOptimisticShuffle(_ enabled: Bool) {
        guard var current = playback, current.shuffleState != enabled else { return }
        current.shuffleState = enabled
        playback = current
    }

    /// Spotify Connect cycles off → context → track. The desktop app only exposes on/off, so locally it toggles off ↔ context.
    func cycleRepeat() async {
        let previous = playback?.repeatState ?? .off
        let next: SpotifyRepeatMode = usesLocalPlayback ? (previous == .off ? .context : .off) : previous.next
        setOptimisticRepeat(next)
        let ok = await routePlayback(
            web: { await self.sendPlaybackCommand(method: "PUT", path: "/me/player/repeat?state=\(next.rawValue)") },
            local: { await self.performLocal { try await $0.setRepeating(next != .off) } }
        )
        if !ok { setOptimisticRepeat(previous) }
    }

    private func setOptimisticRepeat(_ mode: SpotifyRepeatMode) {
        guard var current = playback, current.repeatState != mode else { return }
        current.repeatState = mode
        playback = current
    }

    func addToQueue(_ track: SpotifyTrack) async -> Bool {
        guard supportsConnectFeatures else {
            errorMessage = tr(
                "Adding songs to the queue requires Spotify Premium.",
                "Añadir canciones a la cola requiere Spotify Premium."
            )
            return false
        }
        guard let encoded = track.uri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return false }
        guard let deviceID = await resolveTargetDeviceID() else {
            errorMessage = tr("No active Spotify Connect device to add this to the queue.", "No hay dispositivo Spotify Connect activo para añadir a la cola.")
            return false
        }
        let ok = await sendPlaybackCommand(method: "POST", path: "/me/player/queue?uri=\(encoded)&device_id=\(deviceID)")
        if ok {
            showTransientStatus(tr("Added to queue: \(track.name)", "Añadido a la cola: \(track.name)"))
        }
        return ok
    }

    func transferPlayback(to device: SpotifyDevice, play: Bool = true) async {
        guard supportsConnectFeatures else {
            errorMessage = tr(
                "Switching Spotify Connect devices requires Spotify Premium. On Spotify Free, music plays in the Spotify app on this Mac.",
                "Cambiar de dispositivo Spotify Connect requiere Spotify Premium. Con Spotify Free, la música suena en la app de Spotify de este Mac."
            )
            return
        }
        let payload: [String: Any] = ["device_ids": [device.id], "play": play]
        let ok = await sendPlaybackCommand(method: "PUT", path: "/me/player", jsonBody: payload)
        if ok {
            showTransientStatus(tr("Playing on \(device.displayName)", "Reproduciendo en \(device.displayName)"))
        }
    }

    private func showTransientStatus(_ message: String) {
        statusMessage = message
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.statusMessage == message {
                self?.statusMessage = nil
            }
        }
    }

    func toggleLikeCurrentTrack() async {
        guard isAuthenticated else {
            errorMessage = tr(
                "Link your Spotify account to save songs to Liked Songs.",
                "Vincula tu cuenta de Spotify para guardar canciones en Me gusta."
            )
            return
        }
        guard let track = playback?.track, !isAdvertisementPlaying,
              let encoded = track.uri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return
        }
        let currentlyLiked = isCurrentTrackLiked
        let method = currentlyLiked ? "DELETE" : "PUT"
        // Unified 2026 endpoint `/me/library?uris=...` (works for Free accounts too).
        isCurrentTrackLiked = !currentlyLiked
        if let (_, status) = try? await apiRequest(method: method, path: "/me/library?uris=\(encoded)"),
           (200...299).contains(status) {
            // Update the cached list locally instead of downloading 50 songs again.
            if currentlyLiked {
                likedTracks.removeAll { $0.uri == track.uri }
            } else if !likedTracks.contains(where: { $0.uri == track.uri }) {
                likedTracks.insert(track, at: 0)
            }
            saveLibraryCache()
        } else {
            isCurrentTrackLiked = currentlyLiked
            errorMessage = tr("Spotify didn't save that change. Try again.", "Spotify no guardó el cambio. Inténtalo de nuevo.")
        }
    }

    private func checkIfURILiked(_ uri: String) async -> Bool {
        guard let encoded = uri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let (data, status) = try? await apiRequest(path: "/me/library/contains?uris=\(encoded)"),
              (200...299).contains(status),
              let flags = try? JSONSerialization.jsonObject(with: data) as? [Bool],
              let first = flags.first else {
            return false
        }
        return first
    }

    @discardableResult
    private func sendPlaybackCommand(
        method: String,
        path: String,
        jsonBody: [String: Any]? = nil,
        silentOnError: Bool = false
    ) async -> Bool {
        if !silentOnError {
            errorMessage = nil
        }
        do {
            let bodyData = try jsonBody.map { try JSONSerialization.data(withJSONObject: $0) }
            let (data, status) = try await apiRequest(method: method, path: path, body: bodyData)
            if (200...299).contains(status) {
                errorMessage = nil
                try? await Task.sleep(for: .milliseconds(260))
                await refreshPlaybackState()
                return true
            }
            let details = Self.parseSpotifyErrorDetails(from: data)
            let reason = (details.reason ?? "").uppercased()
            let message = details.message ?? ""
            let loweredMsg = message.lowercased()

            // Detected even for silent attempts, so the caller can switch to the Spotify app on this Mac.
            if status == 403 && (reason == "PREMIUM_REQUIRED" || loweredMsg.contains("premium required")) {
                if !premiumRequiredDetected { premiumRequiredDetected = true }
                if !silentOnError { errorMessage = Self.premiumRequiredMessage }
                return false
            }
            guard !silentOnError else { return false }

            if status == 403 {
                if loweredMsg.contains("not registered") || loweredMsg.contains("developer dashboard") {
                    errorMessage = tr("Add your account under User Management in the Spotify Developer Dashboard.", "Añade tu cuenta en User Management dentro del Spotify Developer Dashboard.")
                } else if loweredMsg.contains("scope") {
                    errorMessage = tr("OAuth permissions are missing: sign out in Devices and reconnect Spotify.", "Faltan permisos OAuth: cierra sesión en Dispositivos y vuelve a conectar Spotify.")
                } else if loweredMsg.contains("restriction violated") {
                    errorMessage = tr("The current device rejected that command (403 · Restriction violated). Try another device or restart playback.", "El dispositivo actual rechazó ese comando (403 · Restriction violated). Prueba a elegir otro dispositivo o reiniciar reproducción.")
                } else {
                    let suffix = [reason.isEmpty ? nil : reason, message.isEmpty ? nil : message]
                        .compactMap { $0 }
                        .joined(separator: " · ")
                    errorMessage = suffix.isEmpty
                        ? tr("Spotify rejected the command (HTTP 403).", "Spotify rechazó el comando (HTTP 403).")
                        : tr("Spotify rejected the command (403): \(suffix)", "Spotify rechazó el comando (403): \(suffix)")
                }
            } else if status == 404 {
                errorMessage = tr("No active Spotify Connect device. Open Devices or start Spotifast.", "No hay ningún dispositivo Spotify Connect activo. Abre Dispositivos o inicia Spotifast.")
            } else if status == 429 {
                errorMessage = tr("Spotify is rate-limiting requests. Wait a few seconds and try again.", "Spotify está limitando las peticiones. Espera unos segundos y vuelve a intentarlo.")
            } else {
                errorMessage = message.isEmpty ? tr("Spotify error (HTTP \(status)).", "Error de Spotify (HTTP \(status)).") : message
            }
            return false
        } catch {
            if !silentOnError {
                errorMessage = error.localizedDescription
            }
            return false
        }
    }

    // MARK: - Synced Lyrics (LRCLIB · public open-source API, cached in memory)

    func loadLyricsIfNeeded(for track: SpotifyTrack?) {
        guard let track, !track.uri.hasPrefix("spotify:ad:") else {
            lyricsFetchTask?.cancel()
            currentLyrics = nil
            lyricsTrackID = nil
            isLoadingLyrics = false
            return
        }
        guard lyricsTrackID != track.id else { return }
        lyricsTrackID = track.id
        lyricsFetchTask?.cancel()

        if let cached = lyricsCache[track.id] {
            currentLyrics = cached
            isLoadingLyrics = false
            return
        }

        currentLyrics = nil
        isLoadingLyrics = true
        let primaryArtist = track.artistsText.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? track.artistsText
        let durationSec = max(1, Int((Double(track.durationMs) / 1000.0).rounded()))
        let trackID = track.id

        lyricsFetchTask = Task { @MainActor [weak self] in
            let fetched = await Self.fetchLRCLIBLyrics(
                trackName: track.name,
                artistName: primaryArtist,
                albumName: track.albumName,
                durationSeconds: durationSec
            )
            guard !Task.isCancelled, let self, self.lyricsTrackID == trackID else { return }
            self.lyricsCache[trackID] = fetched
            self.currentLyrics = fetched
            self.isLoadingLyrics = false
        }
    }

    private nonisolated static func fetchLRCLIBLyrics(
        trackName: String,
        artistName: String,
        albumName: String,
        durationSeconds: Int
    ) async -> SpotifyLyrics? {
        func requestJSON(_ url: URL) async -> Any? {
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            req.setValue("Slumber/1.0 (https://github.com/111wad/slumber)", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return nil
            }
            return try? JSONSerialization.jsonObject(with: data)
        }

        var getComps = URLComponents(string: "https://lrclib.net/api/get")
        getComps?.queryItems = [
            URLQueryItem(name: "track_name", value: trackName),
            URLQueryItem(name: "artist_name", value: artistName),
            URLQueryItem(name: "album_name", value: albumName),
            URLQueryItem(name: "duration", value: String(durationSeconds)),
        ]
        if let url = getComps?.url, let dict = await requestJSON(url) as? [String: Any],
           let parsed = parseLRCLIBDict(dict) {
            return parsed
        }

        // Flexible search fallback (clean title without "(feat. ...)" / "- Remastered")
        let cleanTitle = trackName
            .replacingOccurrences(of: #"\s*[\(\[].*?[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*-\s*(remaster|radio edit|live|version).*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var searchComps = URLComponents(string: "https://lrclib.net/api/search")
        searchComps?.queryItems = [
            URLQueryItem(name: "track_name", value: cleanTitle.isEmpty ? trackName : cleanTitle),
            URLQueryItem(name: "artist_name", value: artistName),
        ]
        if let url = searchComps?.url, let list = await requestJSON(url) as? [[String: Any]] {
            let candidates = list.compactMap(parseLRCLIBDict)
            return candidates.first(where: \.hasSynced) ?? candidates.first
        }
        return nil
    }

    private nonisolated static func parseLRCLIBDict(_ dict: [String: Any]) -> SpotifyLyrics? {
        if (dict["instrumental"] as? Bool) == true {
            return SpotifyLyrics(syncedLines: [], plainLines: [], isInstrumental: true)
        }
        let syncedRaw = dict["syncedLyrics"] as? String ?? ""
        let plainRaw = dict["plainLyrics"] as? String ?? ""
        let synced = parseLRC(syncedRaw)
        let plain = plainRaw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let result = SpotifyLyrics(syncedLines: synced, plainLines: plain, isInstrumental: false)
        return result.hasAnyText ? result : nil
    }

    private nonisolated static func parseLRC(_ raw: String) -> [SpotifyLyricLine] {
        guard !raw.isEmpty else { return [] }
        let pattern = #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var pairs: [(Int, String)] = []
        for line in raw.components(separatedBy: .newlines) {
            let ns = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            guard let lastEnd = matches.last.map({ $0.range.location + $0.range.length }) else { continue }
            let text = ns.substring(from: lastEnd).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            for match in matches {
                let min = Int(ns.substring(with: match.range(at: 1))) ?? 0
                let sec = Int(ns.substring(with: match.range(at: 2))) ?? 0
                var ms = 0
                if match.range(at: 3).location != NSNotFound {
                    let frac = ns.substring(with: match.range(at: 3))
                    if frac.count == 1 { ms = (Int(frac) ?? 0) * 100 }
                    else if frac.count == 2 { ms = (Int(frac) ?? 0) * 10 }
                    else { ms = Int(frac.prefix(3)) ?? 0 }
                }
                pairs.append(((min * 60 + sec) * 1000 + ms, text))
            }
        }
        pairs.sort { $0.0 < $1.0 }
        return pairs.enumerated().map { SpotifyLyricLine(id: $0.offset, timeMs: $0.element.0, text: $0.element.1) }
    }

    // MARK: - HTTP & JSON Helpers

    private func apiRequest(
        method: String = "GET",
        path: String,
        body: Data? = nil,
        retriedUnauthorized: Bool = false
    ) async throws -> (Data, Int) {
        let token = try await ensureValidAccessToken()
        guard let url = URL(string: Self.apiBase + path) else {
            throw NSError(domain: "SlumberSpotify", code: 0, userInfo: [NSLocalizedDescriptionKey: tr("Invalid URL.", "URL inválida.")])
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 18
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && !retriedUnauthorized {
            if let existing = tokens {
                tokens = StoredSpotifyTokens(accessToken: existing.accessToken, refreshToken: existing.refreshToken, expiresAt: .distantPast)
            }
            return try await apiRequest(method: method, path: path, body: body, retriedUnauthorized: true)
        }
        return (data, status)
    }

    private func formEncoded(_ params: [String: String]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let joined = params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(joined.utf8)
    }

    private static func generateRandomURLSafeString(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func pkceChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func parseSpotifyError(from data: Data) -> String? {
        parseSpotifyErrorDetails(from: data).message
    }

    private static func parseSpotifyErrorDetails(from data: Data) -> (message: String?, reason: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return (nil, nil) }
        if let err = root["error"] as? [String: Any] {
            return (err["message"] as? String, err["reason"] as? String)
        }
        if let desc = root["error_description"] as? String {
            return (desc, root["error"] as? String)
        }
        return (nil, nil)
    }

    private static func bestImageURL(from images: [[String: Any]]?) -> URL? {
        guard let images, !images.isEmpty else { return nil }
        let sorted = images.sorted {
            let w0 = ($0["width"] as? NSNumber)?.intValue ?? 0
            let w1 = ($1["width"] as? NSNumber)?.intValue ?? 0
            return w0 > w1
        }
        guard let urlStr = sorted.first?["url"] as? String else { return nil }
        return URL(string: urlStr)
    }

    /// Chooses a lightweight thumbnail (~160–320 px) for lists and blurred backgrounds (much faster on GPU/RAM).
    private static func thumbnailImageURL(from images: [[String: Any]]?) -> URL? {
        guard let images, !images.isEmpty else { return nil }
        let sortedAsc = images.sorted {
            let w0 = ($0["width"] as? NSNumber)?.intValue ?? 0
            let w1 = ($1["width"] as? NSNumber)?.intValue ?? 0
            return w0 < w1
        }
        let chosen = sortedAsc.first(where: { (($0["width"] as? NSNumber)?.intValue ?? 0) >= 160 }) ?? sortedAsc.last
        guard let urlStr = chosen?["url"] as? String else { return nil }
        return URL(string: urlStr)
    }

    private static func parseTrack(
        _ dict: [String: Any],
        fallbackAlbumName: String? = nil,
        fallbackAlbumURI: String? = nil,
        fallbackArtworkURL: URL? = nil,
        fallbackThumbnailURL: URL? = nil
    ) -> SpotifyTrack? {
        guard let id = dict["id"] as? String, !id.isEmpty,
              let uri = dict["uri"] as? String,
              let name = dict["name"] as? String else {
            return nil
        }
        let isLocal = (dict["is_local"] as? Bool) ?? false
        let isPlayableFlag = (dict["is_playable"] as? Bool) ?? true
        let isEpisode = uri.hasPrefix("spotify:episode:")
        let show = dict["show"] as? [String: Any]
        let artists = isEpisode
            ? ((show?["publisher"] as? String) ?? (show?["name"] as? String) ?? "")
            : (dict["artists"] as? [[String: Any]] ?? [])
                .compactMap { $0["name"] as? String }
                .joined(separator: ", ")
        let album = dict["album"] as? [String: Any]
        let albumName = isEpisode
            ? ((show?["name"] as? String) ?? fallbackAlbumName ?? "")
            : ((album?["name"] as? String) ?? fallbackAlbumName ?? "")
        let albumURI = (album?["uri"] as? String) ?? fallbackAlbumURI
        let images = (dict["images"] as? [[String: Any]])
            ?? (album?["images"] as? [[String: Any]])
            ?? (show?["images"] as? [[String: Any]])
        let artwork = bestImageURL(from: images) ?? fallbackArtworkURL
        let thumb = thumbnailImageURL(from: images) ?? fallbackThumbnailURL ?? artwork
        let durationMs = (dict["duration_ms"] as? NSNumber)?.intValue ?? 0
        let linkedOriginURI = (dict["linked_from"] as? [String: Any])?["uri"] as? String
        return SpotifyTrack(
            id: id,
            uri: uri,
            name: name,
            artistsText: artists.isEmpty ? tr("Unknown Artist", "Artista desconocido") : artists,
            albumName: albumName,
            albumURI: albumURI,
            artworkURL: artwork,
            thumbnailURL: thumb,
            durationMs: durationMs,
            isPlayable: !isLocal && isPlayableFlag && (uri.hasPrefix("spotify:track:") || isEpisode),
            collectionOffsetURI: linkedOriginURI ?? uri
        )
    }

    private static func parsePlaylist(_ dict: [String: Any]) -> SpotifyCollection? {
        guard let id = dict["id"] as? String, !id.isEmpty,
              let uri = dict["uri"] as? String,
              let name = dict["name"] as? String else {
            return nil
        }
        let owner = (dict["owner"] as? [String: Any])?["display_name"] as? String ?? "Spotify"
        let total = ((dict["items"] as? [String: Any])?["total"] as? NSNumber)?.intValue
            ?? ((dict["tracks"] as? [String: Any])?["total"] as? NSNumber)?.intValue
        let images = dict["images"] as? [[String: Any]]
        let artwork = bestImageURL(from: images)
        let thumb = thumbnailImageURL(from: images) ?? artwork
        return SpotifyCollection(id: id, uri: uri, name: name, detail: owner, trackCount: total, artworkURL: artwork, thumbnailURL: thumb, isAlbum: false)
    }

    private static func parseAlbum(_ dict: [String: Any]) -> SpotifyCollection? {
        guard let id = dict["id"] as? String, !id.isEmpty,
              let uri = dict["uri"] as? String,
              let name = dict["name"] as? String else {
            return nil
        }
        let artists = (dict["artists"] as? [[String: Any]] ?? [])
            .compactMap { $0["name"] as? String }
            .joined(separator: ", ")
        let images = dict["images"] as? [[String: Any]]
        let artwork = bestImageURL(from: images)
        let thumb = thumbnailImageURL(from: images) ?? artwork
        return SpotifyCollection(
            id: id,
            uri: uri,
            name: name,
            detail: artists,
            trackCount: nil,
            artworkURL: artwork,
            thumbnailURL: thumb,
            isAlbum: true
        )
    }

    private static func parseArtist(_ dict: [String: Any]) -> SpotifyArtist? {
        guard let id = dict["id"] as? String, !id.isEmpty,
              let uri = dict["uri"] as? String,
              let name = dict["name"] as? String else {
            return nil
        }
        let images = dict["images"] as? [[String: Any]] ?? []
        let image = bestImageURL(from: images)
        // Artist photos come as 640/320/160 px: the 320 px one stays sharp in the ~150 pt circles.
        let medium = images
            .sorted { (($0["width"] as? NSNumber)?.intValue ?? 0) < (($1["width"] as? NSNumber)?.intValue ?? 0) }
            .first { (($0["width"] as? NSNumber)?.intValue ?? 0) >= 300 }
            .flatMap { ($0["url"] as? String).flatMap(URL.init(string:)) }
        return SpotifyArtist(id: id, uri: uri, name: name, imageURL: image, thumbnailURL: medium ?? image)
    }
}
