import AppKit
import Foundation
import Observation

/// What the Quick Menu's music widget shows: the official Spotify app on this Mac, read and controlled through
/// Apple Events. It never launches Spotify. Music playing in Spotifast or on another device is not visible here;
/// Spontrol itself is the full player.
@MainActor
@Observable
final class NowPlayingService {
    private(set) var snapshot: SpotifyLocalSnapshot?
    private(set) var snapshotDate = Date()
    var errorMessage: String?

    @ObservationIgnored private let player = SpotifyLocalPlayer()

    var isAvailable: Bool { player.isRunning }

    var progressMs: Int { progressMs(at: Date()) }

    func progressMs(at date: Date) -> Int {
        guard let snapshot else { return 0 }
        let elapsed = snapshot.isPlaying ? Int(date.timeIntervalSince(snapshotDate) * 1000) : 0
        return min(snapshot.durationMs, max(0, snapshot.positionMs + elapsed))
    }

    func refresh() async {
        do {
            snapshot = try await player.fetchSnapshot()
            snapshotDate = Date()
            errorMessage = nil
        } catch {
            snapshot = nil
            errorMessage = (error as? SpotifyLocalPlayerError)?.localizedMessage
        }
    }

    func playPause() async { await perform { try await $0.playPause() } }
    func nextTrack() async { await perform { try await $0.nextTrack() } }
    func previousTrack() async { await perform { try await $0.previousTrack() } }

    func seek(byMs delta: Int) async {
        let target = max(0, progressMs + delta)
        await perform { try await $0.seek(toMs: target) }
    }

    private func perform(_ command: (SpotifyLocalPlayer) async throws -> Void) async {
        do {
            try await command(player)
            // Spotify needs a moment before it reports the new state.
            try? await Task.sleep(for: .milliseconds(180))
            await refresh()
        } catch {
            errorMessage = (error as? SpotifyLocalPlayerError)?.localizedMessage
        }
    }
}
