import AppKit
import Foundation

/// Snapshot of the official Spotify desktop app read through its AppleScript dictionary.
nonisolated struct SpotifyLocalSnapshot: Sendable {
    let isPlaying: Bool
    let trackURI: String?
    let name: String
    let artist: String
    let album: String
    let durationMs: Int
    let positionMs: Int
    let artworkURL: URL?
    let shuffling: Bool
    let repeating: Bool
    let volume: Int?

    var isAdvertisement: Bool {
        trackURI?.hasPrefix("spotify:ad:") == true
    }
}

nonisolated enum SpotifyLocalPlayerError: Error, Sendable {
    case notInstalled
    case notRunning
    case notAuthorized
    case timedOut
    case scriptFailed(String)

    var localizedMessage: String {
        switch self {
        case .notInstalled:
            tr(
                "The official Spotify app isn't installed on this Mac.",
                "La app oficial de Spotify no está instalada en este Mac."
            )
        case .notRunning:
            tr("Spotify isn't running on this Mac.", "Spotify no está abierto en este Mac.")
        case .notAuthorized:
            tr(
                "Allow Slumber to control Spotify in System Settings → Privacy & Security → Automation.",
                "Permite que Slumber controle Spotify en Ajustes del Sistema → Privacidad y seguridad → Automatización."
            )
        case .timedOut:
            tr(
                "Spotify didn't answer in time. If macOS is asking for permission, allow Slumber to control Spotify.",
                "Spotify no respondió a tiempo. Si macOS está pidiendo permiso, permite que Slumber controle Spotify."
            )
        case .scriptFailed(let detail):
            tr("Spotify didn't respond (\(detail)).", "Spotify no respondió (\(detail)).")
        }
    }
}

/// Controls the official Spotify app on this Mac through Apple Events.
///
/// This path works for **Spotify Free and Premium** alike (the desktop app enforces the account limits itself),
/// so it is used when the Web API rejects playback commands with `PREMIUM_REQUIRED` or when the user
/// chooses the account-less local mode. It never launches Spotify implicitly: every call first checks that
/// the app is running, so polling cannot reopen Spotify after the user quits it.
nonisolated final class SpotifyLocalPlayer: @unchecked Sendable {
    static let bundleID = "com.spotify.client"
    static let localDeviceID = "slumber-local-spotify-app"

    /// Apple Events are serialized on one queue; NSAppleScript instances are not safe for concurrent use.
    private let queue = DispatchQueue(label: "com.alvarowadpersonalteam.slumber.spotify.applescript", qos: .userInitiated)
    private var compiledScripts: [String: NSAppleScript] = [:]

    var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) != nil
    }

    var isRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }

    // MARK: - State

    func fetchSnapshot() async throws -> SpotifyLocalSnapshot? {
        guard isRunning else { return nil }
        // `is running` never launches the app, so a snapshot taken right after the user quits Spotify cannot reopen it.
        let source = """
        if application id "\(Self.bundleID)" is not running then return {}
        with timeout of 4 seconds
            tell application id "\(Self.bundleID)"
                set ps to (player state as string)
                try
                    set t to current track
                    return {ps, (id of t), (name of t), (artist of t), (album of t), (duration of t), player position, (artwork url of t), shuffling, repeating, sound volume}
                on error
                    return {ps}
                end try
            end tell
        end timeout
        """
        let descriptor = try await run(source)
        return Self.parseSnapshot(descriptor)
    }

    private static func parseSnapshot(_ list: NSAppleEventDescriptor) -> SpotifyLocalSnapshot? {
        let count = list.numberOfItems
        guard count >= 1 else { return nil }
        let state = list.atIndex(1)?.stringValue?.lowercased() ?? "stopped"
        // Stopped, or no track loaded yet (fresh launch): report "nothing playing".
        guard count >= 11, state != "stopped" else { return nil }
        func string(_ index: Int) -> String { list.atIndex(index)?.stringValue ?? "" }
        func number(_ index: Int) -> Double {
            guard let item = list.atIndex(index) else { return 0 }
            if let coerced = item.coerce(toDescriptorType: typeIEEE64BitFloatingPoint) {
                return coerced.doubleValue
            }
            // Fallback for locales that render decimals with a comma.
            return Double((item.stringValue ?? "").replacingOccurrences(of: ",", with: ".")) ?? 0
        }
        func bool(_ index: Int) -> Bool { list.atIndex(index)?.booleanValue ?? false }

        let uri = string(2)
        let artwork = string(8)
        return SpotifyLocalSnapshot(
            isPlaying: state == "playing",
            trackURI: uri.isEmpty ? nil : uri,
            name: string(3),
            artist: string(4),
            album: string(5),
            durationMs: Int(number(6)),
            positionMs: Int(number(7) * 1000),
            artworkURL: artwork.isEmpty ? nil : URL(string: artwork),
            shuffling: bool(9),
            repeating: bool(10),
            volume: Int(number(11))
        )
    }

    // MARK: - Commands

    func playPause() async throws { try await command("playpause") }
    func play() async throws { try await command("play") }
    func pause() async throws { try await command("pause") }
    func nextTrack() async throws { try await command("next track") }
    func previousTrack() async throws { try await command("previous track") }

    func seek(toMs ms: Int) async throws {
        let seconds = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), Double(max(0, ms)) / 1000.0)
        try await command("set player position to \(seconds)")
    }

    func setShuffling(_ enabled: Bool) async throws {
        try await command("set shuffling to \(enabled ? "true" : "false")")
    }

    func setRepeating(_ enabled: Bool) async throws {
        try await command("set repeating to \(enabled ? "true" : "false")")
    }

    /// Plays a track/album/playlist URI, optionally inside a context (album, playlist, or the user's collection).
    func play(uri: String, inContext contextURI: String? = nil) async throws {
        let safeURI = Self.escape(uri)
        if let contextURI, !contextURI.isEmpty {
            try await command("play track \"\(safeURI)\" in context \"\(Self.escape(contextURI))\"")
        } else {
            try await command("play track \"\(safeURI)\"")
        }
    }

    // MARK: - Execution

    private func command(_ body: String) async throws {
        guard isInstalled else { throw SpotifyLocalPlayerError.notInstalled }
        guard isRunning else { throw SpotifyLocalPlayerError.notRunning }
        _ = try await run("""
        with timeout of 4 seconds
            tell application id "\(Self.bundleID)" to \(body)
        end timeout
        """)
    }

    private func run(_ source: String) async throws -> NSAppleEventDescriptor {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                let script: NSAppleScript
                if let cached = compiledScripts[source] {
                    script = cached
                } else if let created = NSAppleScript(source: source) {
                    // Only cache the fixed scripts (state/basic commands), not one-off URIs.
                    if !source.contains("spotify:") && !source.contains("player position to") {
                        compiledScripts[source] = created
                    }
                    script = created
                } else {
                    continuation.resume(throwing: SpotifyLocalPlayerError.scriptFailed("compile"))
                    return
                }

                var errorInfo: NSDictionary?
                let result = script.executeAndReturnError(&errorInfo)
                if let errorInfo {
                    let code = (errorInfo[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? 0
                    switch code {
                    case -1743, -1744:
                        continuation.resume(throwing: SpotifyLocalPlayerError.notAuthorized)
                    case -600, -609:
                        continuation.resume(throwing: SpotifyLocalPlayerError.notRunning)
                    case -1712:
                        continuation.resume(throwing: SpotifyLocalPlayerError.timedOut)
                    default:
                        let message = (errorInfo[NSAppleScript.errorMessage] as? String) ?? "AppleScript \(code)"
                        continuation.resume(throwing: SpotifyLocalPlayerError.scriptFailed(message))
                    }
                    return
                }
                continuation.resume(returning: result)
            }
        }
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "")
            .replacingOccurrences(of: "\"", with: "")
    }
}
