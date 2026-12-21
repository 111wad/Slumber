import Foundation

/// Version labels shown in Settings (Slumber's at the top right, Spotify Console's in its own Settings tab).
///
/// - Slumber's version is `MARKETING_VERSION` (and the build number `CURRENT_PROJECT_VERSION`) in the Xcode project.
/// - The Spotify Console version is `spotifyConsoleVersion` below.
///
/// The `.githooks/pre-commit` hook raises the patch number of Slumber's version and the build number on every commit,
/// and the Spotify Console version on commits that change Spotify Console files. A version edited by hand in the
/// commit (e.g. `0.2.0` for a bigger update) is kept as is.
nonisolated enum SlumberVersion {
    /// Spotify Console module version. Keep it on one line: the pre-commit hook edits it in place.
    static let spotifyConsoleVersion = "1.6.0"

    /// `CFBundleShortVersionString`, e.g. `0.1.0`.
    static var marketing: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// `CFBundleVersion` (build number).
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// Versions below 1.0 are betas.
    static var isBeta: Bool {
        marketing.hasPrefix("0.")
    }
}
