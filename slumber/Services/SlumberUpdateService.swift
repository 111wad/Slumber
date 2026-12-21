import AppKit
import Foundation
import Observation

/// A published GitHub release of Slumber.
nonisolated struct SlumberRelease: Equatable, Sendable {
    struct Asset: Equatable, Sendable {
        let name: String
        let downloadURL: URL
        let sizeBytes: Int64?
    }

    /// Tag without the leading `v`, e.g. `0.1.4`.
    let version: String
    let name: String
    let notes: String
    let pageURL: URL
    let isPrerelease: Bool
    /// `.zip` or `.dmg` with `slumber.app` inside; `nil` when the release has no installable file.
    let asset: Asset?

    /// First non-empty line of the release notes (Markdown heading marks removed).
    var notesSummary: String? {
        notes
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#*- ")) }
            .first { !$0.isEmpty }
    }
}

enum SlumberUpdateStatus: Equatable {
    case idle
    case checking
    case upToDate
    case noReleases
    case available(SlumberRelease)
    case downloading(progress: Double)
    case installing
    case failed(String)
}

/// Looks for new Slumber releases on GitHub (`github.com/111wad/slumber`) and installs them in place.
///
/// - Automatic checks follow `UpdateCheckFrequency` (No / Weekly / Monthly / Yes = every launch and daily).
/// - Install: downloads the release `.zip`/`.dmg`, checks it is Slumber (same bundle identifier), then a small
///   script waits for Slumber to quit, swaps the app bundle (restoring the old one if the copy fails), and reopens it.
/// - Xcode builds (DerivedData) are never replaced: they only offer the release page.
@MainActor
@Observable
final class SlumberUpdateService {
    static let repositoryURL = URL(string: "https://github.com/111wad/slumber")!
    static let repositoryLabel = "github.com/111wad/slumber"
    private static let releasesAPIURL = URL(string: "https://api.github.com/repos/111wad/slumber/releases?per_page=15")!
    private static let lastCheckKey = "slumber.lastUpdateCheckAt"
    private static let pendingInstallKey = "slumber.pendingUpdateVersion"

    var status: SlumberUpdateStatus = .idle
    /// Newest release that is newer than this build (kept while downloading/installing).
    var availableRelease: SlumberRelease?
    var lastCheckedAt: Date?
    var downloadDetailText: String?

    /// Fired when an automatic check finds a release the user has not been told about in this session.
    @ObservationIgnored var onUpdateFound: ((SlumberRelease) -> Void)?
    @ObservationIgnored private var schedulerTask: Task<Void, Never>?
    @ObservationIgnored private var announcedVersion: String?

    init() {
        lastCheckedAt = UserDefaults.standard.object(forKey: Self.lastCheckKey) as? Date
    }

    // MARK: - Build Info

    /// Running from Xcode's DerivedData (or any build folder): replacing it would not update the real app.
    static var isDevelopmentBuild: Bool {
        let path = Bundle.main.bundlePath
        return path.contains("/DerivedData/") || path.contains("/Build/Products/")
    }

    /// The release can be installed here: it has a `.zip`/`.dmg` and this copy lives somewhere writable.
    func canInstall(_ release: SlumberRelease) -> Bool {
        guard release.asset != nil, !Self.isDevelopmentBuild else { return false }
        let parent = Bundle.main.bundleURL.deletingLastPathComponent().path
        return FileManager.default.isWritableFile(atPath: parent)
    }

    var isBusy: Bool {
        switch status {
        case .checking, .downloading, .installing: true
        default: false
        }
    }

    // MARK: - Automatic Checks

    /// (Re)starts automatic checks: the first one a few seconds after launch when due, then a re-evaluation every
    /// 6 hours so Slumber also finds releases while it stays open for days.
    func startAutomaticChecks(frequency: UpdateCheckFrequency) {
        schedulerTask?.cancel()
        schedulerTask = nil
        guard frequency != .never else { return }
        schedulerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            var isLaunchPass = true
            while !Task.isCancelled {
                guard let self else { return }
                if self.isCheckDue(frequency: frequency, isLaunch: isLaunchPass) {
                    await self.checkForUpdates(userInitiated: false)
                }
                isLaunchPass = false
                try? await Task.sleep(for: .seconds(6 * 3600))
            }
        }
    }

    private func isCheckDue(frequency: UpdateCheckFrequency, isLaunch: Bool) -> Bool {
        guard let interval = frequency.interval else { return false }
        if frequency == .always && isLaunch { return true }
        guard let lastCheckedAt else { return true }
        return Date().timeIntervalSince(lastCheckedAt) >= interval
    }

    // MARK: - Checking

    func checkForUpdates(userInitiated: Bool) async {
        guard !isBusy else { return }
        status = .checking
        do {
            let releases = try await fetchReleases()
            lastCheckedAt = Date()
            UserDefaults.standard.set(lastCheckedAt, forKey: Self.lastCheckKey)

            guard let newest = releases.max(by: { Self.compareVersions($0.version, $1.version) == .orderedAscending }) else {
                availableRelease = nil
                status = .noReleases
                return
            }
            guard Self.compareVersions(newest.version, SlumberVersion.marketing) == .orderedDescending else {
                availableRelease = nil
                status = .upToDate
                return
            }
            availableRelease = newest
            status = .available(newest)
            if !userInitiated && announcedVersion != newest.version {
                announcedVersion = newest.version
                onUpdateFound?(newest)
            }
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    private func fetchReleases() async throws -> [SlumberRelease] {
        var request = URLRequest(url: Self.releasesAPIURL)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Slumber-macOS", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200...299:
            break
        case 404:
            throw Self.error(tr("The GitHub repository was not found (is it private?).", "No se encontró el repositorio de GitHub (¿es privado?)."))
        case 403, 429:
            throw Self.error(tr("GitHub limits checks per hour. Try again later.", "GitHub limita las consultas por hora. Inténtalo más tarde."))
        default:
            throw Self.error(tr("GitHub answered HTTP \(status).", "GitHub respondió HTTP \(status)."))
        }
        guard let items = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw Self.error(tr("Unexpected answer from GitHub.", "Respuesta inesperada de GitHub."))
        }
        return items.compactMap(Self.parseRelease)
    }

    private static func parseRelease(_ dict: [String: Any]) -> SlumberRelease? {
        guard (dict["draft"] as? Bool) != true,
              let tag = dict["tag_name"] as? String,
              let pageString = dict["html_url"] as? String,
              let pageURL = URL(string: pageString) else {
            return nil
        }
        let version = tag.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard version.first?.isNumber == true else { return nil }

        let assets = (dict["assets"] as? [[String: Any]] ?? []).compactMap { asset -> SlumberRelease.Asset? in
            guard let name = asset["name"] as? String,
                  let urlString = asset["browser_download_url"] as? String,
                  let url = URL(string: urlString) else { return nil }
            return SlumberRelease.Asset(name: name, downloadURL: url, sizeBytes: (asset["size"] as? NSNumber)?.int64Value)
        }
        func isArchive(_ asset: SlumberRelease.Asset, _ ext: String) -> Bool {
            asset.name.lowercased().hasSuffix(ext)
        }
        let preferred = assets.first { isArchive($0, ".zip") && $0.name.lowercased().contains("slumber") }
            ?? assets.first { isArchive($0, ".zip") }
            ?? assets.first { isArchive($0, ".dmg") && $0.name.lowercased().contains("slumber") }
            ?? assets.first { isArchive($0, ".dmg") }

        let title = (dict["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? tag
        return SlumberRelease(
            version: version,
            name: title,
            notes: dict["body"] as? String ?? "",
            pageURL: pageURL,
            isPrerelease: (dict["prerelease"] as? Bool) ?? false,
            asset: preferred
        )
    }

    /// Compares `x.y.z` versions numerically; `1.2.0-beta` is older than `1.2.0`.
    nonisolated static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func split(_ raw: String) -> (numbers: [Int], hasSuffix: Bool) {
            let parts = raw.split(separator: "-", maxSplits: 1)
            let numbers = (parts.first ?? "").split(separator: ".").map { Int($0) ?? 0 }
            return (numbers, parts.count > 1)
        }
        let a = split(lhs)
        let b = split(rhs)
        for index in 0..<max(a.numbers.count, b.numbers.count) {
            let x = index < a.numbers.count ? a.numbers[index] : 0
            let y = index < b.numbers.count ? b.numbers[index] : 0
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        if a.hasSuffix != b.hasSuffix { return a.hasSuffix ? .orderedAscending : .orderedDescending }
        return .orderedSame
    }

    // MARK: - Installing

    /// Downloads and installs the available release, then quits so the helper script can swap the app and reopen it.
    /// Releases without a `.zip`/`.dmg`, or Xcode builds, open the release page instead.
    func installAvailableUpdate() async {
        guard let release = availableRelease, !isBusy else { return }
        guard canInstall(release), let asset = release.asset else {
            NSWorkspace.shared.open(release.pageURL)
            return
        }

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("slumber-update-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            let archiveURL = workDir.appendingPathComponent(asset.name)

            status = .downloading(progress: 0)
            downloadDetailText = tr("Connecting…", "Conectando…")
            let downloader = NativeFileDownloader(destinationURL: archiveURL) { [weak self] progress, written, expected, bytesPerSecond in
                let done = ByteCountFormatter.string(fromByteCount: written, countStyle: .file)
                let total = expected > 0 ? " / " + ByteCountFormatter.string(fromByteCount: expected, countStyle: .file) : ""
                let detail = String(format: "%.1f MB/s · %@%@", bytesPerSecond / 1_048_576.0, done, total)
                Task { @MainActor [weak self] in
                    guard let self, case .downloading = self.status else { return }
                    self.status = .downloading(progress: progress)
                    self.downloadDetailText = detail
                }
            }
            _ = try await downloader.start(from: asset.downloadURL)

            status = .installing
            downloadDetailText = tr("Unpacking…", "Descomprimiendo…")
            let currentApp = Bundle.main.bundleURL
            let newApp = try await PackageManagerService.extractAppBundle(
                from: archiveURL,
                in: workDir,
                preferredAppName: currentApp.lastPathComponent
            )
            guard let newBundleID = Bundle(url: newApp)?.bundleIdentifier,
                  newBundleID == Bundle.main.bundleIdentifier else {
                throw Self.error(tr("The downloaded file is not Slumber.", "El archivo descargado no es Slumber."))
            }

            let script = workDir.appendingPathComponent("install-update.sh")
            try Self.installScript.write(to: script, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [
                script.path,
                String(ProcessInfo.processInfo.processIdentifier),
                newApp.path,
                currentApp.path,
                workDir.path,
            ]
            try process.run()

            UserDefaults.standard.set(release.version, forKey: Self.pendingInstallKey)
            downloadDetailText = tr("Restarting Slumber…", "Reiniciando Slumber…")
            try? await Task.sleep(for: .milliseconds(400))
            NSApplication.shared.terminate(nil)
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            downloadDetailText = nil
            status = .failed(tr("Could not install the update: \(error.localizedDescription)", "No se pudo instalar la actualización: \(error.localizedDescription)"))
        }
    }

    /// After an install restart: confirms the update (or reports that the old version is still running). Returns the
    /// message to show once, or `nil` when no install was pending.
    func consumeInstallResultMessage() -> String? {
        guard let expected = UserDefaults.standard.string(forKey: Self.pendingInstallKey) else { return nil }
        UserDefaults.standard.removeObject(forKey: Self.pendingInstallKey)
        if Self.compareVersions(SlumberVersion.marketing, expected) != .orderedAscending {
            return tr("Slumber updated to \(SlumberVersion.marketing).", "Slumber actualizado a \(SlumberVersion.marketing).")
        }
        return tr(
            "Slumber \(expected) could not be installed. Download it from the release page.",
            "No se pudo instalar Slumber \(expected). Descárgalo desde la página de la versión."
        )
    }

    /// Waits for Slumber to quit, swaps the bundle (rolling back if the copy fails), clears quarantine, and reopens it.
    private static let installScript = """
    #!/bin/sh
    pid="$1"; new_app="$2"; target="$3"; work_dir="$4"
    backup="${target%.app}.previous-update.app"
    tries=0
    while kill -0 "$pid" 2>/dev/null && [ "$tries" -lt 300 ]; do sleep 0.2; tries=$((tries + 1)); done
    rm -rf "$backup"
    if mv "$target" "$backup"; then
        if /usr/bin/ditto "$new_app" "$target"; then
            rm -rf "$backup"
        else
            rm -rf "$target"
            mv "$backup" "$target"
        fi
    fi
    /usr/bin/xattr -dr com.apple.quarantine "$target" 2>/dev/null
    /usr/bin/open "$target"
    rm -rf "$work_dir"
    """

    private static func error(_ message: String) -> NSError {
        NSError(domain: "SlumberUpdates", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
