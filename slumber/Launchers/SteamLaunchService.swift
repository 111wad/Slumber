import AppKit
import Foundation

/// Launches Steam through Launch Services so Slumber never starts Steam's private executable directly.
@MainActor
final class SteamLaunchService {
    enum LaunchError: LocalizedError {
        case invalidBigPictureURL
        case couldNotOpenBigPictureURL

        var errorDescription: String? {
            switch self {
            case .invalidBigPictureURL:
                "Steam's Big Picture URL is invalid."
            case .couldNotOpenBigPictureURL:
                "Steam opened, but macOS could not open Big Picture."
            }
        }
    }

    func launchBigPicture(at appURL: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.environment = [
            "HOME": NSHomeDirectory(),
            "PATH": ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin",
        ]

        // Launch Services opens the .app bundle as an independent application process.
        // No path to Steam.app/Contents/MacOS/steam_osx is ever executed by Slumber.
        try await NSWorkspace.shared.openApplication(at: appURL, configuration: configuration)

        guard let bigPictureURL = URL(string: "steam://open/bigpicture") else {
            throw LaunchError.invalidBigPictureURL
        }
        guard NSWorkspace.shared.open(bigPictureURL) else {
            throw LaunchError.couldNotOpenBigPictureURL
        }
    }
}
