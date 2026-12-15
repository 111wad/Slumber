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
            // Estrictamente Plex HTPC (tv.plex.htpc). Nunca se confunde con Plex de escritorio ni con Plex Media Server.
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

    /// Steam Big Picture entra en passthrough estricto para no interferir nunca con Steam Input ni juegos.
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
    static let plexHTPCBundleID = "tv.plex.htpc"
    static let plexDesktopBundleID = "tv.plex.desktop"
    static let plexServerBundleID = "com.plexapp.plexmediaserver"
    static let braveBundleID = "com.brave.Browser"
    static let vacuumTubeAppPath = "/Applications/VacuumTube.app"

    var activeExternalApp: ExternalAppTarget?
    var activeExternalBundleID: String?
    var isStrictPassthroughActive: Bool = false
    var isControlledMediaAppFrontmost: Bool = false
    var installedTargets: Set<ExternalAppTarget> = []
    var isPlexHTPCInstalled: Bool = false
    var isPlexServerInstalled: Bool = false
    var isBraveInstalled: Bool = false
    var isVacuumTubeInstalled: Bool = false
    var resolvedPlexDisplayName: String = "Plex HTPC"

    /// Cache de iconos reales (.icns) extraídos de /Applications para las tarjetas del Hub.
    var appIcons: [ExternalAppTarget: NSImage] = [:]
    var customAppIcons: [String: NSImage] = [:]

    /// Notificación cuando cambia el estado de passthrough para que GamepadManager desactive/active atajos globales.
    @ObservationIgnored var onPassthroughChange: ((Bool) -> Void)?

    /// Notificación cuando cambia la app controlada en primer plano (Infuse o Plex HTPC).
    @ObservationIgnored var onControlledMediaAppChange: ((Bool) -> Void)?

    /// Notificación tras lanzar una app externa que debe abrirse en pantalla completa automática.
    @ObservationIgnored var onRequestAutoFullScreen: ((String) -> Void)?

    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []

    init() {
        refreshInstalledApps()
        setupWorkspaceObservers()
    }

    func refreshInstalledApps() {
        var found: Set<ExternalAppTarget> = []
        var loadedIcons: [ExternalAppTarget: NSImage] = [:]

        for target in [ExternalAppTarget.steamBigPicture, .plex, .infuse] {
            if let url = applicationURL(for: target) {
                found.insert(target)
                let icon = NSWorkspace.shared.icon(forFile: url.path)
                icon.size = NSSize(width: 128, height: 128)
                loadedIcons[target] = icon
            }
        }

        installedTargets = found
        appIcons = loadedIcons

        isPlexHTPCInstalled = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.plexHTPCBundleID) != nil
        isPlexServerInstalled = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.plexServerBundleID) != nil
        isBraveInstalled = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.braveBundleID) != nil
        isVacuumTubeInstalled = FileManager.default.fileExists(atPath: Self.vacuumTubeAppPath)
        resolvedPlexDisplayName = "Plex HTPC"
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
        icon.size = NSSize(width: 128, height: 128)
        customAppIcons[path] = icon
        return icon
    }

    func launchCustomApp(_ customApp: CustomHubApp, forceFullScreen: Bool = true) -> LaunchOutcome {
        guard FileManager.default.fileExists(atPath: customApp.appPath) else {
            return .notInstalled(message: "\(customApp.name) ya no existe en \(customApp.appPath).")
        }
        guard runCleanOpen(arguments: ["-a", customApp.appPath]) else {
            return .failed(message: "No se pudo abrir \(customApp.name).")
        }

        activeExternalBundleID = customApp.bundleIdentifier
        if forceFullScreen, let bundleID = customApp.bundleIdentifier {
            onRequestAutoFullScreen?(bundleID)
        }
        return .launched(message: "Abriendo \(customApp.name) · Mantén View (-) + Menú (+) para volver")
    }

    /// Motor YouTube 2: Brave en modo app sin bordes + Brave Shields AdBlock + perfil aislado de Slumber.
    func launchBraveYouTubeTV(forceFullScreen: Bool = true) -> LaunchOutcome {
        guard let braveURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.braveBundleID) else {
            return .notInstalled(message: "Brave Browser no está instalado en /Applications.")
        }

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let profileDir = appSupport.appendingPathComponent("Slumber/BraveYouTubeTV", isDirectory: true)
        try? FileManager.default.createDirectory(at: profileDir, withIntermediateDirectories: true)

        let args = [
            "-na", braveURL.path,
            "--args",
            "--user-data-dir=\(profileDir.path)",
            "--user-agent=Mozilla/5.0 (PS4; Leanback Shell) Cobalt/26.lts.0-qa; compatible;",
            "--app=https://www.youtube.com/tv",
            "--start-fullscreen",
            "--no-first-run",
        ]

        guard runCleanOpen(arguments: args) else {
            return .failed(message: "No se pudo abrir Brave en modo YouTube TV.")
        }

        if forceFullScreen {
            onRequestAutoFullScreen?(Self.braveBundleID)
        }
        return .launched(message: "Abriendo YouTube TV en Brave (AdBlock Shields) · View (-) + Menú (+) para volver")
    }

    /// Motor YouTube 3: VacuumTube (Electron + AdBlock + SponsorBlock + DeArrow + mando nativo).
    func launchVacuumTube(forceFullScreen: Bool = true) -> LaunchOutcome {
        guard FileManager.default.fileExists(atPath: Self.vacuumTubeAppPath) else {
            return .notInstalled(message: "VacuumTube no está instalado. Instálalo desde el Gestor de Paquetes.")
        }

        guard runCleanOpen(arguments: ["-a", Self.vacuumTubeAppPath]) else {
            return .failed(message: "No se pudo abrir VacuumTube.")
        }

        if forceFullScreen, let bundleID = Bundle(path: Self.vacuumTubeAppPath)?.bundleIdentifier {
            onRequestAutoFullScreen?(bundleID)
        }
        return .launched(message: "Abriendo VacuumTube · Mantén View (-) + Menú (+) para volver")
    }

    func badgeText(for target: ExternalAppTarget) -> String {
        guard isInstalled(target) else { return "No instalada" }
        switch target {
        case .steamBigPicture:
            return "Passthrough"
        case .plex:
            return isPlexHTPCInstalled ? "Plex HTPC" : "Plex · Sin HTPC"
        case .infuse:
            return "Instalada"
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
                message: "\(target.displayName) no está instalada. Ábrela o instálala desde Paquetes."
            )
        }

        switch target {
        case .steamBigPicture:
            return launchSteamBigPicture(appURL: appURL)

        case .plex:
            if autoStartPlexServer {
                ensurePlexServerRunningIfInstalled()
            }
            let outcome = launchCleanViaOpen(target: target, appURL: appURL)
            if forceFullScreen, case .launched = outcome {
                onRequestAutoFullScreen?(Self.plexHTPCBundleID)
            }
            return outcome

        case .infuse:
            let outcome = launchCleanViaOpen(target: target, appURL: appURL)
            if forceFullScreen, case .launched = outcome {
                onRequestAutoFullScreen?("com.firecore.infuse")
            }
            return outcome
        }
    }

    func bringSlumberToFront() {
        // Usar `open -a <slumber.app>` fuerza a macOS WindowServer a cambiar de Space incluso desde apps en pantalla completa (Plex HTPC, Infuse, etc.)
        _ = runCleanOpen(arguments: ["-a", Bundle.main.bundlePath])
        NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApplication.shared.activate()
        if let window = NSApplication.shared.windows.first(where: { $0.canBecomeMain }) {
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
        updateActiveSession(nil)
    }

    // MARK: - Private Launch Helpers

    private func launchSteamBigPicture(appURL: URL) -> LaunchOutcome {
        // Usamos /usr/bin/open con entorno limpio para evitar heredar DYLD_INSERT_LIBRARIES de Xcode
        if runCleanOpen(arguments: ["steam://open/bigpicture"]) {
            updateActiveSession(.steamBigPicture)
            return .launched(message: "Abriendo Steam Big Picture (modo passthrough activo)")
        }

        if runCleanOpen(arguments: ["-a", appURL.path]) {
            updateActiveSession(.steamBigPicture)
            return .launched(message: "Abriendo Steam (modo passthrough activo)")
        }

        return .failed(message: "No se pudo abrir Steam Big Picture.")
    }

    /// Lanza la app mediante `/usr/bin/open` con un entorno limpio sin variables `DYLD_*` ni de Xcode.
    /// Esto evita que apps Mac Catalyst como Infuse hereden `libViewDebuggerSupport.dylib` al depurar desde Xcode.
    private func launchCleanViaOpen(target: ExternalAppTarget, appURL: URL) -> LaunchOutcome {
        guard runCleanOpen(arguments: ["-a", appURL.path]) else {
            return .failed(message: "No se pudo abrir \(target.displayName).")
        }

        updateActiveSession(target)
        let launchedName = target == .plex ? resolvedPlexDisplayName : target.displayName
        return .launched(message: "Abriendo \(launchedName) · Mantén View (-) + Menú (+) para volver")
    }

    private func ensurePlexServerRunningIfInstalled() {
        guard let serverURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.plexServerBundleID) else {
            return
        }
        let alreadyRunning = !NSRunningApplication.runningApplications(
            withBundleIdentifier: Self.plexServerBundleID
        ).isEmpty
        guard !alreadyRunning else { return }

        // `-g` abre Plex Media Server en segundo plano sin robar el foco
        _ = runCleanOpen(arguments: ["-g", "-a", serverURL.path])
    }

    @discardableResult
    private func runCleanOpen(arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = arguments
        process.environment = Self.sanitizedEnvironment()

        do {
            try process.run()
            return true
        } catch {
            return false
        }
    }

    private static func sanitizedEnvironment() -> [String: String] {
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

        return ProcessInfo.processInfo.environment.filter { key, _ in
            !blockedPrefixes.contains(where: { key.hasPrefix($0) })
        }
    }

    private func applicationURL(for target: ExternalAppTarget) -> URL? {
        for bundleID in target.candidateBundleIdentifiers {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return url
            }
        }
        return nil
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

        workspaceObservers = [activateObserver, terminateObserver]
    }

    private func handleFrontmostApplicationChange(bundleID: String?) {
        guard let bundleID else { return }
        activeExternalBundleID = bundleID

        let controlledActive = AccessibilityControlService.gamepadControlledExternalBundleIDs.contains(bundleID)
        if isControlledMediaAppFrontmost != controlledActive {
            isControlledMediaAppFrontmost = controlledActive
            onControlledMediaAppChange?(controlledActive)
        }

        if bundleID == Bundle.main.bundleIdentifier {
            updateActiveSession(nil)
            return
        }

        if let matched = matchTarget(for: bundleID) {
            updateActiveSession(matched)
        } else {
            updateActiveSession(nil)
        }
    }

    private func handleApplicationTerminated(bundleID: String?) {
        guard let bundleID,
              let terminatedTarget = matchTarget(for: bundleID),
              activeExternalApp == terminatedTarget else {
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

    private func updateActiveSession(_ target: ExternalAppTarget?) {
        activeExternalApp = target
        let strict = target?.usesStrictPassthrough ?? false
        if isStrictPassthroughActive != strict {
            isStrictPassthroughActive = strict
            onPassthroughChange?(strict)
        }
    }
}
