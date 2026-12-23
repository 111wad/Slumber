import Foundation
import Observation

/// The 3D models of controllers the user downloaded, their downloads, and the color chosen for each one.
///
/// Nothing is downloaded or deleted on its own. A controller without its model shows up as the
/// generic one, which comes with the app.
@MainActor
@Observable
final class ControllerModelStore {
    static let shared = ControllerModelStore()

    enum Download: Equatable {
        case waiting
        /// From 0 to 1.
        case running(Double)
        case failed(String)
    }

    /// Every model.
    let catalog: [ControllerModelManifest]
    /// The ones that come with the app.
    private let includedIDs: Set<String>
    private(set) var downloadedIDs: Set<String> = []
    /// Only the ones waiting, running or failed.
    private(set) var downloads: [String: Download] = [:]
    /// ID of the color of each model. The ones in their first color are left out.
    private(set) var colorIDs: [String: String]

    @ObservationIgnored var onDownloaded: (([ControllerModelManifest]) -> Void)?

    private var task: Task<Void, Never>?
    @ObservationIgnored private let models: DownloadableControllerModels
    @ObservationIgnored private let defaults: UserDefaults
    private static let colorsKey = "slumber.controllerModelColors"

    init(models: DownloadableControllerModels = DownloadableControllerModels(), defaults: UserDefaults = .standard) {
        self.models = models
        self.defaults = defaults
        do {
            catalog = try models.manifests()
        } catch {
            catalog = []
            SlumberLog.write("The list of 3D models cannot be read: \(error)")
        }
        includedIDs = Set(catalog.filter(models.isIncluded).map(\.id))
        colorIDs = defaults.dictionary(forKey: Self.colorsKey) as? [String: String] ?? [:]
        refresh()
    }

    /// Looks at the disk again: the files may have been changed outside Slumber.
    func refresh() {
        downloadedIDs = Set(downloadable.filter(models.isDownloaded).map(\.id))
    }

    func manifest(for controller: String, with buttons: Set<String>) -> ControllerModelManifest? {
        ControllerModelManifest.best(of: catalog, for: controller, with: buttons)
    }

    var generic: ControllerModelManifest? { catalog.first(where: \.isGeneric) }
    var downloadable: [ControllerModelManifest] { catalog.filter { !isIncluded($0) } }

    func isIncluded(_ manifest: ControllerModelManifest) -> Bool { includedIDs.contains(manifest.id) }
    func isDownloaded(_ manifest: ControllerModelManifest) -> Bool { downloadedIDs.contains(manifest.id) }
    /// Whether it can be shown: it came with the app, or it was downloaded.
    func isAvailable(_ manifest: ControllerModelManifest) -> Bool { isIncluded(manifest) || isDownloaded(manifest) }

    /// Bytes of the downloaded ones.
    var downloadedSize: Int { catalog.filter(isDownloaded).reduce(0) { $0 + $1.size } }

    static func sizeText(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    // MARK: Downloading

    var isDownloading: Bool { task != nil }

    /// One after another. One that fails does not stop the rest.
    func download(_ ids: Set<String>) {
        guard task == nil else { return }
        let chosen = catalog.filter { ids.contains($0.id) && !isAvailable($0) }
        guard !chosen.isEmpty else { return }
        downloads = Dictionary(uniqueKeysWithValues: chosen.map { ($0.id, .waiting) })
        task = Task {
            var finished: [ControllerModelManifest] = []
            for manifest in chosen where !Task.isCancelled {
                downloads[manifest.id] = .running(0)
                do {
                    try await fetch(manifest)
                    downloads[manifest.id] = nil
                    downloadedIDs.insert(manifest.id)
                    finished.append(manifest)
                } catch {
                    guard !Task.isCancelled else { break }
                    downloads[manifest.id] = .failed(error.localizedDescription)
                    SlumberLog.write("The 3D model \(manifest.id) could not be downloaded: \(error.localizedDescription)")
                }
            }
            // What was cancelled goes back to how it was.
            downloads = downloads.filter { if case .failed = $0.value { true } else { false } }
            task = nil
            if !finished.isEmpty { onDownloaded?(finished) }
        }
    }

    /// The models that were already complete stay.
    func cancelDownloads() {
        task?.cancel()
    }

    private func fetch(_ manifest: ControllerModelManifest) async throws {
        let destination = models.destination(of: manifest)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let downloader = NativeFileDownloader(destinationURL: destination, expectedSHA256: manifest.sha256) { [weak self] fraction, _, _, _ in
            Task { @MainActor [weak self] in
                // It may arrive when the download is already over.
                guard let self, case .running = self.downloads[manifest.id] else { return }
                self.downloads[manifest.id] = .running(fraction)
            }
        }
        try await downloader.start(from: manifest.download)
    }

    // MARK: Deleting

    /// The user already confirmed it. It can be downloaded again, and its color is remembered.
    func delete(_ manifest: ControllerModelManifest) throws {
        defer { refresh() }
        try FileManager.default.removeItem(at: models.destination(of: manifest))
    }

    // MARK: Colors

    func color(of manifest: ControllerModelManifest) -> ControllerModelManifest.Color? {
        manifest.color(colorIDs[manifest.id])
    }

    func setColor(_ id: String, of manifest: ControllerModelManifest) {
        guard manifest.colors.contains(where: { $0.id == id }) else { return }
        colorIDs[manifest.id] = id == manifest.colors.first?.id ? nil : id
        defaults.set(colorIDs, forKey: Self.colorsKey)
    }

    func changeColor(of manifest: ControllerModelManifest, by step: Int) {
        guard let index = manifest.colors.firstIndex(where: { $0.id == color(of: manifest)?.id }) else { return }
        let count = manifest.colors.count
        setColor(manifest.colors[(index + step + count) % count].id, of: manifest)
    }

    /// From a backup. Models and colors this version does not know are ignored.
    func importColors(_ imported: [String: String]) {
        for manifest in catalog {
            if let id = imported[manifest.id] ?? manifest.colors.first?.id { setColor(id, of: manifest) }
        }
    }
}
