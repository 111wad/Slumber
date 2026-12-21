import Foundation

/// Version label shown at the top right of Settings: `MARKETING_VERSION` (and the build number
/// `CURRENT_PROJECT_VERSION`) in the Xcode project.
///
/// The `.githooks/pre-commit` hook raises the patch number and the build number on every commit. A version edited by
/// hand in the commit (e.g. `1.1.0` for a bigger update) is kept as is.
nonisolated enum SlumberVersion {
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
