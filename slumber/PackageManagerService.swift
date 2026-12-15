import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

enum ManagedPackageID: String, CaseIterable, Identifiable, Sendable {
    case plexHTPC
    case plexMediaServer
    case youtubeTV
    case vacuumTube
    case infuse
    case steam

    var id: String { rawValue }
}

enum PackageInstallKind: Sendable, Equatable {
    case directArchiveInstall(targetAppName: String, quitBundleIDFirst: String?)
    case openExternalURL(URL)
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
        case "movie": "\(itemCount) películas"
        case "show": "\(itemCount) series"
        case "artist": "\(itemCount) artistas"
        default: "\(itemCount) elementos"
        }
    }
}

/// Descargador nativo con URLSessionDownloadTask (streaming directo a disco a máxima velocidad, sin timeouts).
private final class NativeFileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let onProgress: @Sendable (Double, Int64, Int64, Double) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var session: URLSession?
    private var lastSampleTime: CFAbsoluteTime = 0
    private var lastSampleBytes: Int64 = 0

    init(
        destinationURL: URL,
        onProgress: @escaping @Sendable (Double, Int64, Int64, Double) -> Void
    ) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
        super.init()
    }

    func start(from url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            self.lastSampleTime = CFAbsoluteTimeGetCurrent()
            self.lastSampleBytes = 0

            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 120
            config.timeoutIntervalForResource = 1800
            config.waitsForConnectivity = true

            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            let task = session.downloadTask(with: url)
            task.resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        let elapsed = now - lastSampleTime
        guard elapsed >= 0.25 || totalBytesWritten == totalBytesExpectedToWrite else { return }

        let deltaBytes = max(0, totalBytesWritten - lastSampleBytes)
        let bytesPerSecond = elapsed > 0 ? Double(deltaBytes) / elapsed : 0
        let progress = totalBytesExpectedToWrite > 0
            ? min(1.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
            : 0

        lastSampleTime = now
        lastSampleBytes = totalBytesWritten
        onProgress(progress, totalBytesWritten, totalBytesExpectedToWrite, bytesPerSecond)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw NSError(
                    domain: "SlumberDownloader",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "El servidor respondió con error HTTP \(http.statusCode)."]
                )
            }
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: location, to: destinationURL)
            finish(with: .success(destinationURL))
        } catch {
            finish(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(with: .failure(error))
        }
    }

    private func finish(with result: Result<URL, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        session?.finishTasksAndInvalidate()
        session = nil
        continuation.resume(with: result)
    }
}

@MainActor
@Observable
final class PackageManagerService {
    private static let customAppsKey = "slumber.customApps"

    var customApps: [CustomHubApp] = []
    var installedPlexHTPCVersion: String?
    var installedPlexServerVersion: String?
    var installedVacuumTubeVersion: String?
    var installedInfuseVersion: String?
    var installedSteamVersion: String?
    var isPlexServerRunning: Bool = false

    /// Versiones más nuevas encontradas al pulsar «Buscar actualizaciones».
    var availableUpdates: [ManagedPackageID: String] = [:]
    var isCheckingUpdates: Bool = false

    /// Bibliotecas activas leídas del Plex Media Server local (mostradas en Opciones de Plex).
    var plexLibraries: [PlexLibrarySection] = []
    var isLoadingPlexLibraries: Bool = false

    var isBusy: Bool = false
    var busyStatusText: String = ""
    var downloadProgress: Double?
    var downloadSpeedText: String?
    var statusBanner: String?
    var pendingConfirmation: PendingPackageConfirmation?

    @ObservationIgnored var onAppsChanged: (() -> Void)?

    init() {
        loadCustomApps()
        refreshLocalStatus()
    }

    /// Detecta en < 1 ms qué apps del catálogo están instaladas y su versión (sin escanear el disco).
    func refreshLocalStatus() {
        installedPlexHTPCVersion = Self.installedVersion(forBundleID: AppLauncherService.plexHTPCBundleID)
        installedPlexServerVersion = Self.installedVersion(forBundleID: AppLauncherService.plexServerBundleID)
        installedVacuumTubeVersion = Self.installedVersion(atAppPath: "/Applications/VacuumTube.app")
        installedInfuseVersion = Self.installedVersion(forBundleID: "com.firecore.infuse")
        installedSteamVersion = Self.installedVersion(forBundleID: "com.valvesoftware.steam")
        isPlexServerRunning = !NSRunningApplication.runningApplications(
            withBundleIdentifier: AppLauncherService.plexServerBundleID
        ).isEmpty
    }

    // MARK: - Buscar actualizaciones

    func checkForUpdates() async {
        guard !isCheckingUpdates && !isBusy else { return }
        isCheckingUpdates = true
        statusBanner = "Buscando actualizaciones oficiales…"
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

        if let localInfuse = installedInfuseVersion,
           let url = URL(string: "https://itunes.apple.com/lookup?id=1136220934"),
           let (data, _) = try? await URLSession.shared.data(from: url),
           let remoteInfuse = Self.parseAppStoreVersion(from: data),
           Self.isRemoteVersionNewer(remote: remoteInfuse, local: localInfuse) {
            foundUpdates[.infuse] = remoteInfuse
        }

        availableUpdates = foundUpdates

        if foundUpdates.isEmpty {
            statusBanner = "Todas las aplicaciones comprobadas están al día."
        } else {
            let names = foundUpdates.keys.map { id -> String in
                switch id {
                case .plexHTPC: "Plex HTPC"
                case .plexMediaServer: "Plex Media Server"
                case .vacuumTube: "VacuumTube"
                case .infuse: "Infuse"
                case .steam: "Steam"
                case .youtubeTV: "YouTube TV"
                }
            }.sorted()
            statusBanner = "Actualizaciones disponibles: \(names.joined(separator: ", "))."
        }
    }

    // MARK: - Package Preparation (con confirmación previa de versión y peso exacto)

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
            busyStatusText = "Consultando última versión oficial de Plex HTPC…"
            await preparePlexHTPCRelease()

        case .plexMediaServer:
            busyStatusText = "Comprobando actualizaciones de Plex Media Server…"
            await preparePlexRelease(
                packageID: .plexMediaServer,
                manifestURL: URL(string: "https://plex.tv/api/downloads/5.json")!,
                title: "Plex Media Server",
                summary: "Servidor multimedia local de Plex. Slumber permite encenderlo/apagarlo y actualizar bibliotecas.",
                targetAppName: "Plex Media Server.app",
                quitBundleIDFirst: AppLauncherService.plexServerBundleID
            )

        case .vacuumTube:
            busyStatusText = "Consultando última versión ARM64 de VacuumTube en GitHub…"
            await prepareVacuumTubeRelease()

        case .infuse:
            let appStoreURL = URL(string: "macappstore://apps.apple.com/app/id1136220934")!
            let versionLabel = availableUpdates[.infuse].map { "v\($0) disponible en App Store" }
                ?? installedInfuseVersion.map { "Instalada v\($0) · Abrir ficha App Store" }
                ?? "Última versión en Mac App Store"
            pendingConfirmation = PendingPackageConfirmation(
                id: "infuse-store",
                packageID: .infuse,
                title: "Infuse (Mac App Store)",
                version: versionLabel,
                summary: "Abre la ficha oficial de Infuse en el Mac App Store para instalarlo o actualizarlo.",
                sourceName: "Mac App Store (apps.apple.com)",
                sizeText: "~150 MB (gestionado por App Store)",
                destinationNote: "/Applications/Infuse.app",
                downloadURL: nil,
                installKind: .openExternalURL(appStoreURL)
            )

        case .steam:
            busyStatusText = "Consultando instalador oficial de Steam…"
            let steamURL = URL(string: "https://cdn.fastly.steamstatic.com/client/installer/steam.dmg")!
            let sizeText = await fetchRemoteSizeString(for: steamURL) ?? "~4 MB (instalador web)"
            pendingConfirmation = PendingPackageConfirmation(
                id: "steam-dmg",
                packageID: .steam,
                title: "Steam (Big Picture)",
                version: installedSteamVersion.map { "Instalado v\($0) · Reinstalar/Actualizar" } ?? "Instalador oficial macOS",
                summary: "Descarga e instala Steam.app para lanzar juegos en modo Big Picture con passthrough directo.",
                sourceName: "Valve CDN (steamstatic.com)",
                sizeText: sizeText,
                destinationNote: "/Applications/Steam.app",
                downloadURL: steamURL,
                installKind: .directArchiveInstall(targetAppName: "Steam.app", quitBundleIDFirst: "com.valvesoftware.steam")
            )

        case .youtubeTV:
            statusBanner = "YouTube TV + AdBlock nativo ya está integrado en Slumber (0 MB extra). Configúralo pulsando View (-) sobre YouTube en el Hub."
        }
    }

    func confirmPendingInstall() async {
        guard let confirmation = pendingConfirmation else { return }
        pendingConfirmation = nil

        switch confirmation.installKind {
        case .openExternalURL(let url):
            NSWorkspace.shared.open(url)
            statusBanner = "Abriendo \(confirmation.sourceName)…"

        case .directArchiveInstall(let targetAppName, let quitBundleID):
            guard let downloadURL = confirmation.downloadURL else { return }
            await downloadAndInstall(
                url: downloadURL,
                packageID: confirmation.packageID,
                title: confirmation.title,
                targetAppName: targetAppName,
                quitBundleIDFirst: quitBundleID
            )
        }
    }

    func cancelPendingInstall() {
        pendingConfirmation = nil
    }

    // MARK: - Plex Media Server Actions (usados desde Opciones de Plex HTPC en el Hub)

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
            statusBanner = "Plex Media Server ya está apagado."
            return
        }

        for app in running {
            app.terminate()
        }

        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            // Si aún sigue vivo tras terminate(), forzamos cierre limpio
            let stillRunning = NSRunningApplication.runningApplications(
                withBundleIdentifier: AppLauncherService.plexServerBundleID
            )
            for app in stillRunning {
                app.forceTerminate()
            }
            try? await Task.sleep(for: .milliseconds(400))
            refreshLocalStatus()
            plexLibraries = []
            statusBanner = "Plex Media Server apagado."
        }
    }

    func startPlexMediaServer() {
        guard let serverURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: AppLauncherService.plexServerBundleID
        ) else {
            statusBanner = "Plex Media Server no está instalado en /Applications."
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
            statusBanner = "Plex Media Server iniciado en segundo plano."
        }
    }

    func loadPlexLibraries() async {
        refreshLocalStatus()
        guard isPlexServerRunning else {
            plexLibraries = []
            return
        }

        isLoadingPlexLibraries = true
        defer { isLoadingPlexLibraries = false }

        let token = readLocalPlexToken()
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

        if let token = readLocalPlexToken() {
            request.setValue(token, forHTTPHeaderField: "X-Plex-Token")
        }

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                statusBanner = "Bibliotecas de Plex actualizándose…"
                try? await Task.sleep(for: .milliseconds(900))
                await loadPlexLibraries()
            } else if let http = response as? HTTPURLResponse, http.statusCode == 401 {
                statusBanner = "Plex Server pidió autenticación. Inicia sesión una vez en Plex Media Server."
            } else {
                statusBanner = "No se recibió confirmación del servidor local de Plex (puerto 32400)."
            }
        } catch {
            statusBanner = "No se pudo conectar con Plex Media Server local."
        }
    }

    // MARK: - Custom User Apps

    func addCustomAppWithPanel() {
        let panel = NSOpenPanel()
        panel.title = "Añadir aplicación a Slumber"
        panel.message = "Selecciona una aplicación (.app) para añadirla a la cuadrícula principal de Slumber."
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

        if customApps.contains(where: { $0.appPath == selectedURL.path }) {
            statusBanner = "\(rawName) ya está añadida en Slumber."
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
        statusBanner = "\(rawName) añadida al Hub principal."
    }

    func removeCustomApp(id: String) {
        if let removed = customApps.first(where: { $0.id == id }) {
            customApps.removeAll(where: { $0.id == id })
            saveCustomApps()
            onAppsChanged?()
            statusBanner = "\(removed.name) eliminada del Hub."
        }
    }

    func replaceCustomApps(_ importedApps: [CustomHubApp]) {
        customApps = importedApps.filter { FileManager.default.fileExists(atPath: $0.appPath) }
        saveCustomApps()
        onAppsChanged?()
    }

    // MARK: - Private Network & Install Implementation

    /// Obtiene la URL directa oficial de Plex HTPC (`downloads.plex.tv/htpc/.../PlexHTPC-...-universal.zip`)
    /// evitando la confusión con `7.json` (que apunta a Plex escritorio).
    private func fetchPlexHTPCRelease() async -> (version: String, url: URL)? {
        guard let caskURL = URL(string: "https://formulae.brew.sh/api/cask/plex-htpc.json"),
              let (data, _) = try? await URLSession.shared.data(from: caskURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let urlString = root["url"] as? String,
              let url = URL(string: urlString),
              urlString.lowercased().contains("htpc") else {
            return nil
        }

        let rawVersion = (root["version"] as? String) ?? "latest"
        let cleanVersion = rawVersion.split(separator: ",").first.map(String.init) ?? rawVersion
        return (version: cleanVersion, url: url)
    }

    private func preparePlexHTPCRelease() async {
        guard let release = await fetchPlexHTPCRelease() else {
            statusBanner = "No se pudo consultar la descarga oficial de Plex HTPC."
            return
        }

        let sizeText = await fetchRemoteSizeString(for: release.url) ?? "Tamaño desconocido"
        let versionLabel: String = if let installed = installedPlexHTPCVersion {
            "v\(release.version) (instalada: v\(installed))"
        } else {
            "v\(release.version)"
        }

        pendingConfirmation = PendingPackageConfirmation(
            id: "plexHTPC-\(release.version)",
            packageID: .plexHTPC,
            title: "Plex HTPC",
            version: versionLabel,
            summary: "App oficial Plex HTPC (Home Theater PC) con soporte nativo de mando para TV/salón.",
            sourceName: release.url.host ?? "downloads.plex.tv",
            sizeText: sizeText,
            destinationNote: "/Applications/Plex HTPC.app",
            downloadURL: release.url,
            installKind: .directArchiveInstall(
                targetAppName: "Plex HTPC.app",
                quitBundleIDFirst: AppLauncherService.plexHTPCBundleID
            )
        )
    }

    private func fetchVacuumTubeRelease() async -> (version: String, url: URL, sizeBytes: Int64?)? {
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

        // Prioridad estricta macOS Apple Silicon: .dmg primero (exclusivo macOS), evitando siempre "Portable" (Windows) o Linux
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
        return (version: tag, url: url, sizeBytes: sizeBytes)
    }

    private func prepareVacuumTubeRelease() async {
        guard let release = await fetchVacuumTubeRelease() else {
            statusBanner = "No se pudo consultar la release ARM64 de VacuumTube en GitHub."
            return
        }

        let sizeText: String = if let bytes = release.sizeBytes, bytes > 0 {
            ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        } else {
            await fetchRemoteSizeString(for: release.url) ?? "Tamaño desconocido"
        }

        let versionLabel: String = if let installed = installedVacuumTubeVersion {
            "v\(release.version) (instalada: v\(installed))"
        } else {
            "v\(release.version)"
        }

        pendingConfirmation = PendingPackageConfirmation(
            id: "vacuumTube-\(release.version)",
            packageID: .vacuumTube,
            title: "VacuumTube (YouTube TV + AdBlock + SponsorBlock)",
            version: versionLabel,
            summary: "Cliente open-source de YouTube TV con AdBlock, SponsorBlock, DeArrow y mando nativo. (App de GitHub: la primera vez macOS puede pedir aprobarla en Privacidad y seguridad).",
            sourceName: "GitHub (shy1132/VacuumTube)",
            sizeText: sizeText,
            destinationNote: "/Applications/VacuumTube.app",
            downloadURL: release.url,
            installKind: .directArchiveInstall(
                targetAppName: "VacuumTube.app",
                quitBundleIDFirst: Bundle(path: "/Applications/VacuumTube.app")?.bundleIdentifier
            )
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
                statusBanner = "No se encontró un paquete compatible de macOS en la API oficial de Plex."
                return
            }

            let sizeText = await fetchRemoteSizeString(for: release.url) ?? "Tamaño desconocido"
            let currentVersion = packageID == .plexHTPC ? installedPlexHTPCVersion : installedPlexServerVersion
            let cleanRemote = Self.shortVersionString(release.version)
            let versionLabel: String = if let currentVersion {
                "v\(cleanRemote) (instalada: v\(currentVersion))"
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
                destinationNote: "/Applications/\(targetAppName)",
                downloadURL: release.url,
                installKind: .directArchiveInstall(
                    targetAppName: targetAppName,
                    quitBundleIDFirst: quitBundleIDFirst
                )
            )
        } catch {
            statusBanner = "No se pudo consultar la descarga de \(title): \(error.localizedDescription)"
        }
    }

    private func downloadAndInstall(
        url: URL,
        packageID: ManagedPackageID,
        title: String,
        targetAppName: String,
        quitBundleIDFirst: String?
    ) async {
        isBusy = true
        downloadProgress = 0
        downloadSpeedText = "Conectando…"
        busyStatusText = "Descargando \(title)…"

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("slumber-pkg-\(UUID().uuidString)", isDirectory: true)

        defer {
            try? FileManager.default.removeItem(at: tempRoot)
            isBusy = false
            busyStatusText = ""
            downloadProgress = nil
            downloadSpeedText = nil
        }

        do {
            try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            let fileName = url.lastPathComponent.isEmpty ? "package.zip" : url.lastPathComponent
            let archiveURL = tempRoot.appendingPathComponent(fileName)

            let downloader = NativeFileDownloader(destinationURL: archiveURL) { [weak self] progress, written, expected, bytesPerSec in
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

            _ = try await downloader.start(from: url)

            downloadProgress = 1.0
            downloadSpeedText = "Descomprimiendo…"
            busyStatusText = "Instalando \(title) en /Applications…"

            if let quitBundleIDFirst {
                let running = NSRunningApplication.runningApplications(withBundleIdentifier: quitBundleIDFirst)
                for app in running {
                    app.terminate()
                }
                if !running.isEmpty {
                    try? await Task.sleep(for: .milliseconds(900))
                }
            }

            let extractedAppURL = try await extractAppBundle(
                from: archiveURL,
                in: tempRoot,
                preferredAppName: targetAppName
            )

            let destinationURL = URL(fileURLWithPath: "/Applications/\(extractedAppURL.lastPathComponent)")
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try await runProcess("/usr/bin/ditto", arguments: [extractedAppURL.path, destinationURL.path])

            availableUpdates.removeValue(forKey: packageID)
            refreshLocalStatus()
            onAppsChanged?()
            statusBanner = "¡\(title) instalado correctamente en /Applications!"
        } catch {
            statusBanner = "Error instalando \(title): \(error.localizedDescription)"
        }
    }

    private func extractAppBundle(
        from archiveURL: URL,
        in tempRoot: URL,
        preferredAppName: String
    ) async throws -> URL {
        let ext = archiveURL.pathExtension.lowercased()

        if ext == "zip" {
            let extractDir = tempRoot.appendingPathComponent("extracted", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            try await runProcess("/usr/bin/ditto", arguments: ["-xk", archiveURL.path, extractDir.path])
            if let app = findAppBundle(in: extractDir, preferredName: preferredAppName) {
                return app
            }
            throw NSError(domain: "SlumberPackages", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No se encontró ninguna app .app dentro del archivo ZIP."
            ])
        }

        if ext == "dmg" {
            let mountDir = tempRoot.appendingPathComponent("mount", isDirectory: true)
            try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)
            try await runProcess(
                "/usr/bin/hdiutil",
                arguments: ["attach", "-nobrowse", "-quiet", "-mountpoint", mountDir.path, archiveURL.path]
            )
            defer {
                let detach = Process()
                detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
                detach.arguments = ["detach", "-quiet", mountDir.path]
                try? detach.run()
                detach.waitUntilExit()
            }

            guard let mountedApp = findAppBundle(in: mountDir, preferredName: preferredAppName) else {
                throw NSError(domain: "SlumberPackages", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: "No se encontró ninguna app .app dentro de la imagen DMG."
                ])
            }

            let stagedCopy = tempRoot.appendingPathComponent(mountedApp.lastPathComponent)
            try await runProcess("/usr/bin/ditto", arguments: [mountedApp.path, stagedCopy.path])
            return stagedCopy
        }

        throw NSError(domain: "SlumberPackages", code: 3, userInfo: [
            NSLocalizedDescriptionKey: "Formato de paquete no soportado (.\(ext))."
        ])
    }

    private func findAppBundle(in directory: URL, preferredName: String, maxDepth: Int = 3) -> URL? {
        guard maxDepth >= 0,
              let entries = try? FileManager.default.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: [.isDirectoryKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return nil
        }

        if let exact = entries.first(where: { $0.lastPathComponent.caseInsensitiveCompare(preferredName) == .orderedSame }) {
            return exact
        }
        if let anyApp = entries.first(where: { $0.pathExtension.lowercased() == "app" }) {
            return anyApp
        }

        guard maxDepth > 0 else { return nil }
        for entry in entries {
            let isDir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir, let nested = findAppBundle(in: entry, preferredName: preferredName, maxDepth: maxDepth - 1) {
                return nested
            }
        }
        return nil
    }

    private func runProcess(_ executablePath: String, arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments
            process.terminationHandler = { finished in
                if finished.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: NSError(
                        domain: "SlumberPackages",
                        code: Int(finished.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: "El proceso \(executablePath) devolvió código \(finished.terminationStatus)."]
                    ))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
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

    private func readLocalPlexToken() -> String? {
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

    private static func installedVersion(forBundleID bundleID: String) -> String? {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let bundle = Bundle(url: appURL) else {
            return nil
        }
        return bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    }

    private static func installedVersion(atAppPath path: String) -> String? {
        guard FileManager.default.fileExists(atPath: path),
              let bundle = Bundle(path: path) else {
            return nil
        }
        return (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "Instalada"
    }

    private func loadCustomApps() {
        guard let data = UserDefaults.standard.data(forKey: Self.customAppsKey),
              let decoded = try? JSONDecoder().decode([CustomHubApp].self, from: data) else {
            customApps = []
            return
        }
        customApps = decoded.filter { FileManager.default.fileExists(atPath: $0.appPath) }
    }

    private func saveCustomApps() {
        if let data = try? JSONEncoder().encode(customApps) {
            UserDefaults.standard.set(data, forKey: Self.customAppsKey)
        }
    }
}
