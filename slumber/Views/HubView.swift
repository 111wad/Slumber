import AppKit
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

nonisolated enum HubCoverAppearance: String, Codable, CaseIterable, Equatable, Sendable {
    case dark
    case light

    var label: String { self == .dark ? tr("Dark mode", "Modo oscuro") : tr("Light mode", "Modo claro") }
    var shortLabel: String { self == .dark ? tr("Dark", "Oscuro") : tr("Light", "Claro") }
    var adjective: String { self == .dark ? tr("dark", "oscura") : tr("light", "clara") }
    var systemImage: String { self == .dark ? "moon.fill" : "sun.max.fill" }
}

nonisolated enum HubCoverOptionRow: Equatable, Sendable {
    case add(HubCoverAppearance)
    case select(HubCoverAppearance)
    case delete(HubCoverAppearance)
}

nonisolated struct HubSavedCover: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let fileName: String
    let label: String
    let addedAt: Date
    let appearance: HubCoverAppearance

    init(id: String, fileName: String, label: String, addedAt: Date, appearance: HubCoverAppearance = .dark) {
        self.id = id
        self.fileName = fileName
        self.label = label
        self.addedAt = addedAt
        self.appearance = appearance
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.fileName = try c.decode(String.self, forKey: .fileName)
        self.label = try c.decode(String.self, forKey: .label)
        self.addedAt = try c.decode(Date.self, forKey: .addedAt)
        self.appearance = try c.decodeIfPresent(HubCoverAppearance.self, forKey: .appearance) ?? .dark
    }
}

nonisolated struct HubCoverItemRecord: Codable, Equatable, Sendable {
    var activeDarkCoverID: String?
    var activeLightCoverID: String?
    var savedCovers: [HubSavedCover] = []

    enum CodingKeys: String, CodingKey {
        case activeCoverID
        case activeDarkCoverID
        case activeLightCoverID
        case savedCovers
    }

    init(activeDarkCoverID: String? = nil, activeLightCoverID: String? = nil, savedCovers: [HubSavedCover] = []) {
        self.activeDarkCoverID = activeDarkCoverID
        self.activeLightCoverID = activeLightCoverID
        self.savedCovers = savedCovers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let legacyActive = try c.decodeIfPresent(String.self, forKey: .activeCoverID)
        self.activeDarkCoverID = try c.decodeIfPresent(String.self, forKey: .activeDarkCoverID) ?? legacyActive
        self.activeLightCoverID = try c.decodeIfPresent(String.self, forKey: .activeLightCoverID)
        self.savedCovers = try c.decodeIfPresent([HubSavedCover].self, forKey: .savedCovers) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(activeDarkCoverID, forKey: .activeDarkCoverID)
        try c.encodeIfPresent(activeLightCoverID, forKey: .activeLightCoverID)
        try c.encode(savedCovers, forKey: .savedCovers)
    }

    func activeID(for appearance: HubCoverAppearance) -> String? {
        appearance == .dark ? activeDarkCoverID : activeLightCoverID
    }

    mutating func setActiveID(_ id: String?, for appearance: HubCoverAppearance) {
        if appearance == .dark {
            activeDarkCoverID = id
        } else {
            activeLightCoverID = id
        }
    }
}

nonisolated struct HubCoverBackupImage: Codable, Equatable, Sendable {
    let id: String
    let fileExtension: String
    let label: String
    let addedAt: Date
    let dataBase64: String
    let appearance: HubCoverAppearance

    init(id: String, fileExtension: String, label: String, addedAt: Date, dataBase64: String, appearance: HubCoverAppearance = .dark) {
        self.id = id
        self.fileExtension = fileExtension
        self.label = label
        self.addedAt = addedAt
        self.dataBase64 = dataBase64
        self.appearance = appearance
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.fileExtension = try c.decode(String.self, forKey: .fileExtension)
        self.label = try c.decode(String.self, forKey: .label)
        self.addedAt = try c.decode(Date.self, forKey: .addedAt)
        self.dataBase64 = try c.decode(String.self, forKey: .dataBase64)
        self.appearance = try c.decodeIfPresent(HubCoverAppearance.self, forKey: .appearance) ?? .dark
    }
}

nonisolated struct HubCoverBackupRecord: Codable, Equatable, Sendable {
    let activeDarkCoverID: String?
    let activeLightCoverID: String?
    let savedCovers: [HubCoverBackupImage]

    enum CodingKeys: String, CodingKey {
        case activeCoverID
        case activeDarkCoverID
        case activeLightCoverID
        case savedCovers
    }

    init(activeDarkCoverID: String?, activeLightCoverID: String?, savedCovers: [HubCoverBackupImage]) {
        self.activeDarkCoverID = activeDarkCoverID
        self.activeLightCoverID = activeLightCoverID
        self.savedCovers = savedCovers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let legacyActive = try c.decodeIfPresent(String.self, forKey: .activeCoverID)
        self.activeDarkCoverID = try c.decodeIfPresent(String.self, forKey: .activeDarkCoverID) ?? legacyActive
        self.activeLightCoverID = try c.decodeIfPresent(String.self, forKey: .activeLightCoverID)
        self.savedCovers = try c.decodeIfPresent([HubCoverBackupImage].self, forKey: .savedCovers) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(activeDarkCoverID, forKey: .activeDarkCoverID)
        try c.encodeIfPresent(activeLightCoverID, forKey: .activeLightCoverID)
        try c.encode(savedCovers, forKey: .savedCovers)
    }
}

private nonisolated struct HubCoverManifest: Codable, Sendable {
    var entries: [String: HubCoverItemRecord] = [:]
}

@MainActor
@Observable
final class HubCoverStore {
    static let shared = HubCoverStore()

    /// Aspect ratio of each Hub card (`tileAspect = 1.62`).
    static var recommendedResolutionSummary: String {
        tr(
            "1296 × 800 px (1620 × 1000 px in 4K · exact 1.62:1 / ~16:10 aspect ratio)",
            "1296 × 800 px (1620 × 1000 px en 4K · proporción exacta 1.62:1 / ~16:10)"
        )
    }

    private(set) var revision: Int = 0
    @ObservationIgnored private var manifestLoaded: Bool = false
    @ObservationIgnored private var manifest = HubCoverManifest()
    @ObservationIgnored private let imageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        return cache
    }()

    private init() {}

    private var coversDirectoryURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("Slumber/Covers", isDirectory: true)
    }

    private var manifestURL: URL? {
        coversDirectoryURL?.appendingPathComponent("index.json")
    }

    private static func safeKey(for itemID: String) -> String {
        String(itemID.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" })
    }

    private func itemDirectoryURL(for itemID: String) -> URL? {
        coversDirectoryURL?.appendingPathComponent(Self.safeKey(for: itemID), isDirectory: true)
    }

    private func coverFileURL(itemID: String, fileName: String) -> URL? {
        itemDirectoryURL(for: itemID)?.appendingPathComponent(fileName)
    }

    private func ensureLoaded() {
        guard !manifestLoaded else { return }
        manifestLoaded = true
        guard let dir = coversDirectoryURL else { return }
        let fm = FileManager.default

        if let manifestURL, let data = try? Data(contentsOf: manifestURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if let decoded = try? decoder.decode(HubCoverManifest.self, from: data) {
                manifest = decoded
            }
        }

        // Prune entries whose physical file no longer exists
        var dirty = false
        for (itemID, var record) in manifest.entries {
            let before = record.savedCovers.count
            record.savedCovers.removeAll { cover in
                guard let url = coverFileURL(itemID: itemID, fileName: cover.fileName) else { return true }
                return !fm.fileExists(atPath: url.path)
            }
            var recordChanged = record.savedCovers.count != before
            if let activeDark = record.activeDarkCoverID,
               !record.savedCovers.contains(where: { $0.id == activeDark && $0.appearance == .dark }) {
                record.activeDarkCoverID = nil
                recordChanged = true
            }
            if let activeLight = record.activeLightCoverID,
               !record.savedCovers.contains(where: { $0.id == activeLight && $0.appearance == .light }) {
                record.activeLightCoverID = nil
                recordChanged = true
            }
            if recordChanged {
                manifest.entries[itemID] = record
                dirty = true
            }
            if record.savedCovers.isEmpty && record.activeDarkCoverID == nil && record.activeLightCoverID == nil {
                manifest.entries.removeValue(forKey: itemID)
                dirty = true
            }
        }

        // Automatic migration from the previous build's simple `<safeID>.img` format
        if let legacyFiles = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for fileURL in legacyFiles where fileURL.pathExtension == "img" {
                let itemKey = fileURL.deletingPathExtension().lastPathComponent
                guard !itemKey.isEmpty, manifest.entries[itemKey] == nil else { continue }
                let newID = UUID().uuidString
                let newName = "\(newID).img"
                let targetDir = dir.appendingPathComponent(itemKey, isDirectory: true)
                let targetURL = targetDir.appendingPathComponent(newName)
                do {
                    try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
                    try fm.moveItem(at: fileURL, to: targetURL)
                    let saved = HubSavedCover(id: newID, fileName: newName, label: tr("Cover 1", "Carátula 1"), addedAt: Date(), appearance: .dark)
                    manifest.entries[itemKey] = HubCoverItemRecord(activeDarkCoverID: newID, activeLightCoverID: nil, savedCovers: [saved])
                    dirty = true
                } catch {
                    continue
                }
            }
        }

        if dirty {
            saveManifest()
        }
    }

    private func saveManifest() {
        guard let dir = coversDirectoryURL, let manifestURL else { return }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(manifest)
            try data.write(to: manifestURL, options: .atomic)
        } catch {
            return
        }
    }

    private func loadImage(itemID: String, cover: HubSavedCover) -> NSImage? {
        let cacheKey = "\(itemID)::\(cover.id)" as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        guard let url = coverFileURL(itemID: itemID, fileName: cover.fileName),
              let loaded = NSImage(contentsOf: url) else {
            return nil
        }
        imageCache.setObject(loaded, forKey: cacheKey)
        return loaded
    }

    func savedCovers(for itemID: String, appearance: HubCoverAppearance) -> [HubSavedCover] {
        _ = revision
        ensureLoaded()
        return (manifest.entries[itemID]?.savedCovers ?? []).filter { $0.appearance == appearance }
    }

    func hasAnySavedCovers(for itemID: String) -> Bool {
        _ = revision
        ensureLoaded()
        return !(manifest.entries[itemID]?.savedCovers.isEmpty ?? true)
    }

    func activeCoverID(for itemID: String, appearance: HubCoverAppearance) -> String? {
        _ = revision
        ensureLoaded()
        return manifest.entries[itemID]?.activeID(for: appearance)
    }

    /// Shared, ordered list of cover rows for `AppOptionsView` and controller navigation.
    func optionRows(for itemID: String) -> [HubCoverOptionRow] {
        var rows: [HubCoverOptionRow] = []
        for appearance in HubCoverAppearance.allCases {
            rows.append(.add(appearance))
            if !savedCovers(for: itemID, appearance: appearance).isEmpty {
                rows.append(.select(appearance))
            }
            if activeCoverID(for: itemID, appearance: appearance) != nil {
                rows.append(.delete(appearance))
            }
        }
        return rows
    }

    func activeCoverSummary(for itemID: String, appearance: HubCoverAppearance) -> String {
        let covers = savedCovers(for: itemID, appearance: appearance)
        let total = covers.count + 1
        guard let activeID = activeCoverID(for: itemID, appearance: appearance),
              let idx = covers.firstIndex(where: { $0.id == activeID }) else {
            return tr("Default (1/\(total))", "Básica (1/\(total))")
        }
        let label = covers[idx].label
        let short = label.count > 16 ? "\(label.prefix(15))…" : label
        return "\(short) (\(idx + 2)/\(total))"
    }

    func image(for itemID: String, isLightTheme: Bool) -> NSImage? {
        _ = revision
        ensureLoaded()
        let appearance: HubCoverAppearance = isLightTheme ? .light : .dark
        guard let record = manifest.entries[itemID],
              let activeID = record.activeID(for: appearance),
              let cover = record.savedCovers.first(where: { $0.id == activeID && $0.appearance == appearance }) else {
            return nil
        }
        return loadImage(itemID: itemID, cover: cover)
    }

    func image(for itemID: String, cover: HubSavedCover) -> NSImage? {
        _ = revision
        ensureLoaded()
        return loadImage(itemID: itemID, cover: cover)
    }

    func selectCover(id: String?, for itemID: String, appearance: HubCoverAppearance) {
        ensureLoaded()
        guard var record = manifest.entries[itemID] else { return }
        if let id, !record.savedCovers.contains(where: { $0.id == id && $0.appearance == appearance }) { return }
        guard record.activeID(for: appearance) != id else { return }
        record.setActiveID(id, for: appearance)
        manifest.entries[itemID] = record
        saveManifest()
        revision += 1
    }

    func cycleCover(for itemID: String, appearance: HubCoverAppearance, step: Int = 1) {
        ensureLoaded()
        let covers = (manifest.entries[itemID]?.savedCovers ?? []).filter { $0.appearance == appearance }
        guard !covers.isEmpty else { return }
        let order: [String?] = [nil] + covers.map { Optional($0.id) }
        let current = manifest.entries[itemID]?.activeID(for: appearance)
        let currentIdx = order.firstIndex(of: current) ?? 0
        let nextIdx = (currentIdx + step % order.count + order.count) % order.count
        selectCover(id: order[nextIdx], for: itemID, appearance: appearance)
    }

    func pickCover(for itemID: String, title: String, appearance: HubCoverAppearance) {
        ensureLoaded()
        let panel = NSOpenPanel()
        panel.title = tr(
            "Add \(appearance.shortLabel.lowercased()) cover for \(title)",
            "Añadir carátula (\(appearance.shortLabel.lowercased())) para \(title)"
        )
        panel.message = tr(
            "\(appearance.label) · Ideal resolution: \(Self.recommendedResolutionSummary). PNG, JPG, or WebP. An internal copy is stored and won't be lost even if you delete the original file.",
            "\(appearance.label) · Resolución ideal: \(Self.recommendedResolutionSummary). PNG, JPG o WebP. Se guarda una copia interna y no se pierde aunque borres el archivo original."
        )
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK,
              let sourceURL = panel.url,
              let dir = itemDirectoryURL(for: itemID),
              let loaded = NSImage(contentsOf: sourceURL) else {
            return
        }
        let ext = sourceURL.pathExtension.lowercased()
        let safeExt = ["png", "jpg", "jpeg", "webp", "heic", "tiff", "bmp"].contains(ext) ? ext : "img"
        let newID = UUID().uuidString
        let fileName = "\(newID).\(safeExt)"
        let destURL = dir.appendingPathComponent(fileName)

        var record = manifest.entries[itemID] ?? HubCoverItemRecord()
        let sameModeCovers = record.savedCovers.filter { $0.appearance == appearance }
        let rawBase = sourceURL.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseLabel = rawBase.isEmpty ? tr("Cover \(sameModeCovers.count + 1)", "Carátula \(sameModeCovers.count + 1)") : rawBase
        var finalLabel = baseLabel
        var suffix = 2
        while sameModeCovers.contains(where: { $0.label.caseInsensitiveCompare(finalLabel) == .orderedSame }) {
            finalLabel = "\(baseLabel) \(suffix)"
            suffix += 1
        }

        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            let saved = HubSavedCover(id: newID, fileName: fileName, label: finalLabel, addedAt: Date(), appearance: appearance)
            record.savedCovers.append(saved)
            record.setActiveID(newID, for: appearance)
            manifest.entries[itemID] = record
            imageCache.setObject(loaded, forKey: "\(itemID)::\(newID)" as NSString)
            saveManifest()
            revision += 1
        } catch {
            return
        }
    }

    func deleteActiveCover(for itemID: String, appearance: HubCoverAppearance) {
        ensureLoaded()
        guard let activeID = manifest.entries[itemID]?.activeID(for: appearance) else { return }
        deleteCover(id: activeID, for: itemID)
    }

    func deleteCover(id: String, for itemID: String) {
        ensureLoaded()
        guard var record = manifest.entries[itemID],
              let idx = record.savedCovers.firstIndex(where: { $0.id == id }) else {
            return
        }
        let removed = record.savedCovers.remove(at: idx)
        if let url = coverFileURL(itemID: itemID, fileName: removed.fileName) {
            try? FileManager.default.removeItem(at: url)
        }
        imageCache.removeObject(forKey: "\(itemID)::\(removed.id)" as NSString)
        if record.activeID(for: removed.appearance) == id {
            let remainingSameMode = record.savedCovers.filter { $0.appearance == removed.appearance }
            record.setActiveID(remainingSameMode.last?.id, for: removed.appearance)
        }
        if record.savedCovers.isEmpty {
            manifest.entries.removeValue(forKey: itemID)
        } else {
            manifest.entries[itemID] = record
        }
        saveManifest()
        revision += 1
    }

    // MARK: - JSON Backup Export / Import

    func exportBackup() -> [String: HubCoverBackupRecord] {
        ensureLoaded()
        var result: [String: HubCoverBackupRecord] = [:]
        for (itemID, record) in manifest.entries {
            var exportedImages: [HubCoverBackupImage] = []
            for cover in record.savedCovers {
                guard let url = coverFileURL(itemID: itemID, fileName: cover.fileName),
                      let rawData = try? Data(contentsOf: url),
                      !rawData.isEmpty else { continue }
                let origExt = (cover.fileName as NSString).pathExtension.lowercased()
                let (encodedData, finalExt) = Self.preparedExportData(from: rawData, fileExtension: origExt.isEmpty ? "img" : origExt)
                exportedImages.append(
                    HubCoverBackupImage(
                        id: cover.id,
                        fileExtension: finalExt,
                        label: cover.label,
                        addedAt: cover.addedAt,
                        dataBase64: encodedData.base64EncodedString(),
                        appearance: cover.appearance
                    )
                )
            }
            if !exportedImages.isEmpty {
                let validDark = record.activeDarkCoverID.flatMap { id in
                    exportedImages.contains(where: { $0.id == id && $0.appearance == .dark }) ? id : nil
                }
                let validLight = record.activeLightCoverID.flatMap { id in
                    exportedImages.contains(where: { $0.id == id && $0.appearance == .light }) ? id : nil
                }
                result[itemID] = HubCoverBackupRecord(
                    activeDarkCoverID: validDark,
                    activeLightCoverID: validLight,
                    savedCovers: exportedImages
                )
            }
        }
        return result
    }

    @discardableResult
    func importBackup(_ backup: [String: HubCoverBackupRecord]) -> Int {
        ensureLoaded()
        guard let rootDir = coversDirectoryURL else { return 0 }
        let fm = FileManager.default
        var importedCount = 0

        // Clear previous backup covers and safely rebuild them inside `Covers/`
        try? fm.createDirectory(at: rootDir, withIntermediateDirectories: true)
        for (oldItemID, oldRecord) in manifest.entries {
            for cover in oldRecord.savedCovers {
                if let url = coverFileURL(itemID: oldItemID, fileName: cover.fileName) {
                    try? fm.removeItem(at: url)
                }
            }
        }
        manifest = HubCoverManifest()
        imageCache.removeAllObjects()

        for (itemID, backupRecord) in backup {
            guard let itemDir = itemDirectoryURL(for: itemID) else { continue }
            var savedList: [HubSavedCover] = []
            for img in backupRecord.savedCovers {
                guard let data = Data(base64Encoded: img.dataBase64), !data.isEmpty else { continue }
                let safeID = Self.safeKey(for: img.id)
                guard !safeID.isEmpty else { continue }
                let cleanExt = img.fileExtension.lowercased().filter(\.isLetter)
                let safeExt = ["png", "jpg", "jpeg", "webp", "heic", "tiff", "bmp"].contains(cleanExt) ? cleanExt : "img"
                let fileName = "\(safeID).\(safeExt)"
                let destURL = itemDir.appendingPathComponent(fileName)
                do {
                    try fm.createDirectory(at: itemDir, withIntermediateDirectories: true)
                    try data.write(to: destURL, options: .atomic)
                    savedList.append(HubSavedCover(id: img.id, fileName: fileName, label: img.label, addedAt: img.addedAt, appearance: img.appearance))
                    importedCount += 1
                } catch {
                    continue
                }
            }
            if !savedList.isEmpty {
                let validDark = backupRecord.activeDarkCoverID.flatMap { id in
                    savedList.contains(where: { $0.id == id && $0.appearance == .dark }) ? id : nil
                }
                let validLight = backupRecord.activeLightCoverID.flatMap { id in
                    savedList.contains(where: { $0.id == id && $0.appearance == .light }) ? id : nil
                }
                manifest.entries[itemID] = HubCoverItemRecord(
                    activeDarkCoverID: validDark,
                    activeLightCoverID: validLight,
                    savedCovers: savedList
                )
            }
        }

        saveManifest()
        revision += 1
        return importedCount
    }

    /// Keeps the file intact if it is ≤ 900 KB; if it is larger, scales it down to at most 1620 px to keep the JSON small.
    private static func preparedExportData(from rawData: Data, fileExtension: String) -> (Data, String) {
        guard rawData.count > 900_000,
              let image = NSImage(data: rawData),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return (rawData, fileExtension)
        }
        let maxSide: CGFloat = 1620
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let scale = min(1.0, maxSide / max(width, height))
        let targetW = max(1, Int((width * scale).rounded()))
        let targetH = max(1, Int((height * scale).rounded()))

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: targetW,
            pixelsHigh: targetH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return (rawData, fileExtension)
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: targetW, height: targetH))
        NSGraphicsContext.restoreGraphicsState()

        let hasAlpha: Bool = switch cgImage.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly: true
        default: false
        }
        if hasAlpha, let png = rep.representation(using: .png, properties: [:]) {
            return png.count < rawData.count ? (png, "png") : (rawData, fileExtension)
        }
        if let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) {
            return jpeg.count < rawData.count ? (jpeg, "jpg") : (rawData, fileExtension)
        }
        return (rawData, fileExtension)
    }
}

struct HubView: View {
    let items: [HubAppItem]
    let pinnedItemIDs: Set<String>
    let reorderingItemID: String?
    @Binding var focusedIndex: Int
    @Binding var isQuitButtonFocused: Bool
    let theme: SlumberTheme
    let displayMode: ActiveDisplayMode
    let gamepadManager: GamepadManager
    let audioOutput: AudioOutputService
    let networkMonitor: NetworkStatusMonitor
    let macBatteryMonitor: MacBatteryMonitor
    let launcher: AppLauncherService
    let packageManager: PackageManagerService
    let spontrolHubIcon: SpontrolHubIcon
    let toastMessage: String?
    let onSelectItem: (HubAppItem) -> Void
    let onOpenAppOptions: (HubAppItem) -> Void
    let onStartReordering: (HubAppItem) -> Void
    let onMoveItemToIndex: (String, Int) -> Void
    let onFinishReordering: () -> Void
    let onCancelReordering: () -> Void
    let onOpenPackages: () -> Void
    let onOpenSettings: () -> Void
    let onOpenRadar: () -> Void
    let onRequestQuit: () -> Void

    @State private var draggingItemID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.slumberTopSafeInset) private var topSafeInset
    private let coverStore = HubCoverStore.shared

    private var isOrganizing: Bool {
        reorderingItemID != nil || draggingItemID != nil
    }

    private var columnCount: Int {
        displayMode.hubColumnCount
    }

    var body: some View {
        GeometryReader { proxy in
            let isTV = displayMode == .tv
            let horizontalPadding = max(isTV ? 64 : 44, min(96, proxy.size.width * (isTV ? 0.065 : 0.055)))
            let gridSpacing: CGFloat = isTV ? 30 : 24
            let tileAspect: CGFloat = 1.62

            ZStack {
                // Fills the window. The backdrop is in `ContentView`.
                Color.clear

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, horizontalPadding)
                        .padding(.top, max(isTV ? 34 : 24, topSafeInset + 8))
                        .padding(.bottom, isTV ? 4 : 0)
                        .zIndex(10)

                    Spacer(minLength: 4)

                    ScrollViewReader { scrollProxy in
                        let topRowCount = min(columnCount, items.count)
                        let topItems = Array(items.prefix(topRowCount))
                        let remainingItems = Array(items.dropFirst(topRowCount))

                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: isTV ? 38 : 30) {
                                // Top row of favorites inside a floating macOS 27 / Apple TV-style Dock
                                if !topItems.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        if isOrganizing {
                                            HStack(spacing: 6) {
                                                Image(systemName: "dock.rectangle")
                                                    .font(.system(size: 10, weight: .semibold))
                                                Text("DOCK")
                                                    .font(.system(size: 10.5, weight: .medium, design: .default))
                                                    .tracking(0.6)
                                            }
                                            .foregroundStyle(theme.accentPrimary)
                                            .padding(.leading, 4)
                                        }

                                        SlumberGrid(columns: columnCount, spacing: gridSpacing, rowSpacing: isTV ? 30 : 22) {
                                            ForEach(Array(topItems.enumerated()), id: \.element.id) { index, item in
                                                hubTileView(item: item, index: index, tileAspect: tileAspect, isTV: isTV)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, isTV ? 24 : 18)
                                    .padding(.top, isTV ? 22 : 16)
                                    .padding(.bottom, isTV ? 10 : 8)
                                    .slumberMacOSPanelSurface(
                                        theme: theme,
                                        cornerRadius: isTV ? 28 : 24,
                                        fill: theme.dockSurface
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: isTV ? 28 : 24, style: .continuous)
                                            .strokeBorder(
                                                isOrganizing ? theme.accentPrimary.opacity(0.45) : .clear,
                                                lineWidth: 1.5
                                            )
                                    )
                                    .padding(.horizontal, isTV ? -24 : -18)
                                }

                                if !remainingItems.isEmpty {
                                    SlumberGrid(columns: columnCount, spacing: gridSpacing, rowSpacing: isTV ? 38 : 30) {
                                        ForEach(Array(remainingItems.enumerated()), id: \.element.id) { offset, item in
                                            hubTileView(item: item, index: topRowCount + offset, tileAspect: tileAspect, isTV: isTV)
                                        }
                                    }
                                }
                            }
                            .animation(.spring(response: 0.28, dampingFraction: 0.84), value: items.map(\.id))
                            .padding(.horizontal, horizontalPadding)
                            .padding(.top, isTV ? 48 : 34)
                            .padding(.bottom, isTV ? 52 : 40)
                        }
                        .scrollClipDisabled(true)
                        .onChange(of: focusedIndex) { _, newIndex in
                            guard items.indices.contains(newIndex) else { return }
                            withAnimation(.easeOut(duration: 0.2)) {
                                scrollProxy.scrollTo(items[newIndex].id, anchor: .center)
                            }
                        }
                    }
                    .zIndex(1)

                    Spacer(minLength: 4)

                    bottomBar
                        .padding(.horizontal, horizontalPadding)
                        .padding(.bottom, isTV ? 30 : 22)
                        .zIndex(10)
                }

                if let toastMessage {
                    VStack {
                        Spacer()
                        toastBanner(toastMessage)
                            .padding(.bottom, 84)
                    }
                    .zIndex(20)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
    }

    private func hubTileView(item: HubAppItem, index: Int, tileAspect: CGFloat, isTV: Bool) -> some View {
        let isGrabbed = (reorderingItemID == item.id) || (draggingItemID == item.id)
        return AppleTVAppTile(
            item: item,
            appIcon: resolvedAppIcon(for: item),
            customCover: coverStore.image(for: item.id, isLightTheme: theme.usesLightCovers),
            isRunning: launcher.isRunning(item),
            isPinned: pinnedItemIDs.contains(item.id),
            isOrganizing: isOrganizing,
            isGrabbed: isGrabbed,
            jiggleReversed: index.isMultiple(of: 2),
            reduceMotion: reduceMotion,
            theme: theme,
            accent: theme.accent(for: item.accentIndex),
            isFocused: !isQuitButtonFocused && focusedIndex == index,
            tileAspect: tileAspect,
            isTVMode: isTV
        )
        .onHover { hovering in
            if hovering && reorderingItemID == nil && (isQuitButtonFocused || focusedIndex != index) {
                withAnimation(.easeOut(duration: 1.0 / 6.0)) {
                    isQuitButtonFocused = false
                    focusedIndex = index
                }
            }
        }
        .onTapGesture {
            if let grabbedID = reorderingItemID {
                if grabbedID == item.id {
                    onFinishReordering()
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        onMoveItemToIndex(grabbedID, index)
                        focusedIndex = index
                    }
                }
                return
            }
            isQuitButtonFocused = false
            focusedIndex = index
            onSelectItem(item)
        }
        .onDrag {
            draggingItemID = item.id
            focusedIndex = index
            return NSItemProvider(object: item.id as NSString)
        }
        .onDrop(
            of: [.text],
            delegate: HubTileDropDelegate(
                targetIndex: index,
                items: items,
                draggedItemID: $draggingItemID,
                onMove: { movedID, target in
                    onMoveItemToIndex(movedID, target)
                    focusedIndex = target
                }
            )
        )
        .contextMenu {
            Button(tr("Open \(item.title)", "Abrir \(item.title)")) {
                isQuitButtonFocused = false
                focusedIndex = index
                onSelectItem(item)
            }
            Button(tr("Organize & Move Apps", "Organizar y mover apps")) {
                isQuitButtonFocused = false
                focusedIndex = index
                onStartReordering(item)
            }
            Button(tr("\(item.title) Options…", "Opciones de \(item.title)…")) {
                isQuitButtonFocused = false
                focusedIndex = index
                onOpenAppOptions(item)
            }
            Divider()
            ForEach(HubCoverAppearance.allCases, id: \.self) { appearance in
                Button(
                    tr(
                        "Add Cover (\(appearance.shortLabel.lowercased()))…",
                        "Añadir carátula (\(appearance.shortLabel.lowercased()))…"
                    )
                ) {
                    coverStore.pickCover(for: item.id, title: item.title, appearance: appearance)
                }
                let saved = coverStore.savedCovers(for: item.id, appearance: appearance)
                if !saved.isEmpty {
                    let activeID = coverStore.activeCoverID(for: item.id, appearance: appearance)
                    Menu(tr("Active \(appearance.adjective) cover", "Carátula \(appearance.adjective) activa")) {
                        Button(
                            activeID == nil
                                ? tr("✓ Basic (default)", "✓ Básica (predeterminada)")
                                : tr("Basic (default)", "Básica (predeterminada)")
                        ) {
                            coverStore.selectCover(id: nil, for: item.id, appearance: appearance)
                        }
                        Divider()
                        ForEach(saved) { cover in
                            Button(activeID == cover.id ? "✓ \(cover.label)" : cover.label) {
                                coverStore.selectCover(id: cover.id, for: item.id, appearance: appearance)
                            }
                        }
                    }
                }
            }
        }
    }

    private func resolvedAppIcon(for item: HubAppItem) -> NSImage? {
        switch item.action {
        case .launchExternal(let target):
            return launcher.icon(for: target)
        case .launchCustomApp(let customApp):
            return launcher.icon(forAppPath: customApp.appPath)
        case .openSpotify:
            return launcher.spontrolHubIconImage(for: spontrolHubIcon)
        case .openYouTubeTV, .openPackages, .openRadar, .openSettings:
            return nil
        }
    }

    private var topBar: some View {
        let controllers = gamepadManager.connectedControllers
        let activeAudio = audioOutput.activePersonalAudioDevice
        let compactControllers = controllers.count >= 2
        let ultraCompactControllers = controllers.count >= 3 || (controllers.count >= 2 && packageManager.isBusy)

        return HStack(spacing: 12) {
            HStack(spacing: 10) {
                SlumberLogoImage(size: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(Color.white.opacity(theme.isLight ? 0.55 : 0.20), lineWidth: 0.9)
                    )

                Text("Slumber")
                    .font(theme.titleFont(size: 22, weight: .medium))
                    .tracking(theme.titleDesign == .serif ? 0.0 : -0.45)
                    .foregroundStyle(theme.textPrimary)
            }
            .fixedSize()

            Spacer(minLength: 8)

            HStack(spacing: 7) {
                if packageManager.isBusy {
                    Button(action: onOpenPackages) {
                        downloadProgressPill
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                if controllers.isEmpty {
                    Button(action: onOpenRadar) {
                        emptyControllerPill
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(controllers) { controller in
                        Button(action: onOpenRadar) {
                            controllerPill(
                                for: controller,
                                isActive: controller.id == gamepadManager.activeControllerID,
                                compact: compactControllers,
                                ultraCompact: ultraCompactControllers
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let activeAudio {
                    personalAudioPill(
                        for: activeAudio,
                        isActive: true,
                        showName: activeAudio.battery == nil && !activeAudio.isWired
                    )
                }

                if displayMode == .macbook, let battery = macBatteryMonitor.reading {
                    Button {
                        macBatteryMonitor.refresh()
                        onOpenSettings()
                    } label: {
                        macBookCombinedPill(battery)
                    }
                    .buttonStyle(.plain)
                } else {
                    if let battery = macBatteryMonitor.reading {
                        macBatteryPill(battery)
                    }

                    Button(action: onOpenSettings) {
                        displayModePill
                    }
                    .buttonStyle(.plain)
                }

                networkStatusPill

                Button(action: onOpenSettings) {
                    paletteStatusPill
                }
                .buttonStyle(.plain)

                clockPill
                    .layoutPriority(1)

                quitSlumberButton
                    .layoutPriority(1)
            }
        }
    }

    private var downloadProgressPill: some View {
        let progress = packageManager.downloadProgress ?? 0
        let pctText = packageManager.downloadProgress != nil ? "\(Int(progress * 100))%" : "…"
        return HStack(spacing: 8) {
            ProgressView()
                .controlSize(.mini)
                .tint(theme.accentPrimary)

            Text(packageManager.busyStatusText.isEmpty ? tr("Downloading…", "Descargando…") : packageManager.busyStatusText)
                .font(.system(size: 12, weight: .semibold, design: .default))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)

            Text(pctText)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accentPrimary)

            if let speed = packageManager.downloadSpeedText {
                Text("· \(speed)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    theme.surfacePill
                    theme.accentPrimary.opacity(0.22)
                        .frame(width: max(0, geo.size.width * CGFloat(progress)))
                }
            }
            .clipShape(Capsule())
        )
        .overlay(Capsule().strokeBorder(theme.borderElevated, lineWidth: 1))
    }

    private var emptyControllerPill: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(theme.disconnectedIndicator)
                .frame(width: 6, height: 6)

            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.textMuted)

            Text(tr("No controller", "Sin mando"))
                .font(.system(size: 12, weight: .medium, design: .default))
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .slumberMacOSPillSurface(theme: theme)
    }

    private func controllerPill(
        for controller: ConnectedGamepadInfo,
        isActive: Bool,
        compact: Bool,
        ultraCompact: Bool
    ) -> some View {
        let label = ultraCompact ? controller.ultraShortName : (compact ? controller.shortName : controller.name)
        let tooltip: String
        if let battery = controller.battery {
            let chargingSuffix = battery.isCharging ? tr(" (charging)", " (cargando)") : ""
            tooltip = tr(
                "\(controller.name) · Battery \(battery.percentage)%\(chargingSuffix)",
                "\(controller.name) · Batería \(battery.percentage)%\(chargingSuffix)"
            )
        } else if controller.isWired {
            tooltip = tr("\(controller.name) · Connected via cable", "\(controller.name) · Conectado por cable")
        } else {
            tooltip = controller.name
        }

        return HStack(spacing: 6) {
            Circle()
                .fill(isActive ? theme.connectedIndicator : theme.connectedIndicator.opacity(0.45))
                .frame(width: 6, height: 6)

            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.textPrimary)

            Text(label)
                .font(.system(size: 12, weight: .medium, design: .default))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)

            if let battery = controller.battery {
                HStack(spacing: 3) {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(
                            battery.isLow
                                ? theme.disconnectedIndicator
                                : (battery.isCharging ? theme.connectedIndicator : theme.accentPrimary)
                        )
                    Text("\(battery.percentage)%")
                        .font(.system(size: 11.5, weight: .semibold, design: .default))
                        .monospacedDigit()
                        .foregroundStyle(battery.isLow ? theme.disconnectedIndicator : theme.textPrimary)
                }
                .padding(.leading, 2)
            } else if controller.isWired {
                Image(systemName: "cable.connector")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.leading, 1)
            }
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .slumberMacOSPillSurface(
            theme: theme,
            borderColor: (isActive && compact) ? theme.borderElevated : nil
        )
        .help(tooltip)
    }

    private func personalAudioPill(for device: AudioOutputDevice, isActive: Bool, showName: Bool) -> some View {
        let lowColor = theme.isLight ? Color(hex: 0xB91C1C) : Color(hex: 0xF87171)
        let isLow = device.battery?.isLow ?? false
        let detail: String = if let battery = device.battery, !battery.detailLabel.isEmpty {
            "\(device.name) · \(battery.detailLabel)"
        } else if device.isWired {
            tr("\(device.name) · Connected via cable", "\(device.name) · Conectado por cable")
        } else {
            device.name
        }

        return HStack(spacing: 5) {
            Image(systemName: device.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isActive ? theme.accentPrimary : theme.textSecondary)

            if showName {
                Text(device.shortLabel)
                    .font(.system(size: 11.5, weight: .medium, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .lineLimit(1)
            }

            if let battery = device.battery {
                if let percent = battery.summaryPercent {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isLow ? lowColor : theme.connectedIndicator)
                    Text("\(percent)%")
                        .font(.system(size: 11.5, weight: .semibold, design: .default))
                        .monospacedDigit()
                        .foregroundStyle(isLow ? lowColor : theme.textPrimary)
                } else if let casePct = battery.casePercent {
                    Text(tr("Case \(casePct)%", "Caja \(casePct)%"))
                        .font(.system(size: 11, weight: .medium, design: .default))
                        .monospacedDigit()
                        .foregroundStyle(theme.textPrimary)
                }
            } else if device.isWired {
                Image(systemName: "cable.connector")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
            }
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .slumberMacOSPillSurface(theme: theme, borderColor: isLow ? lowColor.opacity(0.45) : nil)
        .help(detail)
        .onTapGesture {
            audioOutput.refreshDevices(forceBatteryRefresh: true)
        }
    }

    private var networkStatusPill: some View {
        HStack(spacing: 6) {
            Image(systemName: networkMonitor.symbolName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(networkMonitor.quality.color)

            Text(networkMonitor.speedLabel)
                .font(.system(size: 11.5, weight: .semibold, design: .default))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .slumberMacOSPillSurface(theme: theme, borderColor: networkMonitor.quality.color.opacity(0.32))
        .onTapGesture {
            networkMonitor.refreshMetrics(forceSpeedTest: true)
        }
    }

    private func macBatteryIconColor(_ battery: MacBatteryReading) -> Color {
        switch battery.state {
        case .charging, .full:
            theme.isLight ? Color(hex: 0x15803D) : Color(hex: 0x4ADE80)
        case .pausedOrLimited:
            theme.isLight ? Color(hex: 0xB45309) : Color(hex: 0xFBBF24)
        case .discharging:
            battery.isLow ? (theme.isLight ? Color(hex: 0xB91C1C) : Color(hex: 0xF87171)) : theme.textPrimary
        }
    }

    private func macBatteryBorderColor(_ battery: MacBatteryReading, iconColor: Color) -> Color? {
        switch battery.state {
        case .charging, .full:
            iconColor.opacity(0.38)
        case .pausedOrLimited:
            iconColor.opacity(0.42)
        case .discharging:
            battery.isLow ? iconColor.opacity(0.42) : nil
        }
    }

    private func macBookCombinedPill(_ battery: MacBatteryReading) -> some View {
        let iconColor = macBatteryIconColor(battery)
        let borderColor = macBatteryBorderColor(battery, iconColor: iconColor)

        return HStack(spacing: 7) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)

            Text(displayMode.label)
                .font(.system(size: 12, weight: .semibold, design: .default))
                .foregroundStyle(theme.textPrimary)

            Rectangle()
                .fill(theme.borderSubtle.opacity(0.8))
                .frame(width: 1, height: 12)

            macBatteryCluster(battery, iconColor: iconColor)
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .slumberMacOSPillSurface(theme: theme, borderColor: borderColor)
        .help("\(displayMode.label) · \(battery.helpText)")
    }

    private func macBatteryCluster(_ battery: MacBatteryReading, iconColor: Color) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                Image(systemName: battery.symbolName)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(iconColor)

                if battery.state == .pausedOrLimited {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(iconColor)
                } else if battery.state == .full {
                    Image(systemName: "powerplug.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(iconColor)
                }
            }

            Text("\(battery.percentage)%")
                .font(.system(size: 11.5, weight: .semibold, design: .default))
                .monospacedDigit()
                .foregroundStyle(battery.isLow ? iconColor : theme.textPrimary)
        }
    }

    private func macBatteryPill(_ battery: MacBatteryReading) -> some View {
        let iconColor = macBatteryIconColor(battery)
        let borderColor = macBatteryBorderColor(battery, iconColor: iconColor)

        return HStack(spacing: 5) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(theme.textMuted)

            macBatteryCluster(battery, iconColor: iconColor)
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .slumberMacOSPillSurface(theme: theme, borderColor: borderColor)
        .help(battery.helpText)
        .onTapGesture {
            macBatteryMonitor.refresh()
        }
    }

    private var displayModePill: some View {
        HStack(spacing: 6) {
            Image(systemName: displayMode.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)

            Text(displayMode.label)
                .font(.system(size: 12, weight: .semibold, design: .default))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .slumberMacOSPillSurface(theme: theme)
    }

    private var paletteStatusPill: some View {
        HStack(spacing: 8) {
            PaletteDotsPreview(palette: theme.palette, dotSize: 9)
        }
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .slumberMacOSPillSurface(theme: theme)
    }

    private var clockPill: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .font(.system(size: 15, weight: .semibold, design: .default))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .slumberMacOSPillSurface(theme: theme, fill: theme.surfacePanel)
        }
        .fixedSize()
    }

    private var quitSlumberButton: some View {
        let isFocused = isQuitButtonFocused
        return Button(action: onRequestQuit) {
            HStack(spacing: isFocused ? 6 : 0) {
                Image(systemName: "power")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(isFocused ? Color.white : Color(hex: 0xF87171))

                if isFocused {
                    Text(tr("Quit", "Salir"))
                        .font(.system(size: 12.5, weight: .bold, design: .default))
                        .foregroundStyle(Color.white)
                }
            }
            .fixedSize()
            .padding(.horizontal, isFocused ? 13 : 10)
            .padding(.vertical, 8.5)
            .slumberMacOSPillSurface(
                theme: theme,
                isFocused: isFocused,
                borderColor: isFocused ? Color(hex: 0xF87171).opacity(0.75) : Color(hex: 0xF87171).opacity(0.28),
                fill: isFocused ? Color(hex: 0xDC2626) : theme.surfacePanel
            )
            .scaleEffect(isFocused ? 1.04 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.80), value: isFocused)
        }
        .buttonStyle(.plain)
        .help(tr("Quit Slumber (↑ from top row on gamepad)", "Cerrar Slumber (↑ desde la fila superior con el mando)"))
        .onHover { hovering in
            if hovering {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.80)) {
                    isQuitButtonFocused = true
                }
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            if reorderingItemID != nil {
                Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accentPrimary)
                Text(tr("Organize Mode", "Modo organizar"))
                    .font(.system(size: 12.5, weight: .semibold, design: .default))
                    .foregroundStyle(theme.textPrimary)
                ConsoleKeycapHint(key: "↑↓←→", label: tr("Move", "Mover"), theme: theme)
                ConsoleKeycapHint(button: .a, label: tr("Drop", "Soltar"), theme: theme, emphasized: true)
                ConsoleKeycapHint(button: .y, label: tr("Pin / Unpin", "Fijar / Quitar"), theme: theme)
                ConsoleKeycapHint(button: .b, label: tr("Cancel", "Cancelar"), theme: theme)

                Spacer()

                Button(tr("Cancel", "Cancelar"), action: onCancelReordering)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium, design: .default))
                    .foregroundStyle(theme.textPrimary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
                    .slumberMacOSPillSurface(theme: theme)

                Button(tr("Done", "Listo"), action: onFinishReordering)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold, design: .default))
                    .foregroundStyle(theme.activeBadgeForeground)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .slumberMacOSPillSurface(theme: theme, isEmphasized: true)
            } else {
                ConsoleKeycapHint(key: "↑↓←→", label: tr("Move", "Mover"), theme: theme)
                ConsoleKeycapHint(
                    button: .a,
                    label: isQuitButtonFocused ? tr("Quit Slumber", "Cerrar Slumber") : tr("Open", "Abrir"),
                    theme: theme,
                    emphasized: true
                )
                ConsoleKeycapHint([.text(tr("Hold", "Mantener")), .button(.a)], label: tr("Organize", "Organizar"), theme: theme)
                ConsoleKeycapHint(button: .menu, label: tr("Options", "Opciones"), theme: theme)
                ConsoleKeycapHint(button: .x, label: tr("Theme", "Paleta"), theme: theme)
                ConsoleKeycapHint(button: .y, label: tr("Settings", "Ajustes"), theme: theme)
                ConsoleKeycapHint(button: .view, label: tr("Audio / Quit", "Audio / Salir"), theme: theme)

                Spacer()

                ConsoleKeycapHint([.compactButton(.home)], label: tr("Back to Hub", "Volver al Hub"), theme: theme)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .slumberMacOSPillSurface(theme: theme, fill: theme.surfacePanel)
    }

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(theme.activeBadgeForeground)

            Text(message)
                .font(.system(size: 14, weight: .semibold, design: .default))
                .foregroundStyle(theme.activeBadgeForeground)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(theme.activeBadgeBackground, in: Capsule())
        .shadow(color: theme.focusGlow, radius: 18, y: 6)
    }
}

private struct HubTileDropDelegate: DropDelegate {
    let targetIndex: Int
    let items: [HubAppItem]
    @Binding var draggedItemID: String?
    let onMove: (String, Int) -> Void

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggedItemID,
              let fromIndex = items.firstIndex(where: { $0.id == draggedID }),
              fromIndex != targetIndex else {
            return
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            onMove(draggedID, targetIndex)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedItemID = nil
        return true
    }
}

struct AppleTVAppTile: View {
    let item: HubAppItem
    let appIcon: NSImage?
    let customCover: NSImage?
    /// The app is open: a light in its color along the lower edge.
    let isRunning: Bool
    let isPinned: Bool
    let isOrganizing: Bool
    let isGrabbed: Bool
    let jiggleReversed: Bool
    let reduceMotion: Bool
    let theme: SlumberTheme
    let accent: CardAccentStyle
    let isFocused: Bool
    let tileAspect: CGFloat
    let isTVMode: Bool
    /// Game titles are longer than app names.
    var titleLines = 1

    @State private var jiggleToggle = false

    private var jiggleAngle: Double {
        guard jiggles && !reduceMotion else { return 0 }
        let dir: Double = jiggleReversed ? -1.0 : 1.0
        return (jiggleToggle ? 1.25 : -1.25) * dir
    }

    /// Tiles wobble while organizing, except the grabbed one and the pinned ones, which stay put.
    private var jiggles: Bool {
        isOrganizing && !isGrabbed && !isPinned
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isTVMode ? 22 : 18, style: .continuous)
        let showBottomCaption = isFocused && (customCover != nil || item.title != shortBannerTitle)
        let highlighted = isFocused || isGrabbed
        VStack(spacing: isTVMode ? 12 : 9) {
            ZStack {
                tileSurface(shape: shape)
                    .aspectRatio(tileAspect, contentMode: .fit)
                    .clipShape(shape)
                    .overlay(alignment: .topLeading) {
                        if isGrabbed {
                            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                .font(.system(size: isTVMode ? 10.5 : 9.5, weight: .semibold))
                                .foregroundStyle(theme.activeBadgeForeground)
                                .frame(width: isTVMode ? 24 : 21, height: isTVMode ? 24 : 21)
                                .slumberMacOSPillSurface(theme: theme, isEmphasized: true)
                                .padding(isTVMode ? 10 : 8)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isPinned && isOrganizing {
                            Image(systemName: "pin.fill")
                                .font(.system(size: isTVMode ? 10.5 : 9, weight: .semibold))
                                .foregroundStyle(theme.isLight ? theme.textPrimary : Color.white.opacity(0.90))
                                .frame(width: isTVMode ? 24 : 21, height: isTVMode ? 24 : 21)
                                .slumberMacOSPillSurface(
                                    theme: theme,
                                    fill: theme.surfacePanel.opacity(0.88)
                                )
                                .padding(isTVMode ? 10 : 8)
                        }
                    }
                    .overlay {
                        // One rim for each state, which fade: animating a single one would draw it again on every frame.
                        ZStack {
                            if isGrabbed {
                                rim(shape, theme.accentPrimary.opacity(0.95), theme.accentPrimary.opacity(0.65), width: 1.8)
                            } else if isFocused {
                                rim(
                                    shape,
                                    theme.isLight ? theme.accentPrimary.opacity(0.75) : Color.white.opacity(0.36),
                                    theme.isLight ? theme.borderElevated.opacity(0.65) : Color.white.opacity(0.08),
                                    width: 1.25
                                )
                            } else {
                                rim(
                                    shape,
                                    theme.isLight ? Color.white.opacity(0.86) : Color.white.opacity(0.10),
                                    theme.isLight ? theme.borderSubtle.opacity(0.65) : Color.white.opacity(0.04),
                                    width: 1
                                )
                            }
                        }
                    }
                    .overlay {
                        // Strongest at the bottom and gone at the top, where the focus rim is brightest.
                        shape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [tileGlowColor.opacity(0.10), tileGlowColor.opacity(0.55), tileGlowColor],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: isTVMode ? 3 : 2.25
                            )
                            .opacity(isRunning ? 1 : 0)
                            .animation(.easeOut(duration: 0.35), value: isRunning)
                    }
                    .shadow(
                        color: tileGlowColor.opacity(isRunning ? (theme.isLight ? 0.50 : 0.60) : 0),
                        radius: isRunning ? (isTVMode ? 12 : 9) : 0,
                        y: isRunning ? 3 : 0
                    )
                    .shadow(
                        color: highlighted ? Color.black.opacity(theme.isLight ? 0.16 : 0.42) : .clear,
                        radius: isGrabbed ? 12 : (isFocused ? 8 : 0),
                        y: isGrabbed ? 8 : (isFocused ? 4 : 0)
                    )
            }
            .scaleEffect(isGrabbed ? 1.065 : (isFocused ? 1.035 : 1.0))
            .opacity(isOrganizing && !isGrabbed ? 0.90 : 1.0)
            .rotationEffect(.degrees(jiggleAngle))
            .zIndex(isGrabbed ? 4 : (isFocused ? 2 : 0))

            // Minimal subtitle on focus (only if it has its own cover or a distinct full name)
            Text(item.title)
                .font(.system(size: isTVMode ? 15 : 12.5, weight: .medium, design: theme.bodyDesign))
                .tracking(-0.2)
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .background(theme.surfacePanel.opacity(0.86), in: Capsule())
                .lineLimit(1)
                .opacity(showBottomCaption ? 1.0 : 0.0)
                .offset(y: showBottomCaption ? 2 : -4)
        }
        .animation(.easeOut(duration: 1.0 / 6.0), value: highlighted)
        .animation(
            jiggles && !reduceMotion
                ? .easeInOut(duration: 0.14).repeatForever(autoreverses: true)
                : .easeOut(duration: 0.15),
            value: jiggleToggle
        )
        .onAppear {
            jiggleToggle = jiggles
        }
        .onChange(of: isPinned) { _, _ in
            jiggleToggle = jiggles
        }
        .onChange(of: isOrganizing) { _, organizing in
            jiggleToggle = organizing && !isGrabbed && !isPinned
        }
        .onChange(of: isGrabbed) { _, grabbed in
            jiggleToggle = isOrganizing && !grabbed && !isPinned
        }
        .contentShape(Rectangle())
    }

    private func rim(_ shape: RoundedRectangle, _ top: Color, _ bottom: Color, width: CGFloat) -> some View {
        shape.strokeBorder(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom), lineWidth: width)
    }

    private var shortBannerTitle: String {
        switch item.action {
        case .openYouTubeTV: "YouTube"
        case .openSpotify: "Spontrol"
        case .launchExternal(.infuse): "Infuse"
        case .launchExternal(.plex): "Plex HTPC"
        case .launchExternal(.steamBigPicture): "Steam"
        default: item.title
        }
    }

    private var tileGlowColor: Color {
        switch item.action {
        case .openYouTubeTV:
            Color(hex: 0xFF0033)
        case .openSpotify:
            Color(hex: 0x1DB954)
        case .launchExternal(.plex):
            Color(hex: 0xE5A00D)
        case .launchExternal(.infuse):
            Color(hex: 0xFF6B1A)
        case .launchExternal(.steamBigPicture):
            Color(hex: 0x2A75BB)
        case .launchCustomApp(let app) where app.name.localizedCaseInsensitiveContains("plex"):
            Color(hex: 0xE5A00D)
        default:
            accent.primary
        }
    }

    private var bannerGradientColors: [Color] {
        if theme.usesLightCovers {
            switch item.action {
            case .openYouTubeTV:
                return [Color(hex: 0xFFE9E9), Color(hex: 0xFFF7F7)]
            case .openSpotify:
                return [Color(hex: 0xE6F7EC), Color(hex: 0xF5FBF6)]
            case .launchExternal(.infuse):
                return [Color(hex: 0xFFF0E5), Color(hex: 0xFFFAF5)]
            case .launchExternal(.plex):
                return [Color(hex: 0xFFF2D7), Color(hex: 0xFFFBF0)]
            case .launchCustomApp(let app) where app.name.localizedCaseInsensitiveContains("plex"):
                return [Color(hex: 0xFFF2D7), Color(hex: 0xFFFBF0)]
            case .launchExternal(.steamBigPicture):
                return [Color(hex: 0xE7F1FB), Color(hex: 0xF5F9FE)]
            case .launchExternal, .launchCustomApp, .openPackages, .openRadar, .openSettings:
                return [theme.surfaceCardTop, theme.surfaceCardBottom]
            }
        }

        return switch item.action {
        case .openYouTubeTV:
            [Color(hex: 0x260E10), Color(hex: 0x100B0C)]
        case .openSpotify:
            [Color(hex: 0x0C2617), Color(hex: 0x09120D)]
        case .launchExternal(.infuse):
            [Color(hex: 0x2A160B), Color(hex: 0x120C08)]
        case .launchExternal(.plex):
            [Color(hex: 0x261E0B), Color(hex: 0x11100C)]
        case .launchExternal(.steamBigPicture):
            [Color(hex: 0x102742), Color(hex: 0x091320)]
        case .launchCustomApp(let app) where app.name.localizedCaseInsensitiveContains("plex"):
            [Color(hex: 0x231D0F), Color(hex: 0x12110E)]
        case .launchCustomApp:
            isFocused
                ? [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom]
                : [theme.surfaceCardTop, theme.surfaceCardBottom]
        case .openPackages, .openRadar, .openSettings:
            isFocused
                ? [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom]
                : [theme.surfaceCardTop, theme.surfaceCardBottom]
        }
    }

    @ViewBuilder
    private func tileSurface(shape: RoundedRectangle) -> some View {
        if let customCover {
            GeometryReader { geo in
                Image(nsImage: customCover)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            colors: [Color.white.opacity(isFocused ? 0.10 : 0.04), .clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
            }
        } else {
            ZStack {
                // Clean matte surface in the active theme colors, in the `UI Stacks` style (without color wash)
                LinearGradient(
                    colors: (isFocused || isGrabbed)
                        ? [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom]
                        : [theme.surfaceCardTop, theme.surfaceCardBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )

                if isFocused || isGrabbed {
                    LinearGradient(
                        colors: [Color.white.opacity(theme.isLight ? 0.42 : 0.07), .clear],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.52)
                    )
                }

                // Very subtle, localized tint only behind the app icon
                RadialGradient(
                    colors: [tileGlowColor.opacity(isFocused ? 0.14 : 0.06), .clear],
                    center: .center,
                    startRadius: 4,
                    endRadius: isTVMode ? 115 : 88
                )

                switch item.action {
                case .openYouTubeTV:
                    bannerLockup(
                        title: shortBannerTitle,
                        titleColor: theme.textPrimary,
                        fontDesign: theme.bodyDesign
                    ) {
                        ZStack {
                            RoundedRectangle(cornerRadius: isTVMode ? 15 : 12, style: .continuous)
                                .fill(Color(hex: 0xFF0000))
                                .frame(width: isTVMode ? 64 : 52, height: isTVMode ? 46 : 38)
                            Image(systemName: "play.fill")
                                .font(.system(size: isTVMode ? 22 : 18, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: 1.5)
                        }
                        .shadow(
                            color: (isFocused || isGrabbed) ? Color.black.opacity(0.24) : .clear,
                            radius: (isFocused || isGrabbed) ? 5 : 0,
                            y: (isFocused || isGrabbed) ? 2 : 0
                        )
                    }

                case .openSpotify:
                    bannerLockup(
                        title: shortBannerTitle,
                        titleColor: theme.textPrimary,
                        fontDesign: theme.bodyDesign
                    ) {
                        // Icon picked in App Options (Spotify / Spotifast), otherwise Spontrol's own mark.
                        if let appIcon {
                            appIconMark(appIcon)
                        } else {
                            ZStack {
                                Circle()
                                    .fill(Color(hex: 0x1DB954))
                                    .frame(width: isTVMode ? 58 : 48, height: isTVMode ? 58 : 48)
                                Image(systemName: "waveform")
                                    .font(.system(size: isTVMode ? 26 : 21, weight: .heavy))
                                    .foregroundStyle(.black)
                            }
                            .shadow(
                                color: (isFocused || isGrabbed) ? Color.black.opacity(0.24) : .clear,
                                radius: (isFocused || isGrabbed) ? 5 : 0,
                                y: (isFocused || isGrabbed) ? 2 : 0
                            )
                        }
                    }

                case .launchExternal, .launchCustomApp:
                    bannerLockup(
                        title: shortBannerTitle,
                        titleColor: theme.textPrimary,
                        fontDesign: theme.bodyDesign
                    ) {
                        if let appIcon {
                            appIconMark(appIcon)
                        } else {
                            Image(systemName: item.systemImage)
                                .font(.system(size: isTVMode ? 26 : 21, weight: .semibold))
                                .foregroundStyle(theme.textPrimary)
                                .slumberMacOSIconBadge(
                                    theme: theme,
                                    size: isTVMode ? 60 : 48,
                                    cornerRadius: isTVMode ? 15 : 12
                                )
                        }
                    }

                case .openPackages, .openRadar, .openSettings:
                    bannerLockup(
                        title: shortBannerTitle,
                        titleColor: theme.textPrimary.opacity(isFocused ? 1.0 : 0.88),
                        fontDesign: theme.titleDesign
                    ) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: isTVMode ? 24 : 20, weight: .semibold))
                            .foregroundStyle(isFocused ? theme.accentPrimary : theme.textSecondary)
                            .slumberMacOSIconBadge(
                                theme: theme,
                                size: isTVMode ? 58 : 46,
                                cornerRadius: isTVMode ? 15 : 12,
                                fill: theme.surfacePill
                            )
                    }
                }
            }
        }
    }

    /// Real app icon (`.icns` via `NSWorkspace`) as drawn on a tile.
    private func appIconMark(_ icon: NSImage) -> some View {
        Image(nsImage: icon)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: isTVMode ? 68 : 54, height: isTVMode ? 68 : 54)
            .clipShape(RoundedRectangle(cornerRadius: isTVMode ? 16 : 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: isTVMode ? 16 : 13, style: .continuous)
                    .strokeBorder(Color.white.opacity(theme.isLight ? 0.55 : 0.12), lineWidth: 1)
            )
            .shadow(
                color: (isFocused || isGrabbed) ? Color.black.opacity(0.26) : .clear,
                radius: (isFocused || isGrabbed) ? 6 : 0,
                y: (isFocused || isGrabbed) ? 2 : 0
            )
    }

    private func bannerLockup<Mark: View>(
        title: String,
        titleColor: Color = .white,
        fontDesign: Font.Design = .default,
        @ViewBuilder mark: () -> Mark
    ) -> some View {
        HStack(spacing: isTVMode ? 15 : 12) {
            mark()
            Text(title)
                .font(.system(size: isTVMode ? 25 : 19.5, weight: .medium, design: fontDesign))
                .tracking(fontDesign == .serif ? -0.1 : -0.35)
                .foregroundStyle(titleColor)
                .slumberInstantFocusColor(isFocused)
                .lineLimit(titleLines)
                .minimumScaleFactor(0.70)
        }
        .padding(.horizontal, isTVMode ? 20 : 14)
    }
}
