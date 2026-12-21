import AppKit
import Foundation
import Observation

enum ExternalAppTarget: String, Sendable, Equatable {
    case steamBigPicture
    case plex
    case infuse

    var candidateBundleIdentifiers: [String] {
        switch self {
        case .steamBigPicture:
            ["com.valvesoftware.steam"]
        case .plex:
// Strictly Plex HTPC (tv.plex.htpc). Never confuse it with Plex desktop or Plex Media Server.
            ["tv.plex.htpc"]
        case .infuse:
            ["com.firecore.infuse"]
        }
    }

    var displayName: String {
        switch self {
        case .steamBigPicture:
            "Steam Big Picture"
        case .plex:
            "Plex HTPC"
        case .infuse:
            "Infuse"
        }
    }

    var defaultAppBundleName: String {
        switch self {
        case .steamBigPicture: "Steam.app"
        case .plex: "Plex HTPC.app"
        case .infuse: "Infuse.app"
        }
    }

/// Steam Big Picture enters strict passthrough so it never interferes with Steam Input or games.
    var usesStrictPassthrough: Bool {
        self == .steamBigPicture
    }
}

enum LaunchOutcome: Sendable, Equatable {
    case launched(message: String)
    case notInstalled(message: String)
    case failed(message: String)
}

@MainActor
@Observable
final class AppLauncherService {
    nonisolated static let plexHTPCBundleID = "tv.plex.htpc"
    nonisolated static let plexDesktopBundleID = "tv.plex.desktop"
    nonisolated static let plexServerBundleID = "com.plexapp.plexmediaserver"
    nonisolated static let braveBundleID = "com.brave.Browser"
    nonisolated static let vacuumTubeBundleID = "rocks.shy.VacuumTube"
    nonisolated static let vacuumTubeAppPath = "/Applications/VacuumTube.app"
    nonisolated static let spotifastBundleID = "rocks.spotifast.Spotifast"
    nonisolated static let spotifyBundleID = "com.spotify.client"
/// Qt overrides that can alter the DPI received by Plex HTPC.
/// When opening Plex, let Qt/macOS use the display's native scaling.
    private static let qtDisplayScalingEnvironmentVariables: Set<String> = [
        "QT_SCALE_FACTOR",
        "QT_SCREEN_SCALE_FACTORS",
        "QT_FONT_DPI",
        "QT_USE_PHYSICAL_DPI",
        "QT_ENABLE_HIGHDPI_SCALING",
        "QT_DEVICE_PIXEL_RATIO",
        "QT_AUTO_SCREEN_SCALE_FACTOR",
        "QT_SCALE_FACTOR_ROUNDING_POLICY",
    ]

    /// Quickly checks whether a path under `/Volumes/<Disk>` belongs to a volume that is actually mounted.
    nonisolated static func isExternalDirectoryAccessible(_ path: String?) -> Bool {
        guard let path, !path.isEmpty else { return false }
        let normalized = (path as NSString).standardizingPath
        guard normalized.hasPrefix("/Volumes/") else { return true }
        let parts = normalized.split(separator: "/")
        guard parts.count >= 2 else { return false }
        let mountURL = URL(fileURLWithPath: "/Volumes/\(parts[1])", isDirectory: true)
        return (try? mountURL.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true
    }

    nonisolated static func resolvedVacuumTubeAppURL(customInstallDirectory: String? = nil) -> URL? {
        if let customDir = customInstallDirectory, isExternalDirectoryAccessible(customDir) {
            let customURL = URL(fileURLWithPath: customDir).appendingPathComponent("VacuumTube.app")
            if FileManager.default.fileExists(atPath: customURL.path) {
                return customURL
            }
        }
        if FileManager.default.fileExists(atPath: vacuumTubeAppPath) {
            return URL(fileURLWithPath: vacuumTubeAppPath)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: vacuumTubeBundleID),
           !url.path.contains("/.Trash/") {
            return url
        }
        return nil
    }

    nonisolated static func resolvedAppURL(
        bundleIDs: [String],
        appBundleName: String?,
        customInstallDirectory: String?
    ) -> URL? {
        if let appBundleName {
            if let customDir = customInstallDirectory, isExternalDirectoryAccessible(customDir) {
                let customURL = URL(fileURLWithPath: customDir).appendingPathComponent(appBundleName)
                if FileManager.default.fileExists(atPath: customURL.path) {
                    return customURL
                }
            }
            let standardURL = URL(fileURLWithPath: "/Applications").appendingPathComponent(appBundleName)
            if FileManager.default.fileExists(atPath: standardURL.path) {
                return standardURL
            }
        }
        for bundleID in bundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
               !url.path.contains("/.Trash/") {
                return url
            }
        }
        return nil
    }

    static var vacuumTubeConfigURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("VacuumTube/config.json")
    }

    var activeExternalApp: ExternalAppTarget?
    var activeExternalBundleID: String?
    var isStrictPassthroughActive: Bool = false
    var isControlledMediaAppFrontmost: Bool = false
    var isRescueCursorAppFrontmost: Bool = false
    var isVacuumTubeRunning: Bool = false
    var isVacuumTubeManagedActive: Bool = false
    var isVacuumTubeRestartNeeded: Bool = false
    var vacuumTubeNativeControllerEnabledOnDisk: Bool?
    var installedTargets: Set<ExternalAppTarget> = []
    var isPlexHTPCInstalled: Bool = false
    var isPlexServerInstalled: Bool = false
    var isBraveInstalled: Bool = false
    var isVacuumTubeInstalled: Bool = false
    var isSpotifastInstalled: Bool = false
    var isSpotifyOfficialInstalled: Bool = false
    var resolvedPlexDisplayName: String = "Plex HTPC"
    var customInstallDirectoryPath: String?

    /// Cache of real icons (.icns) extracted from /Applications for Hub cards.
    var appIcons: [ExternalAppTarget: NSImage] = [:]
    var customAppIcons: [String: NSImage] = [:]
    /// Real icons of Spotify and Spotifast, for Spontrol's Hub tile (`nil` when not installed).
    var spotifyAppIcon: NSImage?
    var spotifastAppIcon: NSImage?

    /// Notification when passthrough state changes so GamepadManager can disable/enable global shortcuts.
    @ObservationIgnored var onPassthroughChange: ((Bool) -> Void)?

    /// Pauses listening before opening an external app and resumes when that app becomes active.
    @ObservationIgnored var onControllerInputSuspensionChange: ((Bool) -> Void)?

    /// Notification when the controlled foreground app changes (Infuse or Plex HTPC).
    @ObservationIgnored var onControlledMediaAppChange: ((Bool) -> Void)?

    /// Fired after opening an external app: moves its window to the Hub's screen and, when `fullScreen` is set,
    /// puts it in native full screen there.
    @ObservationIgnored var onPrepareExternalWindow: ((_ bundleID: String, _ fullScreen: Bool) -> Void)?

    /// Notification when Slumber regains actual focus so the view and controller can reactivate without a click.
    @ObservationIgnored var onFocusRestored: (() -> Void)?

    /// Fired shortly after a Steam session ends so the controller layer can fully reinitialize
    /// (Steam Input may still hold the HID device when focus returns to Slumber).
    @ObservationIgnored var onSteamSessionEnded: (() -> Void)?
    @ObservationIgnored private var steamRecoveryTask: Task<Void, Never>?

    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var lastLaunchedExternalBundleID: String?
    @ObservationIgnored private var focusRestoreTask: Task<Void, Never>?
    @ObservationIgnored private var controllerHandoffResumeTask: Task<Void, Never>?
    @ObservationIgnored private var isControllerHandoffPending = false
    @ObservationIgnored private var vacuumTubeBootNativeControllerEnabled: Bool?
    @ObservationIgnored private var isAccessibilityGrantedForVT: Bool = false
    @ObservationIgnored private var isSteamSessionActive = false
    @ObservationIgnored private let steamLaunchService = SteamLaunchService()

    init() {
        refreshInstalledApps()
        setupWorkspaceObservers()
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.valvesoftware.steam" {
            isSteamSessionActive = true
            updateActiveSession(.steamBigPicture)
        }
    }

    func refreshInstalledApps() {
        var found: Set<ExternalAppTarget> = []
        var loadedIcons: [ExternalAppTarget: NSImage] = [:]

        for target in [ExternalAppTarget.steamBigPicture, .plex, .infuse] {
            if let url = applicationURL(for: target) {
                found.insert(target)
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 256, height: 256)
                loadedIcons[target] = icon
            }
        }

        installedTargets = found
        appIcons = loadedIcons

        isPlexHTPCInstalled = Self.resolvedAppURL(
            bundleIDs: [Self.plexHTPCBundleID],
            appBundleName: "Plex HTPC.app",
            customInstallDirectory: customInstallDirectoryPath
        ) != nil
        isPlexServerInstalled = Self.resolvedAppURL(
            bundleIDs: [Self.plexServerBundleID],
            appBundleName: "Plex Media Server.app",
            customInstallDirectory: customInstallDirectoryPath
        ) != nil
        isBraveInstalled = Self.resolvedAppURL(
            bundleIDs: [Self.braveBundleID],
            appBundleName: "Brave Browser.app",
            customInstallDirectory: customInstallDirectoryPath
        ) != nil
        isVacuumTubeInstalled = Self.resolvedVacuumTubeAppURL(customInstallDirectory: customInstallDirectoryPath) != nil
        let spotifastURL = Self.resolvedAppURL(
            bundleIDs: [Self.spotifastBundleID],
            appBundleName: "Spotifast.app",
            customInstallDirectory: customInstallDirectoryPath
        )
        isSpotifastInstalled = spotifastURL != nil
        spotifastAppIcon = spotifastURL.map { Self.hubIcon(forAppAt: $0) }
        let spotifyURL = Self.resolvedAppURL(
            bundleIDs: [Self.spotifyBundleID],
            appBundleName: "Spotify.app",
            customInstallDirectory: customInstallDirectoryPath
        )
        isSpotifyOfficialInstalled = spotifyURL != nil
        spotifyAppIcon = spotifyURL.map { Self.hubIcon(forAppAt: $0) }
        resolvedPlexDisplayName = "Plex HTPC"
    }

    private static func hubIcon(forAppAt url: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 256, height: 256)
        return icon
    }

    /// Icon choices for Spontrol's Hub tile that can be shown on this Mac.
    var availableSpontrolHubIcons: [SpontrolHubIcon] {
        SpontrolHubIcon.available(spotifyInstalled: isSpotifyOfficialInstalled, spotifastInstalled: isSpotifastInstalled)
    }

    /// Image for Spontrol's Hub tile, or `nil` for Spontrol's own mark (also when the chosen app is not installed).
    func spontrolHubIconImage(for choice: SpontrolHubIcon) -> NSImage? {
        switch choice {
        case .spontrol: nil
        case .spotify: spotifyAppIcon
        case .spotifast: spotifastAppIcon
        }
    }

    func isInstalled(_ target: ExternalAppTarget) -> Bool {
        installedTargets.contains(target)
    }

    func icon(for target: ExternalAppTarget) -> NSImage? {
        appIcons[target]
    }

    func icon(forAppPath path: String) -> NSImage? {
        if let cached = customAppIcons[path] {
            return cached
        }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 256, height: 256)
        customAppIcons[path] = icon
        return icon
    }

    func icon(forBundleIDs bundleIDs: [String], appBundleName: String) -> NSImage? {
        guard let url = Self.resolvedAppURL(
            bundleIDs: bundleIDs,
            appBundleName: appBundleName,
            customInstallDirectory: customInstallDirectoryPath
        ) else {
            return nil
        }
        return icon(forAppPath: url.path)
    }

    func vacuumTubeIcon() -> NSImage? {
        guard let url = Self.resolvedVacuumTubeAppURL(customInstallDirectory: customInstallDirectoryPath) else {
            return nil
        }
        return icon(forAppPath: url.path)
    }

    func launchCustomApp(_ customApp: CustomHubApp, forceFullScreen: Bool = true) -> LaunchOutcome {
        guard FileManager.default.fileExists(atPath: customApp.appPath) else {
            return .notInstalled(
                message: tr(
                    "\(customApp.name) no longer exists at \(customApp.appPath).",
                    "\(customApp.name) ya no existe en \(customApp.appPath)."
                )
            )
        }
        guard runCleanOpen(arguments: ["-a", customApp.appPath]) else {
            return .failed(message: tr("Could not open \(customApp.name).", "No se pudo abrir \(customApp.name)."))
        }

        focusRestoreTask?.cancel()
        lastLaunchedExternalBundleID = customApp.bundleIdentifier
        activeExternalBundleID = customApp.bundleIdentifier
        if let bundleID = customApp.bundleIdentifier {
            onPrepareExternalWindow?(bundleID, forceFullScreen)
        }
        return .launched(
            message: tr(
                "Opening \(customApp.name) · Press \(buttonName(.home)) to return",
                "Abriendo \(customApp.name) · Pulsa \(buttonName(.home)) para volver"
            )
        )
    }

    /// Starts Spotifast or Spotify in the background as a Spotify Connect receiver
    /// without stealing focus from Slumber or modifying any external app.
    /// Note: Spotifast (eframe/egui) launches with `-g` without `-j` so its loop/librespot initializes
    /// in the background instead of remaining frozen while hidden.
    @discardableResult
    func launchSpotifyAudioReceiverInBackground(
        preference: SpotifyAudioReceiverPreference?,
        skipSpotifast: Bool = false
    ) -> String? {
        launchSpotifyAudioReceiverInfo(preference: preference, skipSpotifast: skipSpotifast)?.name
    }

    func launchSpotifyAudioReceiverInfo(
        preference: SpotifyAudioReceiverPreference?,
        skipSpotifast: Bool = false
    ) -> (name: String, wasAlreadyRunning: Bool)? {
        let chosen: SpotifyAudioReceiverPreference? = if let preference {
            preference == .connectOnly ? nil : preference
        } else if !skipSpotifast && isSpotifastInstalled {
            .spotifast
        } else if isSpotifyOfficialInstalled {
            .spotify
        } else {
            nil
        }

        guard let chosen else { return nil }
        let (bundleID, appName, label): (String, String, String) = switch chosen {
        case .spotifast: (Self.spotifastBundleID, "Spotifast.app", "Spotifast")
        case .spotify: (Self.spotifyBundleID, "Spotify.app", "Spotify")
        case .connectOnly: ("", "", "")
        }
        guard !bundleID.isEmpty else { return nil }

        if !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
            return (label, true)
        }
        guard let appURL = Self.resolvedAppURL(
            bundleIDs: [bundleID],
            appBundleName: appName,
            customInstallDirectory: customInstallDirectoryPath
        ) else {
            return nil
        }
        let args = chosen == .spotifast ? ["-g", "-a", appURL.path] : ["-g", "-j", "-a", appURL.path]
        return runCleanOpen(arguments: args) ? (label, false) : nil
    }

    func launchSpotifyExternalApp(preference: SpotifyAudioReceiverPreference, forceFullScreen: Bool = true) -> LaunchOutcome {
        let (bundleID, appName, label): (String, String, String) = switch preference {
        case .spotifast: (Self.spotifastBundleID, "Spotifast.app", "Spotifast")
        case .spotify: (Self.spotifyBundleID, "Spotify.app", "Spotify")
        case .connectOnly: ("", "", "Spotify")
        }
        guard let appURL = Self.resolvedAppURL(
            bundleIDs: [bundleID],
            appBundleName: appName,
            customInstallDirectory: customInstallDirectoryPath
        ) else {
            return .notInstalled(message: tr("\(label) is not installed.", "\(label) no está instalado."))
        }
        guard runCleanOpen(arguments: ["-a", appURL.path]) else {
            return .failed(message: tr("Could not open \(label).", "No se pudo abrir \(label)."))
        }
        focusRestoreTask?.cancel()
        lastLaunchedExternalBundleID = bundleID
        activeExternalBundleID = bundleID
        onPrepareExternalWindow?(bundleID, forceFullScreen)
        return .launched(
            message: tr(
                "Opening \(label) · Press \(buttonName(.home)) to return",
                "Abriendo \(label) · Pulsa \(buttonName(.home)) para volver"
            )
        )
    }

    /// YouTube engine 2: Brave in borderless app mode + Brave Shields AdBlock + an isolated Slumber profile.
    func launchBraveYouTubeTV(forceFullScreen: Bool = true) -> LaunchOutcome {
        guard let braveURL = Self.resolvedAppURL(
            bundleIDs: [Self.braveBundleID],
            appBundleName: "Brave Browser.app",
            customInstallDirectory: customInstallDirectoryPath
        ) else {
            return .notInstalled(message: tr("Brave Browser is not installed.", "Brave Browser no está instalado."))
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let profileDir = appSupport.appendingPathComponent("Slumber/BraveYouTubeTV", isDirectory: true)
        try? FileManager.default.createDirectory(at: profileDir, withIntermediateDirectories: true)

        // Chromium places the window (and its full screen) on the screen holding `--window-position`,
        // given in global top-left coordinates.
        let screenArea = SlumberScreens.toGlobalTopLeft(SlumberScreens.hubScreen().visibleFrame)
        let windowSize = CGSize(width: min(1280, screenArea.width), height: min(720, screenArea.height))
        let windowOrigin = CGPoint(
            x: screenArea.midX - windowSize.width / 2,
            y: screenArea.midY - windowSize.height / 2
        )

        let args = [
            "-na", braveURL.path,
            "--args",
            "--user-data-dir=\(profileDir.path)",
            "--user-agent=Mozilla/5.0 (PS4; Leanback Shell) Cobalt/26.lts.0-qa; compatible;",
            "--app=https://www.youtube.com/tv",
            "--window-position=\(Int(windowOrigin.x)),\(Int(windowOrigin.y))",
            "--window-size=\(Int(windowSize.width)),\(Int(windowSize.height))",
            "--start-fullscreen",
            "--no-first-run",
        ]

        guard runCleanOpen(arguments: args) else {
            return .failed(message: tr("Could not open Brave in YouTube TV mode.", "No se pudo abrir Brave en modo YouTube TV."))
        }

        focusRestoreTask?.cancel()
        lastLaunchedExternalBundleID = Self.braveBundleID
        onPrepareExternalWindow?(Self.braveBundleID, forceFullScreen)
        return .launched(
            message: tr(
                "Opening YouTube TV in Brave (AdBlock Shields) · \(buttonName(.home)) to return",
                "Abriendo YouTube TV en Brave (AdBlock Shields) · \(buttonName(.home)) para volver"
            )
        )
    }

    /// YouTube engine 3: VacuumTube (Electron + AdBlock + SponsorBlock + DeArrow).
    /// Automatically integrates Slumber-managed controller input when Accessibility permission is available:
    /// disables `controller_support` in `config.json` (without touching `app.asar`) and, if VacuumTube was already
    /// running with its internal controller active, restarts it cleanly once.
    func launchVacuumTube(
        forceFullScreen: Bool = true,
        accessibilityGranted: Bool = false
    ) async -> LaunchOutcome {
        guard let appURL = Self.resolvedVacuumTubeAppURL(customInstallDirectory: customInstallDirectoryPath) else {
            return .notInstalled(
                message: tr(
                    "VacuumTube is not installed. Install it from the Package Manager.",
                    "VacuumTube no está instalado. Instálalo desde el Gestor de Paquetes."
                )
            )
        }

        isAccessibilityGrantedForVT = accessibilityGranted
        let hasExistingConfig = FileManager.default.fileExists(atPath: Self.vacuumTubeConfigURL.path)
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: Self.vacuumTubeBundleID)
        let alreadyRunning = !runningApps.isEmpty
        var restarted = false

        if accessibilityGranted {
            if !alreadyRunning {
                if hasExistingConfig {
                    _ = syncVacuumTubeConfigForSlumber()
                    vacuumTubeBootNativeControllerEnabled = false
                }
            } else {
                refreshVacuumTubeStatus(accessibilityGranted: accessibilityGranted)
                if isVacuumTubeRestartNeeded {
                    // One transparent restart to apply `controller_support: false` without user intervention.
                    if lastLaunchedExternalBundleID == Self.vacuumTubeBundleID {
                        lastLaunchedExternalBundleID = nil
                    }
                    for app in runningApps {
                        app.terminate()
                    }
                    for _ in 0..<50 {
                        if runningApps.allSatisfy(\.isTerminated) { break }
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                    try? await Task.sleep(for: .milliseconds(120))
                    _ = syncVacuumTubeConfigForSlumber()
                    vacuumTubeBootNativeControllerEnabled = false
                    restarted = true
                }
            }
        }

        guard runCleanOpen(arguments: ["-a", appURL.path]) else {
            return .failed(message: tr("Could not open VacuumTube.", "No se pudo abrir VacuumTube."))
        }

        // On a clean install where `config.json` did not exist yet, let Electron first create
        // its complete default configuration (avoiding a gray screen on first launch), then
        // patch `controller_support: false` and restart cleanly once.
        if accessibilityGranted && !alreadyRunning && !hasExistingConfig {
            for _ in 0..<24 {
                try? await Task.sleep(for: .milliseconds(125))
                if FileManager.default.fileExists(atPath: Self.vacuumTubeConfigURL.path) {
                    break
                }
            }
            if FileManager.default.fileExists(atPath: Self.vacuumTubeConfigURL.path),
               syncVacuumTubeConfigForSlumber() {
                try? await Task.sleep(for: .milliseconds(350))
                let booted = NSRunningApplication.runningApplications(withBundleIdentifier: Self.vacuumTubeBundleID)
                for app in booted {
                    app.terminate()
                }
                for _ in 0..<40 {
                    if booted.allSatisfy(\.isTerminated) { break }
                    try? await Task.sleep(for: .milliseconds(50))
                }
                try? await Task.sleep(for: .milliseconds(120))
                _ = runCleanOpen(arguments: ["-a", appURL.path])
                vacuumTubeBootNativeControllerEnabled = false
                restarted = true
            }
        }

        focusRestoreTask?.cancel()
        let vtBundleID = Bundle(url: appURL)?.bundleIdentifier ?? Self.vacuumTubeBundleID
        lastLaunchedExternalBundleID = vtBundleID
        refreshVacuumTubeStatus(accessibilityGranted: accessibilityGranted)
        onPrepareExternalWindow?(vtBundleID, forceFullScreen)

        if restarted {
            return .launched(
                message: tr(
                    "VacuumTube restarted with Slumber integrated gamepad",
                    "VacuumTube reiniciado con mando integrado de Slumber"
                )
            )
        }
        return .launched(message: tr("Opening VacuumTube · \(buttonName(.view)) for Quick Menu", "Abriendo VacuumTube · \(buttonName(.view)) para Menú rápido"))
    }

    func refreshVacuumTubeStatus(accessibilityGranted: Bool) {
        isAccessibilityGrantedForVT = accessibilityGranted

        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.vacuumTubeBundleID).isEmpty
        var diskNative = Self.readVacuumTubeNativeControllerEnabled()

        // If VacuumTube is closed, it has already created its complete `config.json` and Accessibility permission is available,
        // prepare `controller_support: false` without ever pre-creating a partial two-key `config.json`.
        if !running && accessibilityGranted && isVacuumTubeInstalled && diskNative != false,
           FileManager.default.fileExists(atPath: Self.vacuumTubeConfigURL.path) {
            if syncVacuumTubeConfigForSlumber() {
                diskNative = false
            }
        }

        isVacuumTubeRunning = running
        vacuumTubeNativeControllerEnabledOnDisk = diskNative

        if running {
            if vacuumTubeBootNativeControllerEnabled == nil {
        // VacuumTube reads `config.json` only once at startup; `controller_support` defaults to `true`.
                vacuumTubeBootNativeControllerEnabled = diskNative ?? true
            }
        } else {
            vacuumTubeBootNativeControllerEnabled = nil
        }

        let bootNative = vacuumTubeBootNativeControllerEnabled ?? (diskNative ?? true)
        isVacuumTubeManagedActive = running && accessibilityGranted && (bootNative == false)
        isVacuumTubeRestartNeeded = running && accessibilityGranted && (bootNative != false)
        updateControlledMediaAppState(frontBundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? activeExternalBundleID)
    }

    /// Disables `controller_support` in VacuumTube's official `config.json` (without touching `app.asar`).
    /// Resets `volume` to `100` only when transitioning from `controller_support: true`, so future manual settings are preserved.
    @discardableResult
    private func syncVacuumTubeConfigForSlumber() -> Bool {
        let url = Self.vacuumTubeConfigURL
        let fm = FileManager.default

        // Never pre-create an incomplete `config.json` before VacuumTube initializes its default values.
        guard fm.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              var dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }

        let currentNative = dict["controller_support"] as? Bool
        if currentNative == false {
            vacuumTubeNativeControllerEnabledOnDisk = false
            return true
        }

        dict["controller_support"] = false
        dict["volume"] = 100

        guard let encoded = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) else {
            return false
        }
        do {
            try encoded.write(to: url, options: .atomic)
            vacuumTubeNativeControllerEnabledOnDisk = false
            return true
        } catch {
            return false
        }
    }

    private static func readVacuumTubeNativeControllerEnabled() -> Bool? {
        let url = vacuumTubeConfigURL
        guard let data = try? Data(contentsOf: url),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return parsed["controller_support"] as? Bool
    }

    func badgeText(for target: ExternalAppTarget) -> String {
        guard isInstalled(target) else { return tr("Not installed", "No instalada") }
        switch target {
        case .steamBigPicture:
            return "Passthrough"
        case .plex:
            return isPlexHTPCInstalled ? "Plex HTPC" : tr("Plex · No HTPC", "Plex · Sin HTPC")
        case .infuse:
            return tr("Installed", "Instalada")
        }
    }

    func launch(
        _ target: ExternalAppTarget,
        autoStartPlexServer: Bool = true,
        forceFullScreen: Bool = true
    ) async -> LaunchOutcome {
        refreshInstalledApps()

        guard let appURL = applicationURL(for: target) else {
            return .notInstalled(
                message: tr(
                    "\(target.displayName) is not installed. Open or install it from Packages.",
                    "\(target.displayName) no está instalada. Ábrela o instálala desde Paquetes."
                )
            )
        }

        switch target {
        case .steamBigPicture:
            return await launchSteamBigPicture(appURL: appURL)

        case .plex:
            if autoStartPlexServer {
                ensurePlexServerRunningIfInstalled()
            }
            placePlexHTPCWindowOnHubScreen()
            let outcome = launchCleanViaOpen(target: target, appURL: appURL)
            if case .launched = outcome {
                onPrepareExternalWindow?(Self.plexHTPCBundleID, forceFullScreen)
            }
            return outcome

        case .infuse:
            let outcome = launchCleanViaOpen(target: target, appURL: appURL)
            if case .launched = outcome {
                onPrepareExternalWindow?("com.firecore.infuse", forceFullScreen)
            }
            return outcome
        }
    }

    func bringSlumberToFront() {
        NSApplication.shared.unhide(nil)
        let endedSteamSession = isSteamSessionActive
        isSteamSessionActive = false
        finishControllerHandoff()
        updateActiveSession(nil)
        lastLaunchedExternalBundleID = nil
        activateSlumberWindowNow()
        if endedSteamSession {
            // Steam keeps running in the background: rebuild Slumber's listeners once it lets go of the controller.
            scheduleSteamControllerRecovery()
        }

        // When macOS closes an external app in full screen, the Space closing animation
        // lasts ~300–600 ms and sometimes leaves Finder/Xcode with focus. Retry gently
        // until Slumber is active and its window is key.
        focusRestoreTask?.cancel()
        focusRestoreTask = Task { @MainActor [weak self] in
            let delaysMs = [240, 420, 520]
            for delay in delaysMs {
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, !Task.isCancelled else { return }
                let mainWindow = NSApplication.shared.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) })
                if NSApplication.shared.isActive && (mainWindow?.isKeyWindow ?? true) {
                    self.onFocusRestored?()
                    return
                }
                self.activateSlumberWindowNow()
            }
            self?.onFocusRestored?()
        }
    }

    /// `true` while a Steam session is on screen: Steam (or a game it launched) is the frontmost app and has a
    /// visible window. `false` when Steam is minimized or hidden (Steam can stay frontmost with no window on screen)
    /// or the desktop is in front.
    func isSteamSessionVisibleInFront() -> Bool {
        guard isSteamSessionActive,
              let front = NSWorkspace.shared.frontmostApplication,
              !front.isHidden else {
            return false
        }
        let bundleID = front.bundleIdentifier
        if bundleID == Bundle.main.bundleIdentifier || bundleID == "com.apple.finder" {
            return false
        }

        var ownerPIDs: Set<pid_t> = [front.processIdentifier]
        if bundleID?.hasPrefix("com.valvesoftware") == true {
            // Steam's UI can be drawn by its helper processes.
            for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier?.hasPrefix("com.valvesoftware") == true {
                ownerPIDs.insert(app.processIdentifier)
            }
        }
        return Self.hasVisibleWindow(ownedBy: ownerPIDs)
    }

    /// Whether any of these processes has a normal, reasonably sized window on the current Space.
    /// Owner and bounds are readable without Screen Recording permission.
    nonisolated static func hasVisibleWindow(ownedBy pids: Set<pid_t>) -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else {
            return true
        }
        return windows.contains { info in
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pids.contains(pid),
                  (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0 else {
                return false
            }
            if let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue, alpha < 0.05 {
                return false
            }
            guard let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary) else {
                return false
            }
            return bounds.width >= 200 && bounds.height >= 150
        }
    }

    private func activateSlumberWindowNow() {
        NSApplication.shared.setActivationPolicy(.regular)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config)
        _ = runCleanOpen(arguments: ["-a", Bundle.main.bundlePath])
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApplication.shared.activate()
        if let window = NSApplication.shared.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) {
            window.makeMain()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
            if let contentView = window.contentView {
                window.makeFirstResponder(contentView)
            }
        }
        onFocusRestored?()
    }

    // MARK: - Private Launch Helpers

    private func launchSteamBigPicture(appURL: URL) async -> LaunchOutcome {
        focusRestoreTask?.cancel()
        lastLaunchedExternalBundleID = "com.valvesoftware.steam"
        onControllerInputSuspensionChange?(true)
        isSteamSessionActive = true
        updateActiveSession(.steamBigPicture)
        // Steam has no screen setting of its own on macOS: the pointer on Slumber's screen makes macOS open it there,
        // and the window is moved afterwards if Steam restores it on another screen.
        SlumberScreens.moveCursorIfNeeded(to: SlumberScreens.hubScreen())
        do {
            try await steamLaunchService.launchBigPicture(at: appURL)
            onPrepareExternalWindow?("com.valvesoftware.steam", false)
            return .launched(
                message: tr(
                    "Opening Steam Big Picture (passthrough mode active)",
                    "Abriendo Steam Big Picture (modo passthrough activo)"
                )
            )
        } catch {
            isSteamSessionActive = false
            updateActiveSession(nil)
            onControllerInputSuspensionChange?(false)
            bringSlumberToFront()
            return .failed(
                message: tr(
                    "Could not open Steam Big Picture: \(error.localizedDescription)",
                    "No se pudo abrir Steam Big Picture: \(error.localizedDescription)"
                )
            )
        }
    }

    /// Launches the app through `/usr/bin/open` without debugging variables; for Plex, also
    /// removes Qt scaling overrides to respect the native macOS DPI.
    /// This prevents Mac Catalyst apps like Infuse from inheriting `libViewDebuggerSupport.dylib` when debugging from Xcode.
    private func launchCleanViaOpen(target: ExternalAppTarget, appURL: URL) -> LaunchOutcome {
        focusRestoreTask?.cancel()
        let excludedEnvironmentVariables = target == .plex ? Self.qtDisplayScalingEnvironmentVariables : []
        guard runCleanOpen(arguments: ["-a", appURL.path], excludingEnvironmentVariables: excludedEnvironmentVariables) else {
            return .failed(message: tr("Could not open \(target.displayName).", "No se pudo abrir \(target.displayName)."))
        }

        lastLaunchedExternalBundleID = Bundle(url: appURL)?.bundleIdentifier ?? target.candidateBundleIdentifiers.first
        updateActiveSession(target)
        let launchedName = target == .plex ? resolvedPlexDisplayName : target.displayName
        return .launched(
            message: tr(
                "Opening \(launchedName) · Press \(buttonName(.home)) to return",
                "Abriendo \(launchedName) · Pulsa \(buttonName(.home)) para volver"
            )
        )
    }

    /// Plex HTPC restores its window from `windowX`/`windowY` in `plex.ini` (global top-left coordinates) and ignores
    /// its `screen` key, so it always came back on the MacBook and had to be moved afterwards (leaving and re-entering
    /// full screen). Writing a position on the Hub's screen before launching makes it open, and go full screen, there.
    /// Only when Plex HTPC is closed (it rewrites the file on quit) and only the `[ui]` geometry keys are touched.
    private func placePlexHTPCWindowOnHubScreen() {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: Self.plexHTPCBundleID).isEmpty else { return }
        let iniURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Plex HTPC/plex.ini")
        guard let text = try? String(contentsOf: iniURL, encoding: .utf8) else { return }

        var lines = text.components(separatedBy: "\n")
        guard let sectionStart = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[ui]" }) else {
            return
        }
        let sectionEnd = lines[(sectionStart + 1)...].firstIndex {
            $0.trimmingCharacters(in: .whitespaces).hasPrefix("[")
        } ?? lines.endIndex
        var keyLines: [String: Int] = [:]
        for index in (sectionStart + 1)..<sectionEnd {
            if let separator = lines[index].firstIndex(of: "=") {
                keyLines[String(lines[index][..<separator])] = index
            }
        }
        func value(_ key: String) -> Double? {
            guard let index = keyLines[key], let separator = lines[index].firstIndex(of: "=") else { return nil }
            return Double(lines[index][lines[index].index(after: separator)...].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard let savedX = value("windowX"), let savedY = value("windowY") else { return }

        let screen = SlumberScreens.hubScreen()
        let area = SlumberScreens.toGlobalTopLeft(screen.visibleFrame)
        let width = min(value("windowWidth") ?? 1280, area.width)
        let height = min(value("windowHeight") ?? 720, area.height)
        let savedCenter = CGPoint(x: savedX + width / 2, y: savedY + height / 2)
        guard !SlumberScreens.toGlobalTopLeft(screen.frame).contains(savedCenter) else { return }

        let placement: [String: Int] = [
            "windowX": Int((area.midX - width / 2).rounded()),
            "windowY": Int((area.midY - height / 2).rounded()),
            "windowWidth": Int(width.rounded()),
            "windowHeight": Int(height.rounded()),
        ]
        for (key, newValue) in placement {
            let line = "\(key)=\(newValue)"
            if let index = keyLines[key] {
                lines[index] = lines[index].hasSuffix("\r") ? line + "\r" : line
            }
        }
        try? lines.joined(separator: "\n").write(to: iniURL, atomically: true, encoding: .utf8)
    }

    private func ensurePlexServerRunningIfInstalled() {
        guard let serverURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.plexServerBundleID) else {
            return
        }
        let alreadyRunning = !NSRunningApplication.runningApplications(
            withBundleIdentifier: Self.plexServerBundleID
        ).isEmpty
        guard !alreadyRunning else { return }

        // `-g` opens Plex Media Server in the background without stealing focus
        _ = runCleanOpen(arguments: ["-g", "-a", serverURL.path])
    }

    @discardableResult
    private func runCleanOpen(
        arguments: [String],
        excludingEnvironmentVariables: Set<String> = [],
        useMinimalEnvironment: Bool = false
    ) -> Bool {
        let isForegroundExternalLaunch = foregroundApplicationPath(in: arguments).map { path in
            URL(fileURLWithPath: path).standardizedFileURL != Bundle.main.bundleURL.standardizedFileURL
        } ?? false
        if isForegroundExternalLaunch {
            prepareControllerHandoff()
            // macOS opens new windows on the screen with the pointer: put the (hidden) pointer on the Hub's screen.
            SlumberScreens.moveCursorIfNeeded(to: SlumberScreens.hubScreen())
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = arguments
        process.environment = Self.sanitizedEnvironment(
            excluding: excludingEnvironmentVariables,
            minimal: useMinimalEnvironment
        )

        do {
            try process.run()
            if isForegroundExternalLaunch {
                scheduleControllerHandoffFallback()
            }
            return true
        } catch {
            if isForegroundExternalLaunch {
                finishControllerHandoff()
            }
            return false
        }
    }

    private func foregroundApplicationPath(in arguments: [String]) -> String? {
        guard !arguments.contains("-g") else { return nil }
        if let appFlag = arguments.firstIndex(of: "-na"), arguments.indices.contains(appFlag + 1) {
            return arguments[appFlag + 1]
        }
        if let appFlag = arguments.firstIndex(of: "-a"), arguments.indices.contains(appFlag + 1) {
            return arguments[appFlag + 1]
        }
        return nil
    }

    private func prepareControllerHandoff() {
        controllerHandoffResumeTask?.cancel()
        isControllerHandoffPending = true
        onControllerInputSuspensionChange?(true)
    }

    private func scheduleControllerHandoffFallback() {
        controllerHandoffResumeTask?.cancel()
        controllerHandoffResumeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, !Task.isCancelled, self.isControllerHandoffPending else { return }
            if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.valvesoftware.steam" {
                self.isSteamSessionActive = true
                self.isControllerHandoffPending = false
                self.controllerHandoffResumeTask = nil
                self.updateActiveSession(.steamBigPicture)
                return
            }
            self.finishControllerHandoff()
        }
    }

    private func finishControllerHandoff() {
        controllerHandoffResumeTask?.cancel()
        controllerHandoffResumeTask = nil
        guard isControllerHandoffPending else { return }
        isControllerHandoffPending = false
        if !isSteamSessionActive {
            onControllerInputSuspensionChange?(false)
        }
    }

    private func cancelControllerHandoffKeepingInputSuspended() {
        controllerHandoffResumeTask?.cancel()
        controllerHandoffResumeTask = nil
        isControllerHandoffPending = false
    }

    private static func sanitizedEnvironment(
        excluding variables: Set<String> = [],
        minimal: Bool = false
    ) -> [String: String] {
        let inherited = ProcessInfo.processInfo.environment
        if minimal {
            var clean: [String: String] = ["HOME": NSHomeDirectory()]
            clean["PATH"] = inherited["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            for key in variables {
                clean.removeValue(forKey: key)
            }
            return clean
        }

        let blockedPrefixes = [
            "DYLD_",
            "__XPC_DYLD_",
            "__XCODE_",
            "IDE_",
            "XCODE_",
            "OS_ACTIVITY_",
            "SQLITE_",
            "NSUnbufferedIO",
            "METAL_",
            "CA_DEBUG_",
        ]
        return inherited.filter { key, _ in
            !variables.contains(key) && !blockedPrefixes.contains(where: { key.hasPrefix($0) })
        }
    }

    private func applicationURL(for target: ExternalAppTarget) -> URL? {
        Self.resolvedAppURL(
            bundleIDs: target.candidateBundleIdentifiers,
            appBundleName: target.defaultAppBundleName,
            customInstallDirectory: customInstallDirectoryPath
        )
    }

    // MARK: - Workspace Session Tracking

    private func setupWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter

        let activateObserver = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            Task { @MainActor [weak self] in
                self?.handleFrontmostApplicationChange(bundleID: bundleID)
            }
        }

        let launchObserver = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            Task { @MainActor [weak self] in
                guard let self, bundleID == Self.vacuumTubeBundleID else { return }
                self.refreshVacuumTubeStatus(accessibilityGranted: self.isAccessibilityGrantedForVT)
            }
        }

        let terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let bundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            Task { @MainActor [weak self] in
                self?.handleApplicationTerminated(bundleID: bundleID)
            }
        }

        workspaceObservers = [activateObserver, launchObserver, terminateObserver]
    }

    private func handleFrontmostApplicationChange(bundleID: String?) {
        guard let bundleID else { return }
        activeExternalBundleID = bundleID
        if bundleID == Self.vacuumTubeBundleID {
            refreshVacuumTubeStatus(accessibilityGranted: isAccessibilityGrantedForVT)
        } else {
            updateControlledMediaAppState(frontBundleID: bundleID)
        }

        if bundleID == Bundle.main.bundleIdentifier {
            if isSteamSessionActive {
                isSteamSessionActive = false
                lastLaunchedExternalBundleID = nil
                updateActiveSession(nil)
                scheduleSteamControllerRecovery()
            }
            updateActiveSession(nil)
            onFocusRestored?()
            return
        }

        if bundleID == "com.valvesoftware.steam" {
            isSteamSessionActive = true
            cancelControllerHandoffKeepingInputSuspended()
            onControllerInputSuspensionChange?(true)
            updateActiveSession(.steamBigPicture)
            return
        }

        // Steam remains the controller owner even when a child game (e.g. FF7 Remake)
        // comes to the foreground. The session ends only when Steam exits.
        if isSteamSessionActive {
            updateActiveSession(.steamBigPicture)
            return
        }

        if isControllerHandoffPending {
            finishControllerHandoff()
        }

        if let matched = matchTarget(for: bundleID) {
            updateActiveSession(matched)
        } else {
            updateActiveSession(nil)
        }
    }

    private func updateControlledMediaAppState(frontBundleID: String?) {
        let rescueActive = frontBundleID.map {
            AccessibilityControlService.gamepadControlledExternalBundleIDs.contains($0)
        } ?? false
        let controlledActive = rescueActive || (frontBundleID == Self.vacuumTubeBundleID && isVacuumTubeManagedActive)

        isRescueCursorAppFrontmost = rescueActive
        if isControlledMediaAppFrontmost != controlledActive {
            isControlledMediaAppFrontmost = controlledActive
            onControlledMediaAppChange?(controlledActive)
        }
    }

    private func handleApplicationTerminated(bundleID: String?) {
        guard let bundleID else { return }
        if bundleID == Self.vacuumTubeBundleID {
            vacuumTubeBootNativeControllerEnabled = nil
            refreshVacuumTubeStatus(accessibilityGranted: isAccessibilityGrantedForVT)
        }

        if bundleID == "com.valvesoftware.steam", isSteamSessionActive {
            isSteamSessionActive = false
            updateActiveSession(nil)
            scheduleSteamControllerRecovery()
            bringSlumberToFront()
            return
        }

        let matchedTrackedTarget = matchTarget(for: bundleID).map { $0 == activeExternalApp } ?? false
        let matchedLaunchedBundle = (bundleID == lastLaunchedExternalBundleID)
        guard matchedTrackedTarget || matchedLaunchedBundle else {
            return
        }

        bringSlumberToFront()
    }

    private func matchTarget(for bundleID: String) -> ExternalAppTarget? {
        for target in [ExternalAppTarget.steamBigPicture, .plex, .infuse] {
            if target.candidateBundleIdentifiers.contains(bundleID) {
                return target
            }
        }
        return nil
    }

    /// After Steam closes, wait for it to release the HID device and then rebuild Slumber's controller
    /// listeners (including the Home button gesture capture).
    private func scheduleSteamControllerRecovery() {
        steamRecoveryTask?.cancel()
        steamRecoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard let self, !Task.isCancelled, !self.isSteamSessionActive else { return }
            self.onSteamSessionEnded?()
            self.steamRecoveryTask = nil
        }
    }

    private func updateActiveSession(_ target: ExternalAppTarget?) {
        activeExternalApp = target
        let strict = isSteamSessionActive || (target?.usesStrictPassthrough ?? false)
        if isStrictPassthroughActive != strict {
            isStrictPassthroughActive = strict
            onPassthroughChange?(strict)
        }
    }
}
