import AppKit
import CryptoKit
import Foundation
import Network
import Observation
import Security

nonisolated struct SpotifyTrack: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let uri: String
    let name: String
    let artistsText: String
    let albumName: String
    let albumURI: String?
    let artworkURL: URL?
    let durationMs: Int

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

nonisolated struct SpotifyCollection: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let uri: String
    let name: String
    let subtitle: String
    let artworkURL: URL?
    let isAlbum: Bool
}

nonisolated struct SpotifyDevice: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
    let type: String
    let isActive: Bool
    let isRestricted: Bool
    let volumePercent: Int?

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
        default: "speaker.wave.2.fill"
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
        case .off: "Repetir: no"
        case .context: "Repetir: lista"
        case .track: "Repetir: canción"
        }
    }
}

nonisolated struct SpotifyPlaybackState: Equatable, Sendable {
    let isPlaying: Bool
    let track: SpotifyTrack?
    let progressMs: Int
    let durationMs: Int
    let shuffleState: Bool
    let repeatState: SpotifyRepeatMode
    let device: SpotifyDevice?
    let fetchedAt: Date

    func interpolatedProgressMs(at date: Date) -> Int {
        guard durationMs > 0 else { return 0 }
        guard isPlaying else { return min(durationMs, max(0, progressMs)) }
        let elapsed = Int(date.timeIntervalSince(fetchedAt) * 1000)
        return min(durationMs, max(0, progressMs + elapsed))
    }
}

nonisolated struct SpotifyUserProfile: Equatable, Sendable {
    let id: String
    let displayName: String
    let product: String
    let avatarURL: URL?

    var isPremium: Bool {
        product.lowercased() == "premium"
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

/// Servidor HTTP loopback mínimo en `127.0.0.1:43821` (cumple la política OAuth 2025/2026 de Spotify,
/// que prohíbe `localhost` y exige IP loopback + PKCE). Solo se enciende durante el inicio de sesión.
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
            throw NSError(domain: "SlumberSpotify", code: 1, userInfo: [NSLocalizedDescriptionKey: "Puerto loopback inválido."])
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
                    title: "Inicio de sesión cancelado",
                    body: "Spotify devolvió: \(oauthError). Puedes cerrar esta pestaña y volver a Slumber."
                )
                self.finish(.failure(NSError(
                    domain: "SlumberSpotify",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Spotify canceló la autorización (\(oauthError))."]
                )))
                return
            }

            guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
                self.sendHTML(
                    on: connection,
                    title: "Respuesta incompleta",
                    body: "No se recibió el código de autorización. Vuelve a intentarlo desde Slumber."
                )
                return
            }

            let state = items.first(where: { $0.name == "state" })?.value
            self.sendHTML(
                on: connection,
                title: "¡Conectado con Slumber!",
                body: "Tu cuenta de Spotify está vinculada. Puedes cerrar esta pestaña y volver a Slumber."
            )
            self.finish(.success((code: code, state: state)))
        }
    }

    private func sendHTML(on connection: NWConnection, title: String, body: String) {
        let html = """
        <!doctype html><html lang="es"><head><meta charset="utf-8"><title>\(title)</title>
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

/// Cliente oficial de Spotify Web API (OAuth 2.0 PKCE + Spotify Connect) actualizado a los endpoints 2026:
/// - Redirect URI loopback `http://127.0.0.1:43821/callback` (sin `localhost`).
/// - Tokens cifrados en el Llavero de macOS (`Security.framework`, nunca en JSON ni `UserDefaults`).
/// - `/playlists/{id}/items` (con respaldo a `/tracks`), `/search` con `limit=10`, `/me/library` y `/me/library/contains`.
/// - No modifica `Spotify.app` ni `Spotifast.app`; las usa como receptores Spotify Connect opcionales en segundo plano.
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

    var selectedCollection: SpotifyCollection?
    var selectedCollectionTracks: [SpotifyTrack] = []
    var selectedCollectionNote: String?

    var searchQuery: String = ""
    var searchTracks: [SpotifyTrack] = []
    var searchCollections: [SpotifyCollection] = []

    var playback: SpotifyPlaybackState?
    var devices: [SpotifyDevice] = []
    var isCurrentTrackLiked: Bool = false

    /// Arranca `Spotifast` o `Spotify` oculto en segundo plano cuando no hay ningún dispositivo Connect activo.
    @ObservationIgnored var onRequestWakeAudioReceiver: (() -> String?)?

    @ObservationIgnored private var tokens: StoredSpotifyTokens?
    @ObservationIgnored private var oauthServer: LoopbackOAuthServer?
    @ObservationIgnored private var oauthTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var pendingCodeVerifier: String?
    @ObservationIgnored private var pendingOAuthState: String?
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private var activeRefreshTask: Task<String, Error>?
    @ObservationIgnored private var lastCheckedLikedURI: String?

    init() {
        if let saved = SpotifyKeychainStore.load() {
            tokens = saved
            isAuthenticated = true
        }
    }

    func setClientID(_ raw: String) {
        clientID = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Polling lifecycle (0 % CPU/red fuera de la vista de Spotify)

    func setConsoleVisible(_ visible: Bool) {
        if visible && isAuthenticated {
            startPolling()
            Task { @MainActor in
                await refreshPlaybackState()
                if userProfile == nil {
                    await fetchCurrentUser()
                }
                if playlists.isEmpty && recentTracks.isEmpty && likedTracks.isEmpty {
                    await loadLibrary()
                }
            }
        } else {
            pollingTask?.cancel()
            pollingTask = nil
        }
    }

    private func startPolling() {
        guard pollingTask == nil else { return }
        pollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self, self.isAuthenticated else { break }
                await self.refreshPlaybackState()
            }
            self?.pollingTask = nil
        }
    }

    // MARK: - OAuth 2.0 PKCE Sign-In

    func startSignIn(withClientID rawClientID: String) {
        let trimmed = rawClientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "Introduce primero tu Client ID del Spotify Developer Dashboard."
            return
        }
        clientID = trimmed
        cancelSignIn()
        errorMessage = nil
        statusMessage = "Abre tu navegador para autorizar Slumber…"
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
            errorMessage = "No se pudo abrir el puerto local 127.0.0.1:\(Self.redirectPort): \(error.localizedDescription)"
            return
        }

        oauthTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(180))
            guard !Task.isCancelled, let self, self.isAuthenticating else { return }
            self.cancelSignIn()
            self.errorMessage = "Tiempo de espera agotado al iniciar sesión en Spotify."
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
        pollingTask?.cancel()
        pollingTask = nil
        SpotifyKeychainStore.clear()
        tokens = nil
        isAuthenticated = false
        userProfile = nil
        recentTracks = []
        playlists = []
        likedTracks = []
        albums = []
        selectedCollection = nil
        selectedCollectionTracks = []
        selectedCollectionNote = nil
        searchTracks = []
        searchCollections = []
        playback = nil
        devices = []
        isCurrentTrackLiked = false
        lastCheckedLikedURI = nil
        errorMessage = nil
        statusMessage = "Sesión de Spotify cerrada."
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
                errorMessage = "Error de verificación CSRF (state) en el callback de Spotify."
                return
            }
            pendingCodeVerifier = nil
            pendingOAuthState = nil
            statusMessage = "Intercambiando token de acceso…"

            do {
                let exchanged = try await exchangeAuthorizationCode(payload.code, verifier: verifier)
                tokens = exchanged
                SpotifyKeychainStore.save(exchanged)
                isAuthenticated = true
                isAuthenticating = false
                statusMessage = nil
                errorMessage = nil
                startPolling()
                await fetchCurrentUser()
                await loadLibrary()
                await refreshPlaybackState()
            } catch {
                isAuthenticating = false
                statusMessage = nil
                errorMessage = "Error al conectar con Spotify: \(error.localizedDescription)"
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
            throw NSError(domain: "SlumberSpotify", code: 401, userInfo: [NSLocalizedDescriptionKey: "Sesión expirada. Vuelve a conectar Spotify."])
        }
        guard !clientID.isEmpty else {
            throw NSError(domain: "SlumberSpotify", code: 400, userInfo: [NSLocalizedDescriptionKey: "Falta el Client ID de Spotify."])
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

        recentTracks = await recentTask
        playlists = await playlistsTask
        likedTracks = await likedTask
        albums = await albumsTask
    }

    private func fetchRecentTracks() async -> [SpotifyTrack] {
        guard let (data, status) = try? await apiRequest(path: "/me/player/recently-played?limit=20"),
              (200...299).contains(status),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return recentTracks
        }
        var seen: Set<String> = []
        var result: [SpotifyTrack] = []
        for entry in items {
            if let trackDict = entry["track"] as? [String: Any],
               let track = Self.parseTrack(trackDict),
               seen.insert(track.id).inserted {
                result.append(track)
            }
        }
        return result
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
        guard let (data, status) = try? await apiRequest(path: "/me/tracks?limit=40"),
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
                selectedCollectionNote = "No se pudieron cargar las pistas del álbum, pero puedes reproducirlo directamente."
                return
            }
            selectedCollectionTracks = items.compactMap { dict in
                Self.parseTrack(dict, fallbackAlbumName: collection.name, fallbackAlbumURI: collection.uri, fallbackArtworkURL: collection.artworkURL)
            }
            return
        }

        // Endpoint 2026 `/playlists/{id}/items` con respaldo al clásico `/tracks`.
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
                    selectedCollectionNote = "Esta playlist está vacía o solo contiene elementos no reproducibles aquí."
                }
                return
            }
        }

        selectedCollectionNote = "Spotify restringe ver el listado de algunas playlists editoriales en modo Personal, pero puedes reproducirla directamente arriba."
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

        // Límite máximo 10 en el tier Personal de Spotify Web API (actualización feb 2026).
        do {
            let (data, status) = try await apiRequest(path: "/search?q=\(encoded)&type=track,album,playlist&limit=10")
            guard (200...299).contains(status),
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                errorMessage = Self.parseSpotifyError(from: data) ?? "Error buscando en Spotify (HTTP \(status))."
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

    // MARK: - Playback & Spotify Connect

    func refreshPlaybackState() async {
        guard isAuthenticated else { return }
        async let devicesTask = fetchDevices()
        async let playerTask = fetchPlayback()

        devices = await devicesTask
        let updated = await playerTask
        playback = updated

        if let uri = updated?.track?.uri, uri != lastCheckedLikedURI {
            lastCheckedLikedURI = uri
            isCurrentTrackLiked = await checkIfURILiked(uri)
        } else if updated?.track == nil {
            lastCheckedLikedURI = nil
            isCurrentTrackLiked = false
        }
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
        guard let (data, status) = try? await apiRequest(path: "/me/player") else {
            return playback
        }
        if status == 204 || data.isEmpty {
            return nil
        }
        guard (200...299).contains(status),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return playback
        }
        let isPlaying = (root["is_playing"] as? Bool) ?? false
        let progressMs = (root["progress_ms"] as? NSNumber)?.intValue ?? 0
        let shuffle = (root["shuffle_state"] as? Bool) ?? false
        let repeatRaw = (root["repeat_state"] as? String) ?? "off"
        let repeatMode = SpotifyRepeatMode(rawValue: repeatRaw) ?? .off
        let track = (root["item"] as? [String: Any]).flatMap { Self.parseTrack($0) }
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

    private func resolveTargetDeviceID() async -> String? {
        devices = await fetchDevices()
        if let active = devices.first(where: { $0.isActive && !$0.isRestricted }) {
            return active.id
        }
        if let computer = devices.first(where: { $0.type.lowercased() == "computer" && !$0.isRestricted }) {
            return computer.id
        }
        if let any = devices.first(where: { !$0.isRestricted }) {
            return any.id
        }
        // Si no hay ningún dispositivo Connect disponible, arranca Spotifast o Spotify oculto en el Mac.
        return await wakeLocalReceiverAndWaitForDevice()
    }

    @discardableResult
    func wakeLocalReceiverAndWaitForDevice() async -> String? {
        guard let receiverName = onRequestWakeAudioReceiver?() else {
            return nil
        }
        isWakingReceiver = true
        statusMessage = "Iniciando \(receiverName) en segundo plano…"
        defer {
            isWakingReceiver = false
            statusMessage = nil
        }
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(500))
            devices = await fetchDevices()
            if let computer = devices.first(where: { !$0.isRestricted && ($0.isActive || $0.type.lowercased() == "computer") }) {
                return computer.id
            }
            if let any = devices.first(where: { !$0.isRestricted }) {
                return any.id
            }
        }
        return nil
    }

    func playTrack(_ track: SpotifyTrack, inContextURI contextURI: String? = nil) async {
        guard let deviceID = await resolveTargetDeviceID() else {
            errorMessage = "No se encontró ningún dispositivo Spotify Connect activo. Abre Spotifast, Spotify o la app en tu móvil."
            return
        }
        var payload: [String: Any] = [:]
        if let contextURI {
            payload["context_uri"] = contextURI
            payload["offset"] = ["uri": track.uri]
        } else {
            payload["uris"] = [track.uri]
        }
        await sendPlaybackCommand(method: "PUT", path: "/me/player/play?device_id=\(deviceID)", jsonBody: payload)
    }

    func playCollection(_ collection: SpotifyCollection, shuffle: Bool = false) async {
        guard let deviceID = await resolveTargetDeviceID() else {
            errorMessage = "No se encontró ningún dispositivo Spotify Connect activo. Abre Spotifast, Spotify o la app en tu móvil."
            return
        }
        if shuffle {
            _ = try? await apiRequest(method: "PUT", path: "/me/player/shuffle?state=true&device_id=\(deviceID)")
        }
        let payload: [String: Any] = ["context_uri": collection.uri]
        await sendPlaybackCommand(method: "PUT", path: "/me/player/play?device_id=\(deviceID)", jsonBody: payload)
    }

    func togglePlayPause() async {
        if playback?.isPlaying == true {
            await sendPlaybackCommand(method: "PUT", path: "/me/player/pause")
        } else {
            guard let deviceID = await resolveTargetDeviceID() else {
                errorMessage = "No hay dispositivo Spotify Connect activo. Revisa la pestaña Dispositivos."
                return
            }
            await sendPlaybackCommand(method: "PUT", path: "/me/player/play?device_id=\(deviceID)")
        }
    }

    func nextTrack() async {
        await sendPlaybackCommand(method: "POST", path: "/me/player/next")
    }

    func previousTrack() async {
        await sendPlaybackCommand(method: "POST", path: "/me/player/previous")
    }

    func seekRelative(deltaMs: Int) async {
        guard let current = playback, current.durationMs > 0 else { return }
        let target = max(0, min(current.durationMs - 500, current.interpolatedProgressMs(at: Date()) + deltaMs))
        await sendPlaybackCommand(method: "PUT", path: "/me/player/seek?position_ms=\(target)")
    }

    func seek(toMs targetMs: Int) async {
        let clamped = max(0, targetMs)
        await sendPlaybackCommand(method: "PUT", path: "/me/player/seek?position_ms=\(clamped)")
    }

    func toggleShuffle() async {
        let next = !(playback?.shuffleState ?? false)
        await sendPlaybackCommand(method: "PUT", path: "/me/player/shuffle?state=\(next ? "true" : "false")")
    }

    func cycleRepeat() async {
        let next = (playback?.repeatState ?? .off).next
        await sendPlaybackCommand(method: "PUT", path: "/me/player/repeat?state=\(next.rawValue)")
    }

    func addToQueue(_ track: SpotifyTrack) async -> Bool {
        guard let encoded = track.uri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return false }
        guard let deviceID = await resolveTargetDeviceID() else {
            errorMessage = "No hay dispositivo Spotify Connect activo para añadir a la cola."
            return false
        }
        let ok = await sendPlaybackCommand(method: "POST", path: "/me/player/queue?uri=\(encoded)&device_id=\(deviceID)")
        if ok {
            statusMessage = "Añadido a la cola: \(track.name)"
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if self?.statusMessage?.hasPrefix("Añadido a la cola") == true {
                    self?.statusMessage = nil
                }
            }
        }
        return ok
    }

    func transferPlayback(to device: SpotifyDevice, play: Bool = true) async {
        let payload: [String: Any] = ["device_ids": [device.id], "play": play]
        let ok = await sendPlaybackCommand(method: "PUT", path: "/me/player", jsonBody: payload)
        if ok {
            statusMessage = "Reproduciendo en \(device.name)"
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if self?.statusMessage == "Reproduciendo en \(device.name)" {
                    self?.statusMessage = nil
                }
            }
        }
    }

    func toggleLikeCurrentTrack() async {
        guard let uri = playback?.track?.uri,
              let encoded = uri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return
        }
        let currentlyLiked = isCurrentTrackLiked
        let method = currentlyLiked ? "DELETE" : "PUT"
        // Endpoint unificado 2026 `/me/library?uris=...`
        if let (_, status) = try? await apiRequest(method: method, path: "/me/library?uris=\(encoded)"),
           (200...299).contains(status) {
            isCurrentTrackLiked = !currentlyLiked
            likedTracks = await fetchLikedTracks()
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
    private func sendPlaybackCommand(method: String, path: String, jsonBody: [String: Any]? = nil) async -> Bool {
        errorMessage = nil
        do {
            let bodyData = try jsonBody.map { try JSONSerialization.data(withJSONObject: $0) }
            let (data, status) = try await apiRequest(method: method, path: path, body: bodyData)
            if (200...299).contains(status) {
                try? await Task.sleep(for: .milliseconds(320))
                await refreshPlaybackState()
                return true
            }
            if status == 403 {
                errorMessage = "El control de reproducción de Spotify requiere Spotify Premium."
            } else if status == 404 {
                errorMessage = "No hay ningún dispositivo Spotify Connect activo. Abre Dispositivos o inicia Spotifast."
            } else {
                errorMessage = Self.parseSpotifyError(from: data) ?? "Error de Spotify (HTTP \(status))."
            }
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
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
            throw NSError(domain: "SlumberSpotify", code: 0, userInfo: [NSLocalizedDescriptionKey: "URL inválida."])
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
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let err = root["error"] as? [String: Any], let msg = err["message"] as? String {
            return msg
        }
        if let desc = root["error_description"] as? String {
            return desc
        }
        return nil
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

    private static func parseTrack(
        _ dict: [String: Any],
        fallbackAlbumName: String? = nil,
        fallbackAlbumURI: String? = nil,
        fallbackArtworkURL: URL? = nil
    ) -> SpotifyTrack? {
        guard let id = dict["id"] as? String, !id.isEmpty,
              let uri = dict["uri"] as? String,
              let name = dict["name"] as? String else {
            return nil
        }
        let artists = (dict["artists"] as? [[String: Any]] ?? [])
            .compactMap { $0["name"] as? String }
            .joined(separator: ", ")
        let album = dict["album"] as? [String: Any]
        let albumName = (album?["name"] as? String) ?? fallbackAlbumName ?? ""
        let albumURI = (album?["uri"] as? String) ?? fallbackAlbumURI
        let artwork = bestImageURL(from: album?["images"] as? [[String: Any]]) ?? fallbackArtworkURL
        let durationMs = (dict["duration_ms"] as? NSNumber)?.intValue ?? 0
        return SpotifyTrack(
            id: id,
            uri: uri,
            name: name,
            artistsText: artists.isEmpty ? "Artista desconocido" : artists,
            albumName: albumName,
            albumURI: albumURI,
            artworkURL: artwork,
            durationMs: durationMs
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
        let subtitle = total.map { "\(owner) · \($0) pistas" } ?? owner
        let artwork = bestImageURL(from: dict["images"] as? [[String: Any]])
        return SpotifyCollection(id: id, uri: uri, name: name, subtitle: subtitle, artworkURL: artwork, isAlbum: false)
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
        let artwork = bestImageURL(from: dict["images"] as? [[String: Any]])
        return SpotifyCollection(
            id: id,
            uri: uri,
            name: name,
            subtitle: artists.isEmpty ? "Álbum" : artists,
            artworkURL: artwork,
            isAlbum: true
        )
    }
}
