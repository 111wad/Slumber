import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

nonisolated enum ManagedPackageID: String, CaseIterable, Identifiable, Sendable {
    case plexHTPC
    case plexMediaServer
    case youtubeTV
    case vacuumTube
    case spontrol
    case spotifast
    case spotifyOfficial
    case infuse
    case steam
    case kodi
    case moonlight
    case retroarch
    case pcsx2
    case armsx2
    case melonds

    var id: String { rawValue }
}

enum PackageInstallKind: Sendable, Equatable {
    case directArchiveInstall(targetAppName: String, quitBundleIDFirst: String?)
    case openExternalURL(URL)
    case setIntegratedYouTube(installed: Bool)
    case uninstall(appURL: URL)
}

enum SupportedAppGroup: String, Equatable, Sendable {
    case youtube
    case music
    case apps
}

enum AppDetectionTrigger: Equatable, Sendable {
    case firstLaunch
    case manual
}

struct SupportedAppScanEntry: Identifiable, Equatable, Sendable {
    let id: String
    let packageID: ManagedPackageID
    let group: SupportedAppGroup
    let name: String
    let detail: String
    let isInstalled: Bool
    let isRecommended: Bool
    let isExternalStore: Bool
    let version: String?
}

struct PendingPackageConfirmation: Identifiable, Sendable, Equatable {
    let id: String
    let packageID: ManagedPackageID
    let title: String
    let version: String
    let summary: String
    let sourceName: String
    let sizeText: String
    let destinationNote: String
    let downloadURL: URL?
    let installKind: PackageInstallKind
    /// Checked against the download when the source publishes it.
    var sha256: String? = nil
    /// Plain version number of a `HubPackageApp`.
    var releaseVersion: String? = nil
}

struct PlexLibrarySection: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let type: String
    let itemCount: Int

    var systemImage: String {
        switch type {
        case "movie": "film.fill"
        case "show": "tv.fill"
        case "artist": "music.note.list"
        case "photo": "photo.on.rectangle.angled"
        default: "folder.fill"
        }
    }

    var countLabel: String {
        switch type {
        case "movie": tr("\(itemCount) movies", "\(itemCount) películas")
        case "show": tr("\(itemCount) shows", "\(itemCount) series")
        case "artist": tr("\(itemCount) artists", "\(itemCount) artistas")
        default: tr("\(itemCount) items", "\(itemCount) elementos")
        }
    }
}

struct InstallDirectoryStatus: Equatable, Sendable {
    let path: String
    let isDefault: Bool
    let isExternalVolume: Bool
    let isAvailable: Bool
    let isWritable: Bool
    let filesystemFormat: String?
    let isIncompatibleFilesystem: Bool

    var badgeLabel: String {
        if !isAvailable { return tr("Disconnected", "Desconectado") }
        if !isWritable { return tr("Read-only", "Solo lectura") }
        if isIncompatibleFilesystem { return tr("Warning · \(filesystemFormat ?? "FAT/exFAT")", "Aviso · \(filesystemFormat ?? "FAT/exFAT")") }
        if isDefault { return tr("Default", "Predeterminado") }
        if isExternalVolume { return filesystemFormat.map { tr("External · \($0)", "Externo · \($0)") } ?? tr("External drive", "Disco externo") }
        return tr("Custom", "Personalizada")
    }
}

@MainActor
@Observable
final class PackageManagerService {
    static let defaultInstallDirectoryPath = "/Applications"
    private static let customAppsKey = "slumber.customApps"
    private static let lastSeenAppVersionKey = "slumber.lastSeenAppVersion"

    static var currentAppShortVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static var currentAppVersionIdentifier: String {
        let short = currentAppShortVersion
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    var customApps: [CustomHubApp] = []
    var installedPlexHTPCVersion: String?
    var installedPlexServerVersion: String?
    var installedVacuumTubeVersion: String?
    var installedSpotifastVersion: String?
    var installedSpotifyOfficialVersion: String?
    var installedInfuseVersion: String?
    var installedSteamVersion: String?
    var installedSpontrolVersion: String?
    /// Kodi, Moonlight and the emulators, when installed (see `HubPackageApp`).
    var installedHubPackages: [ManagedPackageID: InstalledHubPackage] = [:]
    var isIntegratedYouTubeInstalled: Bool = false
    var isPlexDesktopInstalled: Bool = false
    var isPlexServerRunning: Bool = false

    /// Custom folder for installing apps/packages (`nil` = `/Applications`).
    var customInstallDirectoryPath: String? {
        didSet {
            if oldValue != customInstallDirectoryPath { refreshInstallDirectoryStatus() }
        }
    }

    var effectiveInstallDirectoryPath: String {
        customInstallDirectoryPath ?? Self.defaultInstallDirectoryPath
    }

    var effectiveInstallDirectoryURL: URL {
        URL(fileURLWithPath: effectiveInstallDirectoryPath, isDirectory: true)
    }

    /// The installation folder the last time it was looked at. The views read this one: looking at the disk on every redraw slows them down.
    private(set) var installDirectoryStatus = PackageManagerService.inspectInstallDirectory(PackageManagerService.defaultInstallDirectoryPath)
    /// The packages that can be removed, from the last check of what is installed.
    private(set) var removablePackages: Set<ManagedPackageID> = []

    func refreshInstallDirectoryStatus() {
        let status = Self.inspectInstallDirectory(effectiveInstallDirectoryPath)
        if installDirectoryStatus != status { installDirectoryStatus = status }
    }

    /// Result and state of the app detection window (first launch, or when the user asks for it).
    var lastSeenAppVersion: String?
    var initialScanEntries: [SupportedAppScanEntry] = []
    var isShowingDetectionModal: Bool = false
    var appDetectionTrigger: AppDetectionTrigger?

    /// Newer package versions found by "Check for Package Updates" (not Slumber itself).
    var availableUpdates: [ManagedPackageID: String] = [:]
    var isCheckingUpdates: Bool = false

    /// Active libraries read from the local Plex Media Server (shown in Plex Options).
    var plexLibraries: [PlexLibrarySection] = []
    var isLoadingPlexLibraries: Bool = false

    var isBusy: Bool = false
    var busyStatusText: String = ""
    var downloadProgress: Double?
    var downloadSpeedText: String?
    /// `true` while a package is downloading: the only step that can be stopped safely.
    var canCancelDownload: Bool = false
    var statusBanner: String?
    var pendingConfirmation: PendingPackageConfirmation?
    /// Choice in the removal window: also delete settings and saves. Always starts on keeping them.
    var removalDeletesData = false
    /// Space used by each installed package, and by the apps added by hand (by path).
    private(set) var diskUsage: [ManagedPackageID: PackageDiskUsage] = [:]
    private(set) var customAppSizes: [String: Int64] = [:]
    @ObservationIgnored private var diskUsageTask: Task<Void, Never>?

    @ObservationIgnored private var downloadTask: Task<URL, Error>?
    @ObservationIgnored var onAppsChanged: (() -> Void)?
    @ObservationIgnored var onIntegratedYouTubeChanged: ((Bool) -> Void)?
    @ObservationIgnored var onPackageInstalled: ((ManagedPackageID) -> Void)?
    /// Puts an app the user had taken off the Hub back on it. `nil` when it was not one of those; otherwise its name.
    @ObservationIgnored var onRestoreHubApp: ((_ bundleID: String) -> String?)?

    init() {
        lastSeenAppVersion = UserDefaults.standard.string(forKey: Self.lastSeenAppVersionKey)
        loadCustomApps()
        refreshLocalStatus()
        Self.removeLeftoverDownloads()
    }

    /// Only the very first launch searches for apps and updates on its own; every later search is ordered
    /// by the user (Package Manager or Quick Start Guide). Updating Slumber does not count as a first launch.
    var pendingStartupDetectionTrigger: AppDetectionTrigger? {
        (lastSeenAppVersion ?? "").isEmpty ? .firstLaunch : nil
    }

    private nonisolated struct LocalStatusSnapshot: Sendable {
        let plexHTPC: String?
        let plexServer: String?
        let plexDesktop: Bool
        let vacuumTube: String?
        let spotifast: String?
        let spotifyOfficial: String?
        let infuse: String?
        let steam: String?
        let spontrol: String?
        let hubPackages: [ManagedPackageID: InstalledHubPackage]
        let isPlexServerRunning: Bool
        let removable: Set<ManagedPackageID>
    }

    private nonisolated static func collectLocalStatus(customDir: String?) -> LocalStatusSnapshot {
        let plexHTPC = AppLauncherService.resolvedAppURL(
            bundleIDs: [AppLauncherService.plexHTPCBundleID],
            appBundleName: "Plex HTPC.app",
            customInstallDirectory: customDir
        ).flatMap { installedVersion(atAppPath: $0.path) }
        let plexServer = AppLauncherService.resolvedAppURL(
            bundleIDs: [AppLauncherService.plexServerBundleID],
            appBundleName: "Plex Media Server.app",
            customInstallDirectory: customDir
        ).flatMap { installedVersion(atAppPath: $0.path) }
        let plexDesktop = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: AppLauncherService.plexDesktopBundleID
        ).map { !$0.path.contains("/.Trash/") } ?? false
        let vacuumTube = AppLauncherService.resolvedVacuumTubeAppURL(customInstallDirectory: customDir)
            .flatMap { installedVersion(atAppPath: $0.path) }
        let spotifast = AppLauncherService.resolvedAppURL(
            bundleIDs: [AppLauncherService.spotifastBundleID],
            appBundleName: "Spotifast.app",
            customInstallDirectory: customDir
        ).flatMap { installedVersion(atAppPath: $0.path) }
        let spotifyOfficial = AppLauncherService.resolvedAppURL(
            bundleIDs: [AppLauncherService.spotifyBundleID],
            appBundleName: "Spotify.app",
            customInstallDirectory: customDir
        ).flatMap { installedVersion(atAppPath: $0.path) }
        let infuse = AppLauncherService.resolvedAppURL(
            bundleIDs: ["com.firecore.infuse"],
            appBundleName: "Infuse.app",
            customInstallDirectory: customDir
        ).flatMap { installedVersion(atAppPath: $0.path) }
        let steam = AppLauncherService.resolvedAppURL(
            bundleIDs: ["com.valvesoftware.steam"],
            appBundleName: "Steam.app",
            customInstallDirectory: customDir
        ).flatMap { installedVersion(atAppPath: $0.path) }
        let spontrol = AppLauncherService.resolvedAppURL(
            bundleIDs: [AppLauncherService.spontrolBundleID],
            appBundleName: "Spontrol.app",
            customInstallDirectory: customDir
        ).flatMap { installedVersion(atAppPath: $0.path) }
        var hubPackages: [ManagedPackageID: InstalledHubPackage] = [:]
        for app in HubPackageApp.all {
            guard let url = AppLauncherService.resolvedAppURL(
                bundleIDs: app.bundleIDs,
                appBundleName: app.appBundleName,
                customInstallDirectory: customDir
            ), let version = installedVersion(atAppPath: url.path) else { continue }
            hubPackages[app.packageID] = InstalledHubPackage(
                path: url.path,
                version: hubPackageVersion(fromBundle: version, packageID: app.packageID),
                bundleID: Bundle(path: url.path)?.bundleIdentifier ?? app.bundleIDs[0]
            )
        }
        let serverRunning = !NSRunningApplication.runningApplications(
            withBundleIdentifier: AppLauncherService.plexServerBundleID
        ).isEmpty
        return LocalStatusSnapshot(
            plexHTPC: plexHTPC,
            plexServer: plexServer,
            plexDesktop: plexDesktop,
            vacuumTube: vacuumTube,
            spotifast: spotifast,
            spotifyOfficial: spotifyOfficial,
            infuse: infuse,
            steam: steam,
            spontrol: spontrol,
            hubPackages: hubPackages,
            isPlexServerRunning: serverRunning,
            removable: Set(ManagedPackageID.allCases.filter {
                removableAppURL(for: $0, hubPackages: hubPackages, customDir: customDir) != nil
            })
        )
    }

    private func applyLocalStatus(_ snapshot: LocalStatusSnapshot) {
        var changed = false
        if installedPlexHTPCVersion != snapshot.plexHTPC { installedPlexHTPCVersion = snapshot.plexHTPC; changed = true }
        if installedPlexServerVersion != snapshot.plexServer { installedPlexServerVersion = snapshot.plexServer; changed = true }
        if isPlexDesktopInstalled != snapshot.plexDesktop { isPlexDesktopInstalled = snapshot.plexDesktop; changed = true }
        if installedVacuumTubeVersion != snapshot.vacuumTube { installedVacuumTubeVersion = snapshot.vacuumTube; changed = true }
        if installedSpotifastVersion != snapshot.spotifast { installedSpotifastVersion = snapshot.spotifast; changed = true }
        if installedSpotifyOfficialVersion != snapshot.spotifyOfficial { installedSpotifyOfficialVersion = snapshot.spotifyOfficial; changed = true }
        if installedInfuseVersion != snapshot.infuse { installedInfuseVersion = snapshot.infuse; changed = true }
        if installedSteamVersion != snapshot.steam { installedSteamVersion = snapshot.steam; changed = true }
        if installedSpontrolVersion != snapshot.spontrol { installedSpontrolVersion = snapshot.spontrol; changed = true }
        if installedHubPackages != snapshot.hubPackages { installedHubPackages = snapshot.hubPackages; changed = true }
        if removablePackages != snapshot.removable { removablePackages = snapshot.removable }
        if isPlexServerRunning != snapshot.isPlexServerRunning { isPlexServerRunning = snapshot.isPlexServerRunning; changed = true }
        if changed && (!initialScanEntries.isEmpty || isShowingDetectionModal) {
            rebuildSupportedAppsScanEntries()
        }
    }

    /// Detects which catalog apps are installed and their versions without scanning the disk.
    func refreshLocalStatus() {
        applyLocalStatus(Self.collectLocalStatus(customDir: customInstallDirectoryPath))
    }

    /// Asynchronous variant that runs off the main thread to open modals (e.g. `View (-)`) without brief freezes.
    func refreshLocalStatusAsync() async {
        let customDir = customInstallDirectoryPath
        let snapshot = await Task.detached(priority: .userInitiated) {
            Self.collectLocalStatus(customDir: customDir)
        }.value
        applyLocalStatus(snapshot)
    }

    static func inspectInstallDirectory(_ path: String) -> InstallDirectoryStatus {
        let normalized = (path as NSString).standardizingPath
        let isDefault = normalized == defaultInstallDirectoryPath
        let isExternal = normalized.hasPrefix("/Volumes/")
        let fm = FileManager.default

        // macOS protection: if the path points to /Volumes/<Disk>/..., verify that the volume is actually mounted
        // before checking or creating folders (prevents phantom folders from being created inside /Volumes/).
        if isExternal {
            let components = normalized.split(separator: "/").map(String.init)
            guard components.count >= 2 else {
                return InstallDirectoryStatus(
                    path: normalized, isDefault: false, isExternalVolume: true,
                    isAvailable: false, isWritable: false, filesystemFormat: nil, isIncompatibleFilesystem: false
                )
            }
            let volumeRoot = "/Volumes/\(components[1])"
            let volumeURL = URL(fileURLWithPath: volumeRoot)
            let isMounted = (try? volumeURL.resourceValues(forKeys: [.isVolumeKey]).isVolume) == true
            guard isMounted else {
                return InstallDirectoryStatus(
                    path: normalized, isDefault: false, isExternalVolume: true,
                    isAvailable: false, isWritable: false, filesystemFormat: nil, isIncompatibleFilesystem: false
                )
            }
        }

        let targetURL = URL(fileURLWithPath: normalized)
        var probeURL = targetURL
        while !fm.fileExists(atPath: probeURL.path), probeURL.path != "/" {
            probeURL = probeURL.deletingLastPathComponent()
        }

        let values = try? probeURL.resourceValues(forKeys: [.volumeLocalizedFormatDescriptionKey, .volumeIsReadOnlyKey])
        let format = values?.volumeLocalizedFormatDescription
        let loweredFormat = (format ?? "").lowercased()
        let incompatible = loweredFormat.contains("exfat")
            || loweredFormat.contains("ms-dos")
            || loweredFormat.contains("fat32")
            || loweredFormat.contains("fat16")
            || loweredFormat.contains("ntfs")
        let isReadOnlyVolume = values?.volumeIsReadOnly == true
        let writable = !isReadOnlyVolume && fm.isWritableFile(atPath: probeURL.path)

        return InstallDirectoryStatus(
            path: normalized,
            isDefault: isDefault,
            isExternalVolume: isExternal,
            isAvailable: true,
            isWritable: writable,
            filesystemFormat: format,
            isIncompatibleFilesystem: incompatible
        )
    }

    func chooseInstallDirectoryWithPanel() -> (accepted: Bool, selectedPath: String?, message: String)? {
        let panel = NSOpenPanel()
        panel.title = tr("Choose folder to install apps and packages", "Elegir carpeta para instalar apps y paquetes")
        panel.prompt = tr("Use Folder", "Usar carpeta")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        refreshInstallDirectoryStatus()
        panel.directoryURL = installDirectoryStatus.isAvailable
            ? effectiveInstallDirectoryURL
            : URL(fileURLWithPath: Self.defaultInstallDirectoryPath)

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let chosen = (url.path as NSString).standardizingPath
        let status = Self.inspectInstallDirectory(chosen)

        guard status.isAvailable else {
            return (false, nil, tr("That external drive is not available or mounted.", "Esa unidad externa no está disponible o montada."))
        }
        guard status.isWritable else {
            return (false, nil, tr("No write permission in \(chosen).", "Sin permisos de escritura en \(chosen)."))
        }

        let stored: String? = (chosen == Self.defaultInstallDirectoryPath) ? nil : chosen
        if status.isIncompatibleFilesystem {
            let fmt = status.filesystemFormat ?? "FAT/exFAT"
            return (true, stored, tr(
                "Folder saved (\(chosen)). Warning: \(fmt) can break macOS .app bundles; APFS or Mac OS Extended is recommended.",
                "Carpeta guardada (\(chosen)). Aviso: \(fmt) puede romper apps .app de macOS; se recomienda APFS o Mac OS Plus."
            ))
        }
        return (true, stored, stored == nil
            ? tr("Install folder reset to /Applications.", "Carpeta de instalación restablecida a /Applications.")
            : tr("New apps will be installed in \(chosen).", "Las nuevas apps se instalarán en \(chosen)."))
    }

    private func destinationPath(forAppName appName: String) -> String {
        effectiveInstallDirectoryURL.appendingPathComponent(appName).path
    }

    func setIntegratedYouTubeInstalled(_ installed: Bool, notify: Bool = false) {
        isIntegratedYouTubeInstalled = installed
        if !initialScanEntries.isEmpty || isShowingDetectionModal {
            rebuildSupportedAppsScanEntries()
        }
        if notify {
            onIntegratedYouTubeChanged?(installed)
        }
    }

    /// Opens the instant app detection popup (LaunchServices, without reading the whole disk).
    func presentDetectionModal(trigger: AppDetectionTrigger) {
        refreshLocalStatus()
        rebuildSupportedAppsScanEntries()
        appDetectionTrigger = trigger
        isShowingDetectionModal = true
    }

    func dismissDetectionModal(markVersionSeen: Bool = true) {
        isShowingDetectionModal = false
        if markVersionSeen {
            let current = Self.currentAppVersionIdentifier
            lastSeenAppVersion = current
            UserDefaults.standard.set(current, forKey: Self.lastSeenAppVersionKey)
        }
    }

    private func rebuildSupportedAppsScanEntries() {
        let plexDetail: String = if installedPlexHTPCVersion != nil {
            tr("Official Plex client for controllers", "Cliente oficial de Plex para mando")
        } else if isPlexDesktopInstalled {
            tr("Only desktop Plex detected · Plex HTPC missing", "Solo Plex escritorio detectado · falta Plex HTPC")
        } else {
            tr("Official Plex client for controllers", "Cliente oficial de Plex para mando")
        }

        initialScanEntries = [
            SupportedAppScanEntry(
                id: ManagedPackageID.vacuumTube.rawValue,
                packageID: .vacuumTube,
                group: .youtube,
                name: "VacuumTube",
                detail: tr("YouTube TV with AdBlock + SponsorBlock + managed gamepad", "YouTube TV con AdBlock + SponsorBlock + mando gestionado"),
                isInstalled: installedVacuumTubeVersion != nil,
                isRecommended: true,
                isExternalStore: false,
                version: installedVacuumTubeVersion
            ),
            SupportedAppScanEntry(
                id: ManagedPackageID.youtubeTV.rawValue,
                packageID: .youtubeTV,
                group: .youtube,
                name: tr("Integrated YouTube", "YouTube Integrado"),
                detail: tr("Optional Slumber web module (WKWebView · 0 MB extra)", "Módulo web opcional de Slumber (WKWebView · 0 MB extra)"),
                isInstalled: isIntegratedYouTubeInstalled,
                isRecommended: false,
                isExternalStore: false,
                version: nil
            ),
            hubPackageScanEntry(.kodi),
            SupportedAppScanEntry(
                id: ManagedPackageID.spontrol.rawValue,
                packageID: .spontrol,
                group: .music,
                name: "Spontrol",
                detail: tr("Controller-first Spotify app (Free & Premium)", "App de Spotify pensada para mando (Free y Premium)"),
                isInstalled: installedSpontrolVersion != nil,
                isRecommended: true,
                isExternalStore: false,
                version: installedSpontrolVersion
            ),
            SupportedAppScanEntry(
                id: ManagedPackageID.spotifast.rawValue,
                packageID: .spotifast,
                group: .music,
                name: "Spotifast",
                detail: tr("Lightweight Rust Spotify Connect audio engine (optional)", "Motor de audio Spotify Connect ligero en Rust (opcional)"),
                isInstalled: installedSpotifastVersion != nil,
                isRecommended: false,
                isExternalStore: false,
                version: installedSpotifastVersion
            ),
            SupportedAppScanEntry(
                id: ManagedPackageID.spotifyOfficial.rawValue,
                packageID: .spotifyOfficial,
                group: .music,
                name: tr("Official Spotify", "Spotify oficial"),
                detail: tr("Official Spotify macOS app (optional audio engine)", "App oficial de Spotify para macOS (motor de audio opcional)"),
                isInstalled: installedSpotifyOfficialVersion != nil,
                isRecommended: false,
                isExternalStore: true,
                version: installedSpotifyOfficialVersion
            ),
            SupportedAppScanEntry(
                id: ManagedPackageID.infuse.rawValue,
                packageID: .infuse,
                group: .apps,
                name: "Infuse",
                detail: tr("4K/HDR cinema & Plex · Mac App Store", "Cine 4K/HDR y Plex · Mac App Store"),
                isInstalled: installedInfuseVersion != nil,
                isRecommended: false,
                isExternalStore: true,
                version: installedInfuseVersion
            ),
            SupportedAppScanEntry(
                id: ManagedPackageID.plexHTPC.rawValue,
                packageID: .plexHTPC,
                group: .apps,
                name: "Plex HTPC",
                detail: plexDetail,
                isInstalled: installedPlexHTPCVersion != nil,
                isRecommended: false,
                isExternalStore: false,
                version: installedPlexHTPCVersion
            ),
            SupportedAppScanEntry(
                id: ManagedPackageID.steam.rawValue,
                packageID: .steam,
                group: .apps,
                name: "Steam",
                detail: tr("Big Picture · Strict passthrough", "Big Picture · Passthrough estricto"),
                isInstalled: installedSteamVersion != nil,
                isRecommended: false,
                isExternalStore: false,
                version: installedSteamVersion
            ),
            hubPackageScanEntry(.moonlight),
            hubPackageScanEntry(.retroarch),
            hubPackageScanEntry(.pcsx2),
            hubPackageScanEntry(.armsx2),
            hubPackageScanEntry(.melonds),
        ].compactMap { $0 }
    }

    private func hubPackageScanEntry(_ packageID: ManagedPackageID) -> SupportedAppScanEntry? {
        guard let app = HubPackageApp.app(for: packageID) else { return nil }
        let installed = installedHubPackages[packageID]
        return SupportedAppScanEntry(
            id: packageID.rawValue,
            packageID: packageID,
            group: .apps,
            name: app.name,
            detail: app.detail,
            isInstalled: installed != nil,
            isRecommended: false,
            isExternalStore: false,
            version: installed?.version
        )
    }

    // MARK: - Check for Updates

    func checkForUpdates() async {
        guard !isCheckingUpdates && !isBusy else { return }
        isCheckingUpdates = true
        statusBanner = tr("Checking for official updates…", "Buscando actualizaciones oficiales…")
        refreshLocalStatus()

        defer {
            isCheckingUpdates = false
        }

        var foundUpdates: [ManagedPackageID: String] = [:]

        if let localHTPC = installedPlexHTPCVersion,
           let release = await fetchPlexHTPCRelease(),
           Self.isRemoteVersionNewer(remote: release.version, local: localHTPC) {
            foundUpdates[.plexHTPC] = Self.shortVersionString(release.version)
        }

        if let localServer = installedPlexServerVersion,
           let url = URL(string: "https://plex.tv/api/downloads/5.json"),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let release = Self.parsePlexMacRelease(from: data),
           Self.isRemoteVersionNewer(remote: release.version, local: localServer) {
            foundUpdates[.plexMediaServer] = Self.shortVersionString(release.version)
        }

        if let localVacuum = installedVacuumTubeVersion,
           let release = await fetchVacuumTubeRelease(),
           Self.isRemoteVersionNewer(remote: release.version, local: localVacuum) {
            foundUpdates[.vacuumTube] = release.version
        }

        if let localSpotifast = installedSpotifastVersion,
           let release = await fetchSpotifastRelease(),
           Self.isRemoteVersionNewer(remote: release.version, local: localSpotifast) {
            foundUpdates[.spotifast] = release.version
        }

        if let localInfuse = installedInfuseVersion,
           let url = URL(string: "https://itunes.apple.com/lookup?id=1136220934"),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let remoteInfuse = Self.parseAppStoreVersion(from: data),
           Self.isRemoteVersionNewer(remote: remoteInfuse, local: localInfuse) {
            foundUpdates[.infuse] = remoteInfuse
        }

        if let localSpontrol = installedSpontrolVersion,
           let release = await fetchSpontrolRelease(),
           Self.isRemoteVersionNewer(remote: release.version, local: localSpontrol) {
            foundUpdates[.spontrol] = release.version
        }

        for app in HubPackageApp.all {
            guard let installed = installedHubPackages[app.packageID],
                  Self.isPlainVersion(installed.version),
                  let release = await fetchHubPackageRelease(app) else { continue }
            if Self.isRemoteVersionNewer(remote: release.version, local: installed.version) {
                foundUpdates[app.packageID] = release.version
            }
        }

        availableUpdates = foundUpdates

        if foundUpdates.isEmpty {
            statusBanner = tr("All checked applications are up to date.", "Todas las aplicaciones comprobadas están al día.")
        } else {
            let names = foundUpdates.keys.map { id -> String in
                switch id {
                case .plexHTPC: "Plex HTPC"
                case .plexMediaServer: "Plex Media Server"
                case .vacuumTube: "VacuumTube"
                case .spontrol: "Spontrol"
                case .spotifast: "Spotifast"
                case .spotifyOfficial: "Spotify"
                case .infuse: "Infuse"
                case .steam: "Steam"
                case .youtubeTV: "YouTube TV"
                case .kodi, .moonlight, .retroarch, .pcsx2, .armsx2, .melonds: HubPackageApp.app(for: id)?.name ?? id.rawValue
                }
            }.sorted()
            statusBanner = tr("Updates available: \(names.joined(separator: ", ")).", "Actualizaciones disponibles: \(names.joined(separator: ", ")).")
        }
    }

    // MARK: - Package Preparation (with prior confirmation of version and exact size)

    func preparePackage(_ packageID: ManagedPackageID) async {
        guard !isBusy else { return }
        isBusy = true
        downloadProgress = nil
        downloadSpeedText = nil
        statusBanner = nil

        defer {
            isBusy = false
            busyStatusText = ""
        }

        switch packageID {
        case .plexHTPC:
            busyStatusText = tr("Checking latest official Plex HTPC release…", "Consultando última versión oficial de Plex HTPC…")
            await preparePlexHTPCRelease()

        case .plexMediaServer:
            busyStatusText = tr("Checking Plex Media Server updates…", "Comprobando actualizaciones de Plex Media Server…")
            await preparePlexRelease(
                packageID: .plexMediaServer,
                manifestURL: URL(string: "https://plex.tv/api/downloads/5.json")!,
                title: "Plex Media Server",
                summary: tr("Local Plex media server. Slumber lets you start/stop it and refresh libraries.", "Servidor multimedia local de Plex. Slumber permite encenderlo/apagarlo y actualizar bibliotecas."),
                targetAppName: "Plex Media Server.app",
                quitBundleIDFirst: AppLauncherService.plexServerBundleID
            )

        case .vacuumTube:
            busyStatusText = tr("Checking latest ARM64 VacuumTube release on GitHub…", "Consultando última versión ARM64 de VacuumTube en GitHub…")
            await prepareVacuumTubeRelease()

        case .kodi, .moonlight, .retroarch, .pcsx2, .armsx2, .melonds:
            guard let app = HubPackageApp.app(for: packageID) else { return }
            busyStatusText = tr("Checking latest official \(app.name) release…", "Consultando última versión oficial de \(app.name)…")
            await prepareHubPackageRelease(app)

        case .spontrol:
            busyStatusText = tr("Checking latest Spontrol release on GitHub…", "Consultando última versión de Spontrol en GitHub…")
            await prepareSpontrolRelease()

        case .spotifast:
            busyStatusText = tr("Checking latest Spotifast release on GitHub…", "Consultando última versión de Spotifast en GitHub…")
            await prepareSpotifastRelease()

        case .spotifyOfficial:
            let spotifyURL = URL(string: "https://www.spotify.com/download/mac/")!
            pendingConfirmation = PendingPackageConfirmation(
                id: "spotify-official-web",
                packageID: .spotifyOfficial,
                title: tr("Official Spotify (macOS)", "Spotify oficial (macOS)"),
                version: installedSpotifyOfficialVersion.map { tr("Installed v\($0) · Open official site", "Instalada v\($0) · Abrir web oficial") } ?? tr("Official macOS download", "Descarga oficial macOS"),
                summary: tr("Opens the official Spotify download page for macOS (can run as a hidden audio receiver for Spontrol).", "Abre la página oficial de Spotify para descargar su app de macOS (puede actuar como receptor de audio oculto para Spontrol)."),
                sourceName: "spotify.com",
                sizeText: tr("~170 MB (per official site)", "~170 MB (según web oficial)"),
                destinationNote: destinationPath(forAppName: "Spotify.app"),
                downloadURL: nil,
                installKind: .openExternalURL(spotifyURL)
            )

        case .infuse:
            let appStoreURL = URL(string: "macappstore://apps.apple.com/app/id1136220934")!
            let versionLabel = availableUpdates[.infuse].map { tr("v\($0) available on App Store", "v\($0) disponible en App Store") }
                ?? installedInfuseVersion.map { tr("Installed v\($0) · Open App Store page", "Instalada v\($0) · Abrir ficha App Store") }
                ?? tr("Latest version on Mac App Store", "Última versión en Mac App Store")
            pendingConfirmation = PendingPackageConfirmation(
                id: "infuse-store",
                packageID: .infuse,
                title: "Infuse (Mac App Store)",
                version: versionLabel,
                summary: tr("Opens the official Infuse page in the Mac App Store to install or update it.", "Abre la ficha oficial de Infuse en el Mac App Store para instalarlo o actualizarlo."),
                sourceName: "Mac App Store (apps.apple.com)",
                sizeText: tr("~150 MB (managed by App Store)", "~150 MB (gestionado por App Store)"),
                destinationNote: tr("Managed by Mac App Store", "Gestionado por Mac App Store"),
                downloadURL: nil,
                installKind: .openExternalURL(appStoreURL)
            )

        case .steam:
            busyStatusText = tr("Checking official Steam installer…", "Consultando instalador oficial de Steam…")
            let steamURL = URL(string: "https://cdn.fastly.steamstatic.com/client/installer/steam.dmg")!
            let sizeText = await fetchRemoteSizeString(for: steamURL) ?? tr("~4 MB (web installer)", "~4 MB (instalador web)")
            pendingConfirmation = PendingPackageConfirmation(
                id: "steam-dmg",
                packageID: .steam,
                title: "Steam (Big Picture)",
                version: installedSteamVersion.map { tr("Installed v\($0) · Reinstall/Update", "Instalado v\($0) · Reinstalar/Actualizar") } ?? tr("Official macOS installer", "Instalador oficial macOS"),
                summary: tr("Downloads and installs Steam.app to launch games in Big Picture mode with direct passthrough.", "Descarga e instala Steam.app para lanzar juegos en modo Big Picture con passthrough directo."),
                sourceName: "Valve CDN (steamstatic.com)",
                sizeText: sizeText,
                destinationNote: destinationPath(forAppName: "Steam.app"),
                downloadURL: steamURL,
                installKind: .directArchiveInstall(targetAppName: "Steam.app", quitBundleIDFirst: "com.valvesoftware.steam")
            )

        case .youtubeTV:
            if isIntegratedYouTubeInstalled {
                pendingConfirmation = PendingPackageConfirmation(
                    id: "youtube-integrated-remove",
                    packageID: .youtubeTV,
                    title: tr("Disable Integrated YouTube", "Desactivar YouTube Integrado"),
                    version: tr("Slumber web module", "Módulo web de Slumber"),
                    summary: tr("Disables the Integrated YouTube engine (WKWebView). You can re-enable it here anytime or use VacuumTube.", "Desactiva el motor YouTube Integrado (WKWebView). Podrás volver a instalarlo aquí cuando quieras o usar VacuumTube."),
                    sourceName: tr("Optional Slumber module", "Módulo opcional de Slumber"),
                    sizeText: "0 MB",
                    destinationNote: tr("Local Slumber preference", "Preferencia local de Slumber"),
                    downloadURL: nil,
                    installKind: .setIntegratedYouTube(installed: false)
                )
            } else {
                pendingConfirmation = PendingPackageConfirmation(
                    id: "youtube-integrated-install",
                    packageID: .youtubeTV,
                    title: tr("Install Integrated YouTube + AdBlock", "Instalar YouTube Integrado + AdBlock"),
                    version: tr("Optional web module (WKWebView)", "Módulo web opcional (WKWebView)"),
                    summary: tr("Enables the built-in YouTube TV player with WebKit ad blocking. Not enabled out of the box until you choose it.", "Activa el reproductor integrado de YouTube TV con bloqueo de anuncios WebKit. No viene preinstalado de fábrica hasta que tú lo eliges."),
                    sourceName: tr("Native macOS WebKit (Slumber)", "WebKit nativo de macOS (Slumber)"),
                    sizeText: tr("0 MB extra download", "0 MB de descarga extra"),
                    destinationNote: tr("Internal Slumber module", "Módulo interno de Slumber"),
                    downloadURL: nil,
                    installKind: .setIntegratedYouTube(installed: true)
                )
            }
        }
    }

    func confirmPendingInstall() async {
        guard let confirmation = pendingConfirmation else { return }
        pendingConfirmation = nil

        switch confirmation.installKind {
        case .openExternalURL(let url):
            NSWorkspace.shared.open(url)
            statusBanner = tr("Opening \(confirmation.sourceName)…", "Abriendo \(confirmation.sourceName)…")

        case .setIntegratedYouTube(let installed):
            setIntegratedYouTubeInstalled(installed, notify: true)
            statusBanner = installed
                ? tr("Integrated YouTube enabled (0 MB extra).", "YouTube Integrado activado (0 MB extra).")
                : tr("Integrated YouTube disabled.", "YouTube Integrado desactivado.")
            if installed {
                onPackageInstalled?(.youtubeTV)
            }

        case .uninstall(let appURL):
            await uninstall(appURL: appURL, packageID: confirmation.packageID, deletingData: removalDeletesData)

        case .directArchiveInstall(let targetAppName, let quitBundleID):
            guard let downloadURL = confirmation.downloadURL else { return }
            let previousBuild = installedBuild(of: confirmation.packageID)
            let wasInstalled = installedAppURL(for: confirmation.packageID) != nil
            await downloadAndInstall(
                url: downloadURL,
                packageID: confirmation.packageID,
                title: confirmation.title,
                targetAppName: targetAppName,
                quitBundleIDFirst: quitBundleID,
                sha256: confirmation.sha256
            )
            rememberReleaseVersion(confirmation.releaseVersion, of: confirmation.packageID, previousBuild: previousBuild)
            refreshLocalStatus()
            let succeeded: Bool = switch confirmation.packageID {
            case .vacuumTube: installedVacuumTubeVersion != nil
            case .spontrol: installedSpontrolVersion != nil
            case .spotifast: installedSpotifastVersion != nil
            case .spotifyOfficial: installedSpotifyOfficialVersion != nil
            case .plexHTPC: installedPlexHTPCVersion != nil
            case .steam: installedSteamVersion != nil
            case .infuse: installedInfuseVersion != nil
            case .plexMediaServer: installedPlexServerVersion != nil
            case .youtubeTV: isIntegratedYouTubeInstalled
            case .kodi, .moonlight, .retroarch, .pcsx2, .armsx2, .melonds: installedHubPackages[confirmation.packageID] != nil
            }
            refreshDiskUsage()
            if succeeded {
                // Installing it again is asking for it; an update is not.
                if !wasInstalled, let url = installedAppURL(for: confirmation.packageID),
                   let bundleID = Bundle(url: url)?.bundleIdentifier {
                    _ = onRestoreHubApp?(bundleID)
                }
                onPackageInstalled?(confirmation.packageID)
            }
        }
    }

    // MARK: - Uninstall

    /// The app bundle that "Remove" would move to the Trash, wherever the user keeps it, or `nil` when it is not installed.
    func removableAppURL(for packageID: ManagedPackageID) -> URL? {
        Self.removableAppURL(for: packageID, hubPackages: installedHubPackages, customDir: customInstallDirectoryPath)
    }

    private nonisolated static func removableAppURL(
        for packageID: ManagedPackageID, hubPackages: [ManagedPackageID: InstalledHubPackage], customDir: String?
    ) -> URL? {
        installedAppURL(for: packageID, hubPackages: hubPackages, customDir: customDir)
            .flatMap { $0.path.hasPrefix("/System/") ? nil : $0 }
    }

    private func installedAppURL(for packageID: ManagedPackageID) -> URL? {
        Self.installedAppURL(for: packageID, hubPackages: installedHubPackages, customDir: customInstallDirectoryPath)
    }

    private nonisolated static func installedAppURL(
        for packageID: ManagedPackageID, hubPackages: [ManagedPackageID: InstalledHubPackage], customDir: String?
    ) -> URL? {
        func app(_ bundleID: String, _ name: String) -> URL? {
            AppLauncherService.resolvedAppURL(bundleIDs: [bundleID], appBundleName: name, customInstallDirectory: customDir)
        }
        return switch packageID {
        case .plexHTPC: app(AppLauncherService.plexHTPCBundleID, "Plex HTPC.app")
        case .plexMediaServer: app(AppLauncherService.plexServerBundleID, "Plex Media Server.app")
        case .vacuumTube: AppLauncherService.resolvedVacuumTubeAppURL(customInstallDirectory: customDir)
        case .spontrol: app(AppLauncherService.spontrolBundleID, "Spontrol.app")
        case .spotifast: app(AppLauncherService.spotifastBundleID, "Spotifast.app")
        case .spotifyOfficial: app(AppLauncherService.spotifyBundleID, "Spotify.app")
        case .infuse: app("com.firecore.infuse", "Infuse.app")
        case .steam: app("com.valvesoftware.steam", "Steam.app")
        case .youtubeTV: nil
        case .kodi, .moonlight, .retroarch, .pcsx2, .armsx2, .melonds:
            hubPackages[packageID].map { URL(fileURLWithPath: $0.path) }
        }
    }

    /// Measures every installed package off the main thread; each size appears as soon as it is known.
    func refreshDiskUsage() {
        diskUsageTask?.cancel()
        let apps = ManagedPackageID.allCases.compactMap { id in installedAppURL(for: id).map { (id, $0) } }
        let customPaths = customApps.map(\.appPath)
        let installed = Set(apps.map(\.0))
        diskUsage = diskUsage.filter { installed.contains($0.key) }
        let measures = apps.map { id, url in
            (id, Task.detached(priority: .utility) {
                PackageDiskUsage(
                    app: PackageDiskUsage.size(of: url),
                    data: PackageDataLocations.existing(for: id).reduce(0) { $0 + PackageDiskUsage.size(of: $1) }
                )
            })
        }
        let customMeasures = customPaths.map { path in
            (path, Task.detached(priority: .utility) { PackageDiskUsage.size(of: URL(fileURLWithPath: path)) })
        }
        diskUsageTask = Task {
            for (id, measure) in measures {
                let usage = await measure.value
                guard !Task.isCancelled else { return }
                diskUsage[id] = usage
            }
            for (path, measure) in customMeasures {
                let size = await measure.value
                guard !Task.isCancelled else { return }
                customAppSizes[path] = size
            }
        }
    }

    /// Asks before removing: sets `pendingConfirmation`, which the same modal as installs shows.
    func prepareRemoval(_ packageID: ManagedPackageID) {
        guard !isBusy, pendingConfirmation == nil, let url = removableAppURL(for: packageID) else { return }
        let name = url.deletingPathExtension().lastPathComponent
        let note = tr(
            "It goes to the Trash, so you can still recover it. The space is freed when you empty the Trash.",
            "Va a la Papelera, así que aún puedes recuperarlo. El espacio se libera al vaciar la Papelera."
        )
        removalDeletesData = false
        if diskUsage[packageID] == nil { refreshDiskUsage() }
        pendingConfirmation = PendingPackageConfirmation(
            id: "remove-\(packageID.rawValue)",
            packageID: packageID,
            title: tr("Remove \(name)", "Borrar \(name)"),
            version: Self.installedVersion(atAppPath: url.path).map { "v\($0)" } ?? "—",
            summary: note,
            sourceName: "",
            sizeText: "",
            destinationNote: url.path,
            downloadURL: nil,
            installKind: .uninstall(appURL: url)
        )
    }

    private func uninstall(appURL: URL, packageID: ManagedPackageID, deletingData: Bool) async {
        isBusy = true
        let name = appURL.deletingPathExtension().lastPathComponent
        busyStatusText = tr("Removing \(name)…", "Borrando \(name)…")
        defer {
            isBusy = false
            busyStatusText = ""
        }

        if let bundleID = Bundle(url: appURL)?.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            running.forEach(AppLauncherService.requestQuit)
            if !running.isEmpty {
                try? await Task.sleep(for: .milliseconds(900))
            }
            if deletingData {
                // An open app would write its settings again, or lose a save halfway.
                for _ in 0..<40 where !running.allSatisfy(\.isTerminated) {
                    try? await Task.sleep(for: .milliseconds(250))
                }
                guard running.allSatisfy(\.isTerminated) else {
                    statusBanner = tr(
                        "\(name) is still open, so nothing was deleted. Quit it and try again.",
                        "\(name) sigue abierta, así que no se ha borrado nada. Ciérrala y prueba otra vez."
                    )
                    return
                }
            }
        }

        do {
            try FileManager.default.trashItem(at: appURL, resultingItemURL: nil)
            availableUpdates.removeValue(forKey: packageID)
            if !deletingData {
                statusBanner = tr("\(name) moved to the Trash. Its settings are kept.", "\(name) movida a la Papelera. Se conservan sus ajustes.")
            } else if trashData(of: packageID) {
                statusBanner = tr("\(name) and all its data moved to the Trash.", "\(name) y todos sus datos movidos a la Papelera.")
            } else {
                statusBanner = tr(
                    "\(name) moved to the Trash, but macOS kept some of its data.",
                    "\(name) movida a la Papelera, pero macOS no dejó borrar parte de sus datos."
                )
            }
        } catch {
            // App Store apps (Infuse) belong to the system: Finder can remove them, Slumber cannot.
            NSWorkspace.shared.activateFileViewerSelecting([appURL])
            statusBanner = tr(
                "macOS didn't let Slumber remove \(name). Delete it from the Finder window that just opened.",
                "macOS no dejó que Slumber borrara \(name). Bórrala desde la ventana del Finder que se acaba de abrir."
            )
        }
        refreshLocalStatus()
        refreshDiskUsage()
        onAppsChanged?()
    }

    /// `false` when something could not be moved to the Trash.
    private func trashData(of packageID: ManagedPackageID) -> Bool {
        var succeeded = true
        for url in PackageDataLocations.existing(for: packageID) {
            do { try FileManager.default.trashItem(at: url, resultingItemURL: nil) } catch { succeeded = false }
        }
        // macOS keeps preferences in memory and would write them back.
        PackageDataLocations.bundleIDs(for: packageID).forEach(UserDefaults.standard.removePersistentDomain(forName:))
        return succeeded
    }

    func cancelPendingInstall() {
        pendingConfirmation = nil
    }

    // MARK: - Plex Media Server Actions (used from Plex HTPC Options in the Hub)

    func togglePlexMediaServer() {
        refreshLocalStatus()
        if isPlexServerRunning {
            stopPlexMediaServer()
        } else {
            startPlexMediaServer()
        }
    }

    func stopPlexMediaServer() {
        let running = NSRunningApplication.runningApplications(
            withBundleIdentifier: AppLauncherService.plexServerBundleID
        )
        guard !running.isEmpty else {
            refreshLocalStatus()
            plexLibraries = []
            statusBanner = tr("Plex Media Server is already stopped.", "Plex Media Server ya está apagado.")
            return
        }

        for app in running {
            app.terminate()
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            // If it is still running after terminate(), force a clean shutdown
            let stillRunning = NSRunningApplication.runningApplications(
                withBundleIdentifier: AppLauncherService.plexServerBundleID
            )
            for app in stillRunning {
                app.forceTerminate()
            }
            try? await Task.sleep(for: .milliseconds(400))
            refreshLocalStatus()
            plexLibraries = []
            statusBanner = tr("Plex Media Server stopped.", "Plex Media Server apagado.")
        }
    }

    func startPlexMediaServer() {
        guard let serverURL = AppLauncherService.resolvedAppURL(
            bundleIDs: [AppLauncherService.plexServerBundleID],
            appBundleName: "Plex Media Server.app",
            customInstallDirectory: customInstallDirectoryPath
        ) else {
            statusBanner = tr("Plex Media Server is not installed.", "Plex Media Server no está instalado.")
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-g", "-a", serverURL.path]
        try? process.run()

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            refreshLocalStatus()
            await loadPlexLibraries()
            statusBanner = tr("Plex Media Server started in background.", "Plex Media Server iniciado en segundo plano.")
        }
    }

    func loadPlexLibraries() async {
        let running = !NSRunningApplication.runningApplications(
            withBundleIdentifier: AppLauncherService.plexServerBundleID
        ).isEmpty
        if isPlexServerRunning != running {
            isPlexServerRunning = running
        }
        guard isPlexServerRunning else {
            if !plexLibraries.isEmpty { plexLibraries = [] }
            return
        }

        isLoadingPlexLibraries = true
        defer { isLoadingPlexLibraries = false }

        let token = await Task.detached(priority: .userInitiated) {
            Self.readLocalPlexToken()
        }.value
        guard let sectionsURL = URL(string: "http://127.0.0.1:32400/library/sections") else { return }
        var request = URLRequest(url: sectionsURL)
        request.timeoutInterval = 5
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let container = root["MediaContainer"] as? [String: Any],
                  let directories = container["Directory"] as? [[String: Any]] else {
                plexLibraries = []
                return
            }

            var loaded: [PlexLibrarySection] = []
            for dir in directories {
                guard let key = dir["key"] as? String,
                      let title = dir["title"] as? String else { continue }
                let type = dir["type"] as? String ?? "folder"
                let count = await fetchPlexLibraryItemCount(sectionKey: key, token: token)
                loaded.append(PlexLibrarySection(id: key, title: title, type: type, itemCount: count))
            }
            plexLibraries = loaded
        } catch {
            plexLibraries = []
        }
    }

    private func fetchPlexLibraryItemCount(sectionKey: String, token: String?) async -> Int {
        guard let url = URL(
            string: "http://127.0.0.1:32400/library/sections/\(sectionKey)/all?X-Plex-Container-Start=0&X-Plex-Container-Size=0"
        ) else {
            return 0
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 4
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        }

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let container = root["MediaContainer"] as? [String: Any] else {
            return 0
        }

        if let totalSize = container["totalSize"] as? Int {
            return totalSize
        }
        if let size = container["size"] as? Int {
            return size
        }
        return 0
    }

    func refreshPlexLibraries() async {
        refreshLocalStatus()
        if !isPlexServerRunning {
            startPlexMediaServer()
            try? await Task.sleep(for: .seconds(2))
        }

        guard let url = URL(string: "http://127.0.0.1:32400/library/sections/all/refresh") else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        let token = await Task.detached(priority: .userInitiated) {
            Self.readLocalPlexToken()
        }.value
        if let token {
            request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        }

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                statusBanner = tr("Refreshing Plex libraries…", "Bibliotecas de Plex actualizándose…")
                try? await Task.sleep(for: .milliseconds(900))
                await loadPlexLibraries()
            } else if let http = response as? HTTPURLResponse, http.statusCode == 401 {
                statusBanner = tr("Plex Server requested authentication. Sign in once inside Plex Media Server.", "Plex Server pidió autenticación. Inicia sesión una vez en Plex Media Server.")
            } else {
                statusBanner = tr("No confirmation received from local Plex server (port 32400).", "No se recibió confirmación del servidor local de Plex (puerto 32400).")
            }
        } catch {
            statusBanner = tr("Could not connect to local Plex Media Server.", "No se pudo conectar con Plex Media Server local.")
        }
    }

    // MARK: - Custom User Apps

    func addCustomAppWithPanel() {
        let panel = NSOpenPanel()
        panel.title = tr("Add Application to Slumber", "Añadir aplicación a Slumber")
        panel.message = tr("Select an application (.app) to add it to Slumber's main grid.", "Selecciona una aplicación (.app) para añadirla a la cuadrícula principal de Slumber.")
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }

        let bundle = Bundle(url: selectedURL)
        let bundleID = bundle?.bundleIdentifier
        let rawName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? selectedURL.deletingPathExtension().lastPathComponent

        if Self.isPlexMediaServerApp(bundleID: bundleID, path: selectedURL.path) {
            statusBanner = tr("Plex Media Server is not added to the Hub: start and stop it from Plex HTPC Options (View -).", "Plex Media Server no se añade al Hub: inícialo y apágalo desde Opciones (View -) de Plex HTPC.")
            return
        }

        if let bundleID, let name = onRestoreHubApp?(bundleID) {
            statusBanner = tr("\(name) is back on the Hub.", "\(name) vuelve a estar en el Hub.")
            return
        }

        if customApps.contains(where: { $0.appPath == selectedURL.path }) {
            statusBanner = tr("\(rawName) is already added in Slumber.", "\(rawName) ya está añadida en Slumber.")
            return
        }

        let newApp = CustomHubApp(
            id: UUID().uuidString,
            name: rawName,
            bundleIdentifier: bundleID,
            appPath: selectedURL.path
        )
        customApps.append(newApp)
        saveCustomApps()
        onAppsChanged?()
        statusBanner = tr("\(rawName) added to main Hub.", "\(rawName) añadida al Hub principal.")
    }

    func removeCustomApp(id: String) {
        if let removed = customApps.first(where: { $0.id == id }) {
            customApps.removeAll(where: { $0.id == id })
            saveCustomApps()
            onAppsChanged?()
            statusBanner = tr("\(removed.name) removed from Hub.", "\(removed.name) eliminada del Hub.")
        }
    }

    @discardableResult
    func replaceCustomApps(_ importedApps: [CustomHubApp]) -> (imported: Int, skippedMissing: Int) {
        let valid = importedApps.filter {
            FileManager.default.fileExists(atPath: $0.appPath)
                && !Self.isPlexMediaServerApp(bundleID: $0.bundleIdentifier, path: $0.appPath)
        }
        let skipped = importedApps.count - valid.count
        customApps = valid
        saveCustomApps()
        onAppsChanged?()
        return (valid.count, skipped)
    }

    /// GitHub reports release assets as "sha256:<hex>".
    private static func githubDigest(_ asset: [String: Any]) -> String? {
        guard let digest = asset["digest"] as? String, digest.hasPrefix("sha256:") else { return nil }
        return String(digest.dropFirst("sha256:".count))
    }

    private func fetchSpotifastRelease() async -> (version: String, url: URL, sizeBytes: Int64?, sha256: String?)? {
        guard let apiURL = URL(string: "https://api.github.com/repos/crmne/spotifast/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Slumber-macOS", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = root["assets"] as? [[String: Any]] else {
            return nil
        }

        let tag = ((root["tag_name"] as? String) ?? "latest").trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let preferredAsset = assets.first(where: { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return (name.contains("arm64") || name.contains("aarch64")) && name.hasSuffix(".dmg")
        }) ?? assets.first(where: { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.contains("universal") && name.hasSuffix(".dmg")
        }) ?? assets.first(where: { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.hasSuffix(".dmg")
        })

        guard let asset = preferredAsset,
              let urlString = asset["browser_download_url"] as? String,
              let url = URL(string: urlString) else {
            return nil
        }
        let sizeBytes = (asset["size"] as? NSNumber)?.int64Value
        return (version: tag, url: url, sizeBytes: sizeBytes, sha256: Self.githubDigest(asset))
    }

    private func fetchSpontrolRelease() async -> (version: String, url: URL, sizeBytes: Int64?, sha256: String?)? {
        guard let apiURL = URL(string: "https://api.github.com/repos/111wad/Spontrol/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Slumber-macOS", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = root["tag_name"] as? String,
              let assets = root["assets"] as? [[String: Any]] else {
            return nil
        }
        let asset = [".zip", ".dmg"].lazy.compactMap { suffix in
            assets.first { ($0["name"] as? String ?? "").lowercased().hasSuffix(suffix) }
        }.first
        guard let asset,
              let urlString = asset["browser_download_url"] as? String,
              let url = URL(string: urlString) else {
            return nil
        }
        return (tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")), url, (asset["size"] as? NSNumber)?.int64Value, Self.githubDigest(asset))
    }

    private func prepareSpontrolRelease() async {
        guard let release = await fetchSpontrolRelease() else {
            statusBanner = tr(
                "Spontrol has no published release yet. Build it from its project and copy Spontrol.app to /Applications.",
                "Spontrol aún no tiene ninguna release publicada. Compílala desde su proyecto y copia Spontrol.app a /Applications."
            )
            return
        }
        let sizeText = release.sizeBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
            ?? tr("Unknown size", "Tamaño desconocido")
        pendingConfirmation = PendingPackageConfirmation(
            id: "spontrol-\(release.version)",
            packageID: .spontrol,
            title: "Spontrol",
            version: installedSpontrolVersion.map { tr("v\(release.version) (installed: v\($0))", "v\(release.version) (instalada: v\($0))") } ?? "v\(release.version)",
            summary: tr("Controller-first Spotify app, for Spotify Free and Premium.", "App de Spotify pensada para mando, con Spotify Free y Premium."),
            sourceName: "GitHub (111wad/Spontrol)",
            sizeText: sizeText,
            destinationNote: destinationPath(forAppName: "Spontrol.app"),
            downloadURL: release.url,
            installKind: .directArchiveInstall(targetAppName: "Spontrol.app", quitBundleIDFirst: AppLauncherService.spontrolBundleID),
            sha256: release.sha256
        )
    }

    private func prepareSpotifastRelease() async {
        let fallbackURL = URL(string: "https://github.com/crmne/spotifast/releases/latest")!
        if let release = await fetchSpotifastRelease() {
            let sizeText: String
            if let bytes = release.sizeBytes {
                sizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            } else {
                sizeText = await fetchRemoteSizeString(for: release.url) ?? tr("Unknown size", "Tamaño desconocido")
            }
            let versionLabel = installedSpotifastVersion.map { tr("v\(release.version) (installed: v\($0))", "v\(release.version) (instalada: v\($0))") } ?? "v\(release.version)"
            pendingConfirmation = PendingPackageConfirmation(
                id: "spotifast-\(release.version)",
                packageID: .spotifast,
                title: tr("Spotifast (Rust Spotify Client)", "Spotifast (Cliente Spotify Rust)"),
                version: versionLabel,
                summary: tr("Lightweight librespot-based Spotify client (requires Premium). Can run hidden as the audio receiver for Spontrol.", "Cliente ligero de Spotify basado en librespot (requiere Premium). Puede ejecutarse oculto como receptor de audio de Spontrol."),
                sourceName: "GitHub (crmne/spotifast)",
                sizeText: sizeText,
                destinationNote: destinationPath(forAppName: "Spotifast.app"),
                downloadURL: release.url,
                installKind: .directArchiveInstall(
                    targetAppName: "Spotifast.app",
                    quitBundleIDFirst: AppLauncherService.spotifastBundleID
                ),
                sha256: release.sha256
            )
            return
        }

        pendingConfirmation = PendingPackageConfirmation(
            id: "spotifast-web",
            packageID: .spotifast,
            title: "Spotifast (GitHub Releases)",
            version: installedSpotifastVersion.map { tr("Installed v\($0) · Open GitHub", "Instalada v\($0) · Abrir GitHub") } ?? tr("Latest release", "Última versión"),
            summary: tr("Opens official Spotifast downloads on GitHub.", "Abre las descargas oficiales de Spotifast en GitHub."),
            sourceName: "github.com/crmne/spotifast",
            sizeText: tr("Per release", "Según release"),
            destinationNote: destinationPath(forAppName: "Spotifast.app"),
            downloadURL: nil,
            installKind: .openExternalURL(fallbackURL)
        )
    }

    private func fetchHubPackageRelease(_ app: HubPackageApp) async -> (version: String, url: URL, sha256: String?)? {
        switch app.source {
        case .cask(let token):
            guard let cask = await HomebrewCask.fetch(token) else { return nil }
            // Kodi's cask calls it "21.3-Omega"; the app itself only says 21.3.
            return (Self.shortVersionString(cask.version), cask.url, cask.sha256)

        case .github(let repo, let tagPrefix, let assetSuffix):
            var path = "releases/latest"
            if let tagPrefix {
                guard let refs = await Self.fetchGitHub("repos/\(repo)/git/matching-refs/tags/\(tagPrefix)") as? [[String: Any]] else {
                    return nil
                }
                let versions = refs
                    .compactMap { ($0["ref"] as? String)?.components(separatedBy: "/").last?.dropFirst(tagPrefix.count) }
                    .map(String.init)
                    .filter(Self.isPlainVersion)
                guard let newest = versions.max(by: { Self.isRemoteVersionNewer(remote: $1, local: $0) }) else { return nil }
                path = "releases/tags/\(tagPrefix)\(newest)"
            }
            guard let release = await Self.fetchGitHub("repos/\(repo)/\(path)") as? [String: Any],
                  let tag = release["tag_name"] as? String,
                  let assets = release["assets"] as? [[String: Any]],
                  let asset = assets.first(where: { ($0["name"] as? String ?? "").lowercased().hasSuffix(assetSuffix) }),
                  let url = (asset["browser_download_url"] as? String).flatMap(URL.init(string:)) else { return nil }
            let version = tag.dropFirst(tagPrefix?.count ?? 0).trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            return (version, url, Self.githubDigest(asset))
        }
    }

    private static func fetchGitHub(_ path: String) async -> Any? {
        guard let url = URL(string: "https://api.github.com/\(path)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Slumber-macOS", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    // MARK: Versions of apps that only carry a build name

    /// ARMSX2 only says "6190deb" in its bundle, so the version Slumber installed is remembered next to that name.
    private nonisolated static let releaseVersionsKey = "slumber.packageReleaseVersions"

    /// "2.8.2", and not a build name such as "6190deb".
    private nonisolated static func isPlainVersion(_ version: String) -> Bool {
        version.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { Int($0) != nil }
    }

    /// Kodi writes "21.3." in the bundle and PCSX2 "v2.8.2".
    private nonisolated static func hubPackageVersion(fromBundle raw: String, packageID: ManagedPackageID) -> String {
        let version = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".vV"))
        guard !isPlainVersion(version),
              let saved = UserDefaults.standard.dictionary(forKey: releaseVersionsKey)?[packageID.rawValue] as? [String: String],
              saved["build"] == raw, let release = saved["version"] else { return version }
        return release
    }

    private func installedBuild(of packageID: ManagedPackageID) -> String? {
        guard let app = HubPackageApp.app(for: packageID),
              let url = AppLauncherService.resolvedAppURL(
                  bundleIDs: app.bundleIDs,
                  appBundleName: app.appBundleName,
                  customInstallDirectory: customInstallDirectoryPath
              ) else { return nil }
        return Self.installedVersion(atAppPath: url.path)
    }

    /// Only when the build on disk changed, so a failed install is not taken for the new version.
    private func rememberReleaseVersion(_ version: String?, of packageID: ManagedPackageID, previousBuild: String?) {
        guard let version, let build = installedBuild(of: packageID), build != previousBuild else { return }
        var saved = UserDefaults.standard.dictionary(forKey: Self.releaseVersionsKey) ?? [:]
        saved[packageID.rawValue] = ["build": build, "version": version]
        UserDefaults.standard.set(saved, forKey: Self.releaseVersionsKey)
    }

    private func prepareHubPackageRelease(_ app: HubPackageApp) async {
        guard let release = await fetchHubPackageRelease(app) else {
            statusBanner = tr("Could not fetch the official \(app.name) download.", "No se pudo consultar la descarga oficial de \(app.name).")
            return
        }
        let installed = installedHubPackages[app.packageID]
        let version = release.version
        let sizeText = await fetchRemoteSizeString(for: release.url) ?? tr("Unknown size", "Tamaño desconocido")
        pendingConfirmation = PendingPackageConfirmation(
            id: "\(app.id)-\(version)",
            packageID: app.packageID,
            title: app.name,
            version: installed.map { tr("v\(version) (installed: v\($0.version))", "v\(version) (instalada: v\($0.version))") } ?? "v\(version)",
            summary: app.summary,
            sourceName: app.sourceName,
            sizeText: sizeText,
            destinationNote: destinationPath(forAppName: app.appBundleName),
            downloadURL: release.url,
            installKind: .directArchiveInstall(targetAppName: app.appBundleName, quitBundleIDFirst: installed?.bundleID ?? app.bundleIDs[0]),
            sha256: release.sha256,
            releaseVersion: version
        )
    }

    // MARK: - Private Network & Install Implementation

    /// Gets the official direct Plex HTPC URL (`downloads.plex.tv/htpc/.../PlexHTPC-...-universal.zip`),
    /// avoiding confusion with `7.json` (which points to Plex desktop).
    private func fetchPlexHTPCRelease() async -> HomebrewCask? {
        guard let cask = await HomebrewCask.fetch("plex-htpc"), cask.url.path.lowercased().contains("htpc") else { return nil }
        return cask
    }

    private func preparePlexHTPCRelease() async {
        guard let release = await fetchPlexHTPCRelease() else {
            statusBanner = tr("Could not fetch official Plex HTPC download.", "No se pudo consultar la descarga oficial de Plex HTPC.")
            return
        }

        let sizeText = await fetchRemoteSizeString(for: release.url) ?? tr("Unknown size", "Tamaño desconocido")
        let versionLabel: String = if let installed = installedPlexHTPCVersion {
            tr("v\(release.version) (installed: v\(installed))", "v\(release.version) (instalada: v\(installed))")
        } else {
            "v\(release.version)"
        }

        pendingConfirmation = PendingPackageConfirmation(
            id: "plexHTPC-\(release.version)",
            packageID: .plexHTPC,
            title: "Plex HTPC",
            version: versionLabel,
            summary: tr("Official Plex HTPC (Home Theater PC) app with native gamepad support for TV/couch use.", "App oficial Plex HTPC (Home Theater PC) con soporte nativo de mando para TV/salón."),
            sourceName: release.url.host ?? "downloads.plex.tv",
            sizeText: sizeText,
            destinationNote: destinationPath(forAppName: "Plex HTPC.app"),
            downloadURL: release.url,
            installKind: .directArchiveInstall(
                targetAppName: "Plex HTPC.app",
                quitBundleIDFirst: AppLauncherService.plexHTPCBundleID
            ),
            sha256: release.sha256
        )
    }

    private func fetchVacuumTubeRelease() async -> (version: String, url: URL, sizeBytes: Int64?, sha256: String?)? {
        guard let apiURL = URL(string: "https://api.github.com/repos/shy1132/VacuumTube/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Slumber-macOS", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = root["assets"] as? [[String: Any]] else {
            return nil
        }

        let tag = ((root["tag_name"] as? String) ?? "latest").trimmingCharacters(in: CharacterSet(charactersIn: "vV"))

        // Strict macOS Apple Silicon priority: .dmg first (macOS only), always skipping "Portable" (Windows) or Linux builds
        let preferredAsset = assets.first(where: { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.contains("arm64") && name.hasSuffix(".dmg")
        }) ?? assets.first(where: { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.contains("universal") && name.hasSuffix(".dmg")
        }) ?? assets.first(where: { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.hasSuffix(".dmg")
        }) ?? assets.first(where: { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.contains("arm64")
                && name.hasSuffix(".zip")
                && !name.contains("portable")
                && !name.contains("win")
                && !name.contains("linux")
        })

        guard let urlString = preferredAsset?["browser_download_url"] as? String,
              let url = URL(string: urlString) else {
            return nil
        }

        let sizeBytes = (preferredAsset?["size"] as? NSNumber)?.int64Value
        return (version: tag, url: url, sizeBytes: sizeBytes, sha256: preferredAsset.flatMap(Self.githubDigest))
    }

    private func prepareVacuumTubeRelease() async {
        guard let release = await fetchVacuumTubeRelease() else {
            statusBanner = tr("Could not fetch ARM64 VacuumTube release on GitHub.", "No se pudo consultar la release ARM64 de VacuumTube en GitHub.")
            return
        }

        let sizeText: String = if let bytes = release.sizeBytes, bytes > 0 {
            ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        } else {
            await fetchRemoteSizeString(for: release.url) ?? tr("Unknown size", "Tamaño desconocido")
        }

        let versionLabel: String = if let installed = installedVacuumTubeVersion {
            tr("v\(release.version) (installed: v\(installed))", "v\(release.version) (instalada: v\(installed))")
        } else {
            "v\(release.version)"
        }

        pendingConfirmation = PendingPackageConfirmation(
            id: "vacuumTube-\(release.version)",
            packageID: .vacuumTube,
            title: "VacuumTube (YouTube TV + AdBlock + SponsorBlock)",
            version: versionLabel,
            summary: tr("Open-source YouTube TV client with AdBlock, SponsorBlock, DeArrow, and native gamepad support. (GitHub app: macOS may ask to approve it once in Privacy & Security).", "Cliente open-source de YouTube TV con AdBlock, SponsorBlock, DeArrow y mando nativo. (App de GitHub: la primera vez macOS puede pedir aprobarla en Privacidad y seguridad)."),
            sourceName: "GitHub (shy1132/VacuumTube)",
            sizeText: sizeText,
            destinationNote: destinationPath(forAppName: "VacuumTube.app"),
            downloadURL: release.url,
            installKind: .directArchiveInstall(
                targetAppName: "VacuumTube.app",
                quitBundleIDFirst: AppLauncherService.resolvedVacuumTubeAppURL(customInstallDirectory: customInstallDirectoryPath)
                    .flatMap { Bundle(url: $0)?.bundleIdentifier } ?? AppLauncherService.vacuumTubeBundleID
            ),
            sha256: release.sha256
        )
    }

    private func preparePlexRelease(
        packageID: ManagedPackageID,
        manifestURL: URL,
        title: String,
        summary: String,
        targetAppName: String,
        quitBundleIDFirst: String?
    ) async {
        do {
            let (data, _) = try await URLSession.shared.data(from: manifestURL)
            guard let release = Self.parsePlexMacRelease(from: data) else {
                statusBanner = tr("No compatible macOS package found in the official Plex API.", "No se encontró un paquete compatible de macOS en la API oficial de Plex.")
                return
            }

            let sizeText = await fetchRemoteSizeString(for: release.url) ?? tr("Unknown size", "Tamaño desconocido")
            let currentVersion = packageID == .plexHTPC ? installedPlexHTPCVersion : installedPlexServerVersion
            let cleanRemote = Self.shortVersionString(release.version)
            let versionLabel: String = if let currentVersion {
                tr("v\(cleanRemote) (installed: v\(currentVersion))", "v\(cleanRemote) (instalada: v\(currentVersion))")
            } else {
                "v\(cleanRemote)"
            }

            pendingConfirmation = PendingPackageConfirmation(
                id: "\(packageID.rawValue)-\(release.version)",
                packageID: packageID,
                title: title,
                version: versionLabel,
                summary: summary,
                sourceName: release.url.host ?? "downloads.plex.tv",
                sizeText: sizeText,
                destinationNote: destinationPath(forAppName: targetAppName),
                downloadURL: release.url,
                installKind: .directArchiveInstall(
                    targetAppName: targetAppName,
                    quitBundleIDFirst: quitBundleIDFirst
                )
            )
        } catch {
            statusBanner = tr("Could not check \(title) download: \(error.localizedDescription)", "No se pudo consultar la descarga de \(title): \(error.localizedDescription)")
        }
    }

    private func downloadAndInstall(
        url: URL,
        packageID: ManagedPackageID,
        title: String,
        targetAppName: String,
        quitBundleIDFirst: String?,
        sha256: String?
    ) async {
        isBusy = true
        downloadProgress = 0
        downloadSpeedText = tr("Connecting…", "Conectando…")
        busyStatusText = tr("Downloading \(title)…", "Descargando \(title)…")

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("slumber-pkg-\(UUID().uuidString)", isDirectory: true)

        defer {
            canCancelDownload = false
            downloadTask = nil
            try? FileManager.default.removeItem(at: tempRoot)
            isBusy = false
            busyStatusText = ""
            downloadProgress = nil
            downloadSpeedText = nil
        }

        do {
            refreshInstallDirectoryStatus()
            let dirStatus = installDirectoryStatus
            guard dirStatus.isAvailable else {
                throw NSError(domain: "SlumberPackages", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: tr("Install folder is unavailable (external drive disconnected?): \(dirStatus.path)", "La carpeta de instalación no está disponible (¿disco externo desconectado?): \(dirStatus.path)")
                ])
            }
            guard dirStatus.isWritable else {
                throw NSError(domain: "SlumberPackages", code: 3, userInfo: [
                    NSLocalizedDescriptionKey: tr("No write permission in \(dirStatus.path).", "Sin permisos de escritura en \(dirStatus.path).")
                ])
            }
            if !FileManager.default.fileExists(atPath: dirStatus.path) {
                try FileManager.default.createDirectory(atPath: dirStatus.path, withIntermediateDirectories: true)
            }

            try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            let fileName = url.lastPathComponent.isEmpty ? "package.zip" : url.lastPathComponent
            let archiveURL = tempRoot.appendingPathComponent(fileName)

            let downloader = NativeFileDownloader(destinationURL: archiveURL, expectedSHA256: sha256) { [weak self] progress, written, expected, bytesPerSec in
                let mbPerSec = bytesPerSec / 1_048_576.0
                let dlText = ByteCountFormatter.string(fromByteCount: written, countStyle: .file)
                let speedText: String
                if expected > 0 {
                    let totalText = ByteCountFormatter.string(fromByteCount: expected, countStyle: .file)
                    speedText = String(format: "%.1f MB/s · %@ / %@", mbPerSec, dlText, totalText)
                } else {
                    speedText = String(format: "%.1f MB/s · %@", mbPerSec, dlText)
                }

                Task { @MainActor [weak self] in
                    self?.downloadProgress = progress
                    self?.downloadSpeedText = speedText
                }
            }

            let download = Task { try await downloader.start(from: url) }
            downloadTask = download
            canCancelDownload = true
            _ = try await download.value
            canCancelDownload = false
            try Task.checkCancellation()

            downloadProgress = nil
            downloadSpeedText = tr("Unpacking…", "Descomprimiendo…")
            let installDirPath = effectiveInstallDirectoryPath
            busyStatusText = tr("Installing \(title)…", "Instalando \(title)…")

            let payload = try await PackageInstaller.unpack(archiveURL, in: tempRoot, preferredAppName: targetAppName)

            // Only now, with the new version ready, close the running app.
            if let quitBundleIDFirst {
                let running = NSRunningApplication.runningApplications(withBundleIdentifier: quitBundleIDFirst)
                running.forEach(AppLauncherService.requestQuit)
                if !running.isEmpty {
                    try? await Task.sleep(for: .milliseconds(900))
                }
            }

            switch payload {
            case .app(let appURL):
                _ = try await PackageInstaller.install(app: appURL, as: targetAppName, into: effectiveInstallDirectoryURL)
                statusBanner = tr("\(title) installed successfully in \(installDirPath)!", "¡\(title) instalado correctamente en \(installDirPath)!")
            case .installer(let packageURL):
                downloadSpeedText = tr("Follow the steps in the macOS Installer window", "Sigue los pasos en la ventana del Instalador de macOS")
                busyStatusText = tr("Waiting for Installer to close…", "Esperando a que cierres el Instalador…")
                try await PackageInstaller.openInInstaller(packageURL)
                statusBanner = tr("Installer closed.", "Instalador cerrado.")
            }

            availableUpdates.removeValue(forKey: packageID)
            refreshLocalStatus()
            onAppsChanged?()
        } catch where error is CancellationError || (error as? URLError)?.code == .cancelled {
            statusBanner = tr("Download cancelled.", "Descarga cancelada.")
        } catch {
            statusBanner = tr("Error installing \(title): \(error.localizedDescription)", "Error instalando \(title): \(error.localizedDescription)")
        }
    }

    func cancelDownload() {
        guard canCancelDownload else { return }
        downloadTask?.cancel()
    }

    /// Temporary folders left behind when Slumber quits in the middle of an install.
    private nonisolated static func removeLeftoverDownloads() {
        let temp = FileManager.default.temporaryDirectory
        for url in (try? FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)) ?? []
        where url.lastPathComponent.hasPrefix("slumber-pkg-") {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Extracts the `.app` from a download (used by `SlumberUpdateService`).
    static func extractAppBundle(from archiveURL: URL, in tempRoot: URL, preferredAppName: String) async throws -> URL {
        guard case .app(let app) = try await PackageInstaller.unpack(archiveURL, in: tempRoot, preferredAppName: preferredAppName) else {
            throw NSError(domain: "SlumberPackages", code: 1, userInfo: [
                NSLocalizedDescriptionKey: tr("The download does not contain an app.", "La descarga no contiene ninguna app.")
            ])
        }
        return app
    }

    private func fetchRemoteSizeString(for url: URL) async -> String? {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 15

        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse else {
            return nil
        }

        let length: Int64
        if let header = http.value(forHTTPHeaderField: "Content-Length"), let parsed = Int64(header), parsed > 0 {
            length = parsed
        } else if response.expectedContentLength > 0 {
            length = response.expectedContentLength
        } else {
            return nil
        }

        return ByteCountFormatter.string(fromByteCount: length, countStyle: .file)
    }

    private nonisolated static func readLocalPlexToken() -> String? {
        if let token = UserDefaults(suiteName: AppLauncherService.plexServerBundleID)?
            .string(forKey: "PlexOnlineToken"), !token.isEmpty {
            return token
        }
        let plistPath = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/Preferences/com.plexapp.plexmediaserver.plist")
        if let dict = NSDictionary(contentsOfFile: plistPath),
           let token = dict["PlexOnlineToken"] as? String, !token.isEmpty {
            return token
        }
        return nil
    }

    private static func parsePlexMacRelease(from data: Data) -> (version: String, url: URL)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let computer = root["computer"] as? [String: Any] else {
            return nil
        }

        let macEntry = computer.first(where: { key, _ in
            let lowered = key.lowercased()
            return lowered == "macos" || lowered == "mac" || lowered == "darwin"
        })?.value as? [String: Any]

        guard let macEntry,
              let version = macEntry["version"] as? String,
              let releases = macEntry["releases"] as? [[String: Any]] else {
            return nil
        }

        let preferred = releases.first(where: { release in
            let build = (release["build"] as? String ?? "").lowercased()
            return build.contains("arm64") || build.contains("aarch64") || build.contains("universal")
        }) ?? releases.first(where: { release in
            let urlString = (release["url"] as? String ?? "").lowercased()
            return urlString.hasSuffix(".zip") || urlString.hasSuffix(".dmg")
        }) ?? releases.first

        guard let urlString = preferred?["url"] as? String,
              let url = URL(string: urlString) else {
            return nil
        }

        return (version: version, url: url)
    }

    private static func parseAppStoreVersion(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = root["results"] as? [[String: Any]],
              let first = results.first,
              let version = first["version"] as? String else {
            return nil
        }
        return version
    }

    private static func shortVersionString(_ raw: String) -> String {
        raw.split(separator: "-").first.map(String.init) ?? raw
    }

    private static func isRemoteVersionNewer(remote: String, local: String) -> Bool {
        guard local != "Instalada" && local != "Installed" else { return false }
        let rParts = shortVersionString(remote).split(separator: ".").compactMap { Int($0) }
        let lParts = shortVersionString(local).split(separator: ".").compactMap { Int($0) }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l {
                return r > l
            }
        }
        return false
    }

    private func installedVersion(forBundleID bundleID: String, fallbackAppName: String? = nil) -> String? {
        guard let appURL = AppLauncherService.resolvedAppURL(
            bundleIDs: [bundleID],
            appBundleName: fallbackAppName,
            customInstallDirectory: customInstallDirectoryPath
        ) else {
            return nil
        }
        return Self.installedVersion(atAppPath: appURL.path)
    }

    private nonisolated static func installedVersion(atAppPath path: String) -> String? {
        guard FileManager.default.fileExists(atPath: path) else {
            return nil
        }
        guard let bundle = Bundle(path: path) else {
            return tr("Installed", "Instalada")
        }
        if let short = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !short.isEmpty {
            return short
        }
        // Some apps (e.g. Steam.app) omit CFBundleShortVersionString and declare only CFBundleVersion.
        if let build = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !build.isEmpty {
            return build
        }
        return tr("Installed", "Instalada")
    }

    private static func isPlexMediaServerApp(bundleID: String?, path: String) -> Bool {
        bundleID == AppLauncherService.plexServerBundleID
            || path.hasSuffix("/Plex Media Server.app")
    }

    private func loadCustomApps() {
        guard let data = UserDefaults.standard.data(forKey: Self.customAppsKey),
              let decoded = try? JSONDecoder().decode([CustomHubApp].self, from: data) else {
            customApps = []
            return
        }
        let filtered = decoded.filter {
            FileManager.default.fileExists(atPath: $0.appPath)
                && !Self.isPlexMediaServerApp(bundleID: $0.bundleIdentifier, path: $0.appPath)
        }
        customApps = filtered
        if filtered.count != decoded.count {
            saveCustomApps()
        }
    }

    private func saveCustomApps() {
        if let data = try? JSONEncoder().encode(customApps) {
            UserDefaults.standard.set(data, forKey: Self.customAppsKey)
        }
    }
}
