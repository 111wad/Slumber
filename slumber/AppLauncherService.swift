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

    var defaultAppBundleName: String {
        switch self {
        case .steamBigPicture: "Steam.app"
        case .plex: "Plex HTPC.app"
        case .infuse: "Infuse.app"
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
    nonisolated static let plexHTPCBundleID = "tv.plex.htpc"
    nonisolated static let plexDesktopBundleID = "tv.plex.desktop"
    nonisolated static let plexServerBundleID = "com.plexapp.plexmediaserver"
    nonisolated static let braveBundleID = "com.brave.Browser"
    nonisolated static let vacuumTubeBundleID = "rocks.shy.VacuumTube"
    nonisolated static let vacuumTubeAppPath = "/Applications/VacuumTube.app"
    nonisolated static let spotifastBundleID = "rocks.spotifast.Spotifast"
    nonisolated static let spotifyBundleID = "com.spotify.client"
    /// Sobrescrituras de Qt que pueden alterar el DPI que recibe Plex HTPC.
    /// Al abrir Plex dejamos que Qt/macOS utilicen la escala nativa de la pantalla.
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

    /// Comprueba rápidamente si una ruta bajo `/Volumes/<Disco>` pertenece a un volumen realmente montado.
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

    /// Cache de iconos reales (.icns) extraídos de /Applications para las tarjetas del Hub.
    var appIcons: [ExternalAppTarget: NSImage] = [:]
    var customAppIcons: [String: NSImage] = [:]

    /// Notificación cuando cambia el estado de passthrough para que GamepadManager desactive/active atajos globales.
    @ObservationIgnored var onPassthroughChange: ((Bool) -> Void)?

    /// Notificación cuando cambia la app controlada en primer plano (Infuse o Plex HTPC).
    @ObservationIgnored var onControlledMediaAppChange: ((Bool) -> Void)?

    /// Notificación tras lanzar una app externa que debe abrirse en pantalla completa automática.
    @ObservationIgnored var onRequestAutoFullScreen: ((String) -> Void)?

    /// Notificación cuando Slumber recupera foco real para reactivar la vista y el mando sin hacer clic.
    @ObservationIgnored var onFocusRestored: (() -> Void)?

    @ObservationIgnored private var workspaceObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var lastLaunchedExternalBundleID: String?
    @ObservationIgnored private var focusRestoreTask: Task<Void, Never>?
    @ObservationIgnored private var vacuumTubeBootNativeControllerEnabled: Bool?
    @ObservationIgnored private var isAccessibilityGrantedForVT: Bool = false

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
        isSpotifastInstalled = Self.resolvedAppURL(
            bundleIDs: [Self.spotifastBundleID],
            appBundleName: "Spotifast.app",
            customInstallDirectory: customInstallDirectoryPath
        ) != nil
        isSpotifyOfficialInstalled = Self.resolvedAppURL(
            bundleIDs: [Self.spotifyBundleID],
            appBundleName: "Spotify.app",
            customInstallDirectory: customInstallDirectoryPath
        ) != nil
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
            return .notInstalled(message: "\(customApp.name) ya no existe en \(customApp.appPath).")
        }
        guard runCleanOpen(arguments: ["-a", customApp.appPath]) else {
            return .failed(message: "No se pudo abrir \(customApp.name).")
        }

        focusRestoreTask?.cancel()
        lastLaunchedExternalBundleID = customApp.bundleIdentifier
        activeExternalBundleID = customApp.bundleIdentifier
        if forceFullScreen, let bundleID = customApp.bundleIdentifier {
            onRequestAutoFullScreen?(bundleID)
        }
        return .launched(message: "Abriendo \(customApp.name) · Mantén View (-) + Menú (+) para volver")
    }

    /// Arranca Spotifast o Spotify en segundo plano para actuar como receptor Spotify Connect
    /// sin robar el foco a Slumber ni modificar ninguna app externa.
    /// Nota: Spotifast (eframe/egui) se lanza con `-g` sin `-j` para que inicialice su bucle/librespot
    /// en segundo plano en vez de quedar congelado oculto.
    @discardableResult
    func launchSpotifyAudioReceiverInBackground(
        preference: SpotifyAudioReceiverPreference?,
        skipSpotifast: Bool = false
    ) -> String? {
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
            return label
        }
        guard let appURL = Self.resolvedAppURL(
            bundleIDs: [bundleID],
            appBundleName: appName,
            customInstallDirectory: customInstallDirectoryPath
        ) else {
            return nil
        }
        let args = chosen == .spotifast ? ["-g", "-a", appURL.path] : ["-g", "-j", "-a", appURL.path]
        return runCleanOpen(arguments: args) ? label : nil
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
            return .notInstalled(message: "\(label) no está instalado.")
        }
        guard runCleanOpen(arguments: ["-a", appURL.path]) else {
            return .failed(message: "No se pudo abrir \(label).")
        }
        focusRestoreTask?.cancel()
        lastLaunchedExternalBundleID = bundleID
        activeExternalBundleID = bundleID
        if forceFullScreen {
            onRequestAutoFullScreen?(bundleID)
        }
        return .launched(message: "Abriendo \(label) · Mantén View (-) + Menú (+) para volver")
    }

    /// Motor YouTube 2: Brave en modo app sin bordes + Brave Shields AdBlock + perfil aislado de Slumber.
    func launchBraveYouTubeTV(forceFullScreen: Bool = true) -> LaunchOutcome {
        guard let braveURL = Self.resolvedAppURL(
            bundleIDs: [Self.braveBundleID],
            appBundleName: "Brave Browser.app",
            customInstallDirectory: customInstallDirectoryPath
        ) else {
            return .notInstalled(message: "Brave Browser no está instalado.")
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

        focusRestoreTask?.cancel()
        lastLaunchedExternalBundleID = Self.braveBundleID
        if forceFullScreen {
            onRequestAutoFullScreen?(Self.braveBundleID)
        }
        return .launched(message: "Abriendo YouTube TV en Brave (AdBlock Shields) · View (-) + Menú (+) para volver")
    }

    /// Motor YouTube 3: VacuumTube (Electron + AdBlock + SponsorBlock + DeArrow).
    /// Integra automáticamente el mando gestionado por Slumber cuando hay permiso de Accesibilidad:
    /// desactiva `controller_support` en `config.json` (sin tocar `app.asar`) y, si VacuumTube ya
    /// estaba ejecutándose con su mando interno activo, lo reinicia limpiamente una sola vez.
    func launchVacuumTube(
        forceFullScreen: Bool = true,
        accessibilityGranted: Bool = false
    ) async -> LaunchOutcome {
        guard let appURL = Self.resolvedVacuumTubeAppURL(customInstallDirectory: customInstallDirectoryPath) else {
            return .notInstalled(message: "VacuumTube no está instalado. Instálalo desde el Gestor de Paquetes.")
        }

        isAccessibilityGrantedForVT = accessibilityGranted
        let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: Self.vacuumTubeBundleID)
        let alreadyRunning = !runningApps.isEmpty
        var restarted = false

        if accessibilityGranted {
            if !alreadyRunning {
                _ = syncVacuumTubeConfigForSlumber()
                vacuumTubeBootNativeControllerEnabled = false
            } else {
                refreshVacuumTubeStatus(accessibilityGranted: accessibilityGranted)
                if isVacuumTubeRestartNeeded {
                    // Reinicio transparente único para aplicar `controller_support: false` sin intervención del usuario.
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
            return .failed(message: "No se pudo abrir VacuumTube.")
        }

        focusRestoreTask?.cancel()
        let vtBundleID = Bundle(url: appURL)?.bundleIdentifier ?? Self.vacuumTubeBundleID
        lastLaunchedExternalBundleID = vtBundleID
        refreshVacuumTubeStatus(accessibilityGranted: accessibilityGranted)
        if forceFullScreen {
            onRequestAutoFullScreen?(vtBundleID)
        }

        if restarted {
            return .launched(message: "VacuumTube reiniciado con mando integrado de Slumber")
        }
        return .launched(message: "Abriendo VacuumTube · Menú (+) para Menú rápido")
    }

    func refreshVacuumTubeStatus(accessibilityGranted: Bool) {
        isAccessibilityGrantedForVT = accessibilityGranted

        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.vacuumTubeBundleID).isEmpty
        var diskNative = Self.readVacuumTubeNativeControllerEnabled()

        // Si VacuumTube está cerrado y hay permiso de Accesibilidad, preparamos `controller_support: false`
        // automáticamente para que funcione limpio incluso si se abre desde Finder/Dock/Spotlight.
        if !running && accessibilityGranted && isVacuumTubeInstalled && diskNative != false {
            if syncVacuumTubeConfigForSlumber() {
                diskNative = false
            }
        }

        isVacuumTubeRunning = running
        vacuumTubeNativeControllerEnabledOnDisk = diskNative

        if running {
            if vacuumTubeBootNativeControllerEnabled == nil {
                // VacuumTube lee `config.json` una sola vez al arrancar; por defecto `controller_support` es `true`.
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

    /// Desactiva `controller_support` en el `config.json` oficial de VacuumTube (sin tocar `app.asar`).
    /// Solo restablece `volume` a `100` en la transición desde `controller_support: true` para no pisar ajustes manuales futuros.
    @discardableResult
    private func syncVacuumTubeConfigForSlumber() -> Bool {
        let url = Self.vacuumTubeConfigURL
        let fm = FileManager.default

        var dict: [String: Any] = [:]
        if fm.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url),
                  let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return false
            }
            dict = parsed
        } else {
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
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
        updateActiveSession(nil)
        lastLaunchedExternalBundleID = nil
        activateSlumberWindowNow()

        // Cuando macOS cierra una app externa en pantalla completa, la animación de cierre del Space
        // dura ~300–600 ms y a veces entrega el foco final a Finder/Xcode. Reintentamos suavemente
        // hasta confirmar que Slumber está activa y su ventana es clave.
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

    private func launchSteamBigPicture(appURL: URL) -> LaunchOutcome {
        focusRestoreTask?.cancel()
        lastLaunchedExternalBundleID = "com.valvesoftware.steam"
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

    /// Lanza la app mediante `/usr/bin/open` sin variables `DYLD_*` ni de Xcode; para Plex también
    /// elimina overrides de escala Qt para respetar el DPI nativo de macOS.
    /// Esto evita que apps Mac Catalyst como Infuse hereden `libViewDebuggerSupport.dylib` al depurar desde Xcode.
    private func launchCleanViaOpen(target: ExternalAppTarget, appURL: URL) -> LaunchOutcome {
        focusRestoreTask?.cancel()
        let excludedEnvironmentVariables = target == .plex ? Self.qtDisplayScalingEnvironmentVariables : []
        guard runCleanOpen(arguments: ["-a", appURL.path], excludingEnvironmentVariables: excludedEnvironmentVariables) else {
            return .failed(message: "No se pudo abrir \(target.displayName).")
        }

        lastLaunchedExternalBundleID = Bundle(url: appURL)?.bundleIdentifier ?? target.candidateBundleIdentifiers.first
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
    private func runCleanOpen(arguments: [String], excludingEnvironmentVariables: Set<String> = []) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = arguments
        process.environment = Self.sanitizedEnvironment(excluding: excludingEnvironmentVariables)

        do {
            try process.run()
            return true
        } catch {
            return false
        }
    }

    private static func sanitizedEnvironment(excluding variables: Set<String> = []) -> [String: String] {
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
            updateActiveSession(nil)
            onFocusRestored?()
            return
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

    private func updateActiveSession(_ target: ExternalAppTarget?) {
        activeExternalApp = target
        let strict = target?.usesStrictPassthrough ?? false
        if isStrictPassthroughActive != strict {
            isStrictPassthroughActive = strict
            onPassthroughChange?(strict)
        }
    }
}
