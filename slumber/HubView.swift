import AppKit
import Foundation
import Observation
import SwiftUI
import UniformTypeIdentifiers

nonisolated struct HubSavedCover: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let fileName: String
    let label: String
    let addedAt: Date
}

nonisolated struct HubCoverItemRecord: Codable, Equatable, Sendable {
    var activeCoverID: String?
    var savedCovers: [HubSavedCover] = []
}

nonisolated struct HubCoverBackupImage: Codable, Equatable, Sendable {
    let id: String
    let fileExtension: String
    let label: String
    let addedAt: Date
    let dataBase64: String
}

nonisolated struct HubCoverBackupRecord: Codable, Equatable, Sendable {
    let activeCoverID: String?
    let savedCovers: [HubCoverBackupImage]
}

private nonisolated struct HubCoverManifest: Codable, Sendable {
    var entries: [String: HubCoverItemRecord] = [:]
}

@MainActor
@Observable
final class HubCoverStore {
    static let shared = HubCoverStore()

    /// Relación de aspecto de cada tarjeta del Hub (`tileAspect = 1.62`).
    static let recommendedResolutionSummary = "1296 × 800 px (1620 × 1000 px en 4K · proporción exacta 1.62:1 / ~16:10)"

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

        // Prune entradas cuyo archivo físico ya no exista
        var dirty = false
        for (itemID, var record) in manifest.entries {
            let before = record.savedCovers.count
            record.savedCovers.removeAll { cover in
                guard let url = coverFileURL(itemID: itemID, fileName: cover.fileName) else { return true }
                return !fm.fileExists(atPath: url.path)
            }
            if let activeID = record.activeCoverID, !record.savedCovers.contains(where: { $0.id == activeID }) {
                record.activeCoverID = nil
                dirty = true
            }
            if record.savedCovers.count != before {
                manifest.entries[itemID] = record
                dirty = true
            }
            if record.savedCovers.isEmpty && record.activeCoverID == nil {
                manifest.entries.removeValue(forKey: itemID)
                dirty = true
            }
        }

        // Migración automática desde el formato simple `<safeID>.img` de la compilación anterior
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
                    let saved = HubSavedCover(id: newID, fileName: newName, label: "Carátula 1", addedAt: Date())
                    manifest.entries[itemKey] = HubCoverItemRecord(activeCoverID: newID, savedCovers: [saved])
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

    func savedCovers(for itemID: String) -> [HubSavedCover] {
        _ = revision
        ensureLoaded()
        return manifest.entries[itemID]?.savedCovers ?? []
    }

    func activeCoverID(for itemID: String) -> String? {
        _ = revision
        ensureLoaded()
        return manifest.entries[itemID]?.activeCoverID
    }

    func hasCustomCover(for itemID: String) -> Bool {
        activeCoverID(for: itemID) != nil
    }

    func optionRowCount(for itemID: String) -> Int {
        let covers = savedCovers(for: itemID)
        let active = activeCoverID(for: itemID)
        return 1 + (covers.isEmpty ? 0 : 1) + (active != nil ? 1 : 0)
    }

    func activeCoverSummary(for itemID: String) -> String {
        let covers = savedCovers(for: itemID)
        let total = covers.count + 1
        guard let activeID = activeCoverID(for: itemID),
              let idx = covers.firstIndex(where: { $0.id == activeID }) else {
            return "Básica (1/\(total))"
        }
        let label = covers[idx].label
        let short = label.count > 16 ? "\(label.prefix(15))…" : label
        return "\(short) (\(idx + 2)/\(total))"
    }

    func image(for itemID: String) -> NSImage? {
        _ = revision
        ensureLoaded()
        guard let record = manifest.entries[itemID],
              let activeID = record.activeCoverID,
              let cover = record.savedCovers.first(where: { $0.id == activeID }) else {
            return nil
        }
        return loadImage(itemID: itemID, cover: cover)
    }

    func image(for itemID: String, cover: HubSavedCover) -> NSImage? {
        _ = revision
        ensureLoaded()
        return loadImage(itemID: itemID, cover: cover)
    }

    func selectCover(id: String?, for itemID: String) {
        ensureLoaded()
        guard var record = manifest.entries[itemID] else { return }
        if let id, !record.savedCovers.contains(where: { $0.id == id }) { return }
        guard record.activeCoverID != id else { return }
        record.activeCoverID = id
        manifest.entries[itemID] = record
        saveManifest()
        revision += 1
    }

    func cycleCover(for itemID: String, step: Int = 1) {
        ensureLoaded()
        let covers = manifest.entries[itemID]?.savedCovers ?? []
        guard !covers.isEmpty else { return }
        let order: [String?] = [nil] + covers.map { Optional($0.id) }
        let current = manifest.entries[itemID]?.activeCoverID
        let currentIdx = order.firstIndex(of: current) ?? 0
        let nextIdx = (currentIdx + step % order.count + order.count) % order.count
        selectCover(id: order[nextIdx], for: itemID)
    }

    func pickCover(for itemID: String, title: String) {
        ensureLoaded()
        let panel = NSOpenPanel()
        panel.title = "Añadir carátula para \(title)"
        panel.message = "Resolución ideal: \(Self.recommendedResolutionSummary). PNG, JPG o WebP. Se guarda una copia interna y no se pierde aunque borres el archivo original."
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
        let rawBase = sourceURL.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let baseLabel = rawBase.isEmpty ? "Carátula \(record.savedCovers.count + 1)" : rawBase
        var finalLabel = baseLabel
        var suffix = 2
        while record.savedCovers.contains(where: { $0.label.caseInsensitiveCompare(finalLabel) == .orderedSame }) {
            finalLabel = "\(baseLabel) \(suffix)"
            suffix += 1
        }

        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            let saved = HubSavedCover(id: newID, fileName: fileName, label: finalLabel, addedAt: Date())
            record.savedCovers.append(saved)
            record.activeCoverID = newID
            manifest.entries[itemID] = record
            imageCache.setObject(loaded, forKey: "\(itemID)::\(newID)" as NSString)
            saveManifest()
            revision += 1
        } catch {
            return
        }
    }

    func deleteActiveCover(for itemID: String) {
        ensureLoaded()
        guard let activeID = manifest.entries[itemID]?.activeCoverID else { return }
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
        if record.activeCoverID == id {
            record.activeCoverID = record.savedCovers.indices.contains(idx - 1) ? record.savedCovers[idx - 1].id : nil
        }
        if record.savedCovers.isEmpty {
            manifest.entries.removeValue(forKey: itemID)
        } else {
            manifest.entries[itemID] = record
        }
        saveManifest()
        revision += 1
    }

    // MARK: - Exportación / Importación en copia JSON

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
                        dataBase64: encodedData.base64EncodedString()
                    )
                )
            }
            if !exportedImages.isEmpty {
                let validActive = record.activeCoverID.flatMap { id in
                    exportedImages.contains(where: { $0.id == id }) ? id : nil
                }
                result[itemID] = HubCoverBackupRecord(activeCoverID: validActive, savedCovers: exportedImages)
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

        // Limpiar carátulas previas de la copia y reconstruirlas con seguridad dentro de `Covers/`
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
                    savedList.append(HubSavedCover(id: img.id, fileName: fileName, label: img.label, addedAt: img.addedAt))
                    importedCount += 1
                } catch {
                    continue
                }
            }
            if !savedList.isEmpty {
                let validActive = backupRecord.activeCoverID.flatMap { id in
                    savedList.contains(where: { $0.id == id }) ? id : nil
                }
                manifest.entries[itemID] = HubCoverItemRecord(activeCoverID: validActive, savedCovers: savedList)
            }
        }

        saveManifest()
        revision += 1
        return importedCount
    }

    /// Mantiene el archivo intacto si pesa ≤ 900 KB; si es enorme, lo reduce a máx. 1620 px para no inflar el JSON.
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
    @Binding var focusedIndex: Int
    @Binding var isQuitButtonFocused: Bool
    let theme: SlumberTheme
    let displayMode: ActiveDisplayMode
    let gamepadManager: GamepadManager
    let networkMonitor: NetworkStatusMonitor
    let macBatteryMonitor: MacBatteryMonitor
    let launcher: AppLauncherService
    let packageManager: PackageManagerService
    let toastMessage: String?
    let onSelectItem: (HubAppItem) -> Void
    let onOpenAppOptions: (HubAppItem) -> Void
    let onOpenPackages: () -> Void
    let onOpenSettings: () -> Void
    let onOpenRadar: () -> Void
    let onRequestQuit: () -> Void

    private let coverStore = HubCoverStore.shared

    private var columnCount: Int {
        displayMode.hubColumnCount
    }

    private var focusedAccent: CardAccentStyle {
        guard items.indices.contains(focusedIndex) else {
            return theme.accent(for: 0)
        }
        return theme.accent(for: items[focusedIndex].accentIndex)
    }

    var body: some View {
        GeometryReader { proxy in
            let isTV = displayMode == .tv
            let horizontalPadding = max(isTV ? 64 : 44, min(96, proxy.size.width * (isTV ? 0.065 : 0.055)))
            let gridSpacing: CGFloat = isTV ? 30 : 24
            let tileAspect: CGFloat = 1.62

            ZStack {
                SlumberBackdrop(theme: theme, focusedAccentGlow: focusedAccent.glow)

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, horizontalPadding)
                        .padding(.top, isTV ? 34 : 26)
                        .padding(.bottom, isTV ? 4 : 0)
                        .zIndex(10)

                    Spacer(minLength: 4)

                    ScrollViewReader { scrollProxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVGrid(
                                columns: Array(
                                    repeating: GridItem(.flexible(), spacing: gridSpacing),
                                    count: columnCount
                                ),
                                spacing: isTV ? 42 : 34
                            ) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    AppleTVAppTile(
                                        item: item,
                                        appIcon: resolvedAppIcon(for: item),
                                        customCover: coverStore.image(for: item.id),
                                        theme: theme,
                                        accent: theme.accent(for: item.accentIndex),
                                        isFocused: !isQuitButtonFocused && focusedIndex == index,
                                        tileAspect: tileAspect,
                                        isTVMode: isTV
                                    )
                                    .id(index)
                                    .onHover { hovering in
                                        if hovering && (isQuitButtonFocused || focusedIndex != index) {
                                            withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                                                isQuitButtonFocused = false
                                                focusedIndex = index
                                            }
                                        }
                                    }
                                    .onTapGesture {
                                        isQuitButtonFocused = false
                                        focusedIndex = index
                                        onSelectItem(item)
                                    }
                                    .contextMenu {
                                        Button("Abrir \(item.title)") {
                                            isQuitButtonFocused = false
                                            focusedIndex = index
                                            onSelectItem(item)
                                        }
                                        Button("Opciones de \(item.title)…") {
                                            isQuitButtonFocused = false
                                            focusedIndex = index
                                            onOpenAppOptions(item)
                                        }
                                        Divider()
                                        Button("Añadir carátula…") {
                                            coverStore.pickCover(for: item.id, title: item.title)
                                        }
                                        let saved = coverStore.savedCovers(for: item.id)
                                        if !saved.isEmpty {
                                            let activeID = coverStore.activeCoverID(for: item.id)
                                            Menu("Carátula activa") {
                                                Button(activeID == nil ? "✓ Básica (predeterminada)" : "Básica (predeterminada)") {
                                                    coverStore.selectCover(id: nil, for: item.id)
                                                }
                                                Divider()
                                                ForEach(saved) { cover in
                                                    Button(activeID == cover.id ? "✓ \(cover.label)" : cover.label) {
                                                        coverStore.selectCover(id: cover.id, for: item.id)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, horizontalPadding)
                            .padding(.top, isTV ? 60 : 46)
                            .padding(.bottom, isTV ? 52 : 40)
                        }
                        .scrollClipDisabled(true)
                        .onChange(of: focusedIndex) { _, newIndex in
                            withAnimation(.easeOut(duration: 0.2)) {
                                scrollProxy.scrollTo(newIndex, anchor: .center)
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

    private func resolvedAppIcon(for item: HubAppItem) -> NSImage? {
        switch item.action {
        case .launchExternal(let target):
            return launcher.icon(for: target)
        case .launchCustomApp(let customApp):
            return launcher.icon(forAppPath: customApp.appPath)
        case .openYouTubeTV, .openSpotify, .openPackages, .openRadar, .openSettings:
            return nil
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [theme.accentPrimary, theme.accentSecondary],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 38, height: 38)
                        .shadow(color: theme.focusGlow, radius: 10, y: 3)

                    Image(systemName: "moon.stars.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(theme.activeBadgeForeground)
                }

                Text("Slumber")
                    .font(.system(size: 24, weight: .bold, design: .default))
                    .tracking(-0.5)
                    .foregroundStyle(theme.textPrimary)
            }

            Spacer()

            HStack(spacing: 10) {
                if packageManager.isBusy {
                    Button(action: onOpenPackages) {
                        downloadProgressPill
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                Button(action: onOpenRadar) {
                    controllerStatusPill
                }
                .buttonStyle(.plain)

                networkStatusPill

                if let battery = macBatteryMonitor.reading {
                    macBatteryPill(battery)
                }

                Button(action: onOpenSettings) {
                    displayModePill
                }
                .buttonStyle(.plain)

                Button(action: onOpenSettings) {
                    paletteStatusPill
                }
                .buttonStyle(.plain)

                clockPill

                quitSlumberButton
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

            Text(packageManager.busyStatusText.isEmpty ? "Descargando…" : packageManager.busyStatusText)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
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

    private var controllerStatusPill: some View {
        let isConnected = !gamepadManager.connectedControllers.isEmpty
        return HStack(spacing: 8) {
            Circle()
                .fill(isConnected ? theme.connectedIndicator : theme.disconnectedIndicator)
                .frame(width: 7, height: 7)
                .shadow(color: isConnected ? theme.connectedIndicator.opacity(0.6) : .clear, radius: 4)

            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isConnected ? theme.textPrimary : theme.textMuted)

            Text(isConnected ? gamepadManager.activeControllerName : "Sin mando")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(isConnected ? theme.textPrimary : theme.textSecondary)
                .lineLimit(1)

            if isConnected, let battery = gamepadManager.activeControllerBattery {
                HStack(spacing: 4) {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(
                            battery.isLow
                                ? theme.disconnectedIndicator
                                : (battery.isCharging ? theme.connectedIndicator : theme.accentPrimary)
                        )
                    Text("\(battery.percentage)%")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(battery.isLow ? theme.disconnectedIndicator : theme.textPrimary)
                }
                .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private var networkStatusPill: some View {
        HStack(spacing: 6) {
            Image(systemName: networkMonitor.symbolName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(networkMonitor.quality.color)
                .shadow(color: networkMonitor.quality.color.opacity(0.45), radius: 4)

            Text(networkMonitor.speedLabel)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(networkMonitor.quality.color.opacity(0.35), lineWidth: 1))
        .onTapGesture {
            networkMonitor.refreshMetrics(forceSpeedTest: true)
        }
    }

    private func macBatteryPill(_ battery: MacBatteryReading) -> some View {
        let iconColor: Color = switch battery.state {
        case .charging, .full:
            Color(hex: 0x4ADE80)
        case .pausedOrLimited:
            Color(hex: 0xFBBF24)
        case .discharging:
            battery.isLow ? Color(hex: 0xF87171) : theme.textPrimary
        }

        let borderColor: Color = switch battery.state {
        case .charging, .full:
            Color(hex: 0x4ADE80).opacity(0.38)
        case .pausedOrLimited:
            Color(hex: 0xFBBF24).opacity(0.45)
        case .discharging:
            battery.isLow ? Color(hex: 0xF87171).opacity(0.45) : theme.borderSubtle
        }

        return HStack(spacing: 5) {
            Image(systemName: "laptopcomputer")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(theme.textMuted)

            HStack(spacing: 2) {
                Image(systemName: battery.symbolName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(iconColor)

                if battery.state == .pausedOrLimited {
                    Image(systemName: "pause.circle.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(iconColor)
                } else if battery.state == .full {
                    Image(systemName: "powerplug.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(iconColor)
                }
            }

            Text("\(battery.percentage)%")
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(battery.isLow ? Color(hex: 0xF87171) : theme.textPrimary)
        }
        .fixedSize()
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(borderColor, lineWidth: 1))
        .help(battery.helpText)
        .onTapGesture {
            macBatteryMonitor.refresh()
        }
    }

    private var displayModePill: some View {
        HStack(spacing: 7) {
            Image(systemName: displayMode.systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.accentPrimary)

            Text(displayMode.label)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.textPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private var paletteStatusPill: some View {
        HStack(spacing: 8) {
            PaletteDotsPreview(palette: theme.palette, dotSize: 9)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(theme.surfacePill, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private var clockPill: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(theme.textPrimary)
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .background(theme.surfacePanel, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
        }
    }

    private var quitSlumberButton: some View {
        let isFocused = isQuitButtonFocused
        return Button(action: onRequestQuit) {
            HStack(spacing: isFocused ? 6 : 0) {
                Image(systemName: "power")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(isFocused ? Color.white : Color(hex: 0xF87171))

                if isFocused {
                    Text("Salir")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white)
                }
            }
            .fixedSize()
            .padding(.horizontal, isFocused ? 13 : 10.5)
            .padding(.vertical, 8.5)
            .background(
                (isFocused ? Color(hex: 0xDC2626) : theme.surfacePanel),
                in: Capsule()
            )
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: isFocused ? theme.focusRingColors : [Color(hex: 0xF87171).opacity(0.35), theme.borderSubtle],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isFocused ? 2.2 : 1
                )
            )
            .shadow(color: isFocused ? Color(hex: 0xEF4444).opacity(0.55) : .clear, radius: isFocused ? 14 : 0, y: isFocused ? 3 : 0)
            .scaleEffect(isFocused ? 1.07 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.80), value: isFocused)
        }
        .buttonStyle(.plain)
        .help("Cerrar Slumber (↑ desde la fila superior con el mando)")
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
            ConsoleKeycapHint(key: "↑↓←→", label: "Mover", theme: theme)
            ConsoleKeycapHint(key: "A", label: isQuitButtonFocused ? "Cerrar Slumber" : "Abrir", theme: theme, emphasized: true)
            ConsoleKeycapHint(key: "B", label: "Salir", theme: theme)
            ConsoleKeycapHint(key: "View (-)", label: "Opciones", theme: theme)
            ConsoleKeycapHint(key: "X", label: "Paleta", theme: theme)
            ConsoleKeycapHint(key: "Y", label: "Ajustes", theme: theme)
            ConsoleKeycapHint(key: "Menú (+)", label: "Audio / Salir", theme: theme)

            Spacer()

            ConsoleKeycapHint(key: "View + Menú", label: "Volver al Hub", theme: theme)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(theme.surfacePanel, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private func toastBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(theme.activeBadgeForeground)

            Text(message)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(theme.activeBadgeForeground)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(theme.activeBadgeBackground, in: Capsule())
        .shadow(color: theme.focusGlow, radius: 18, y: 6)
    }
}

private struct AppleTVAppTile: View {
    let item: HubAppItem
    let appIcon: NSImage?
    let customCover: NSImage?
    let theme: SlumberTheme
    let accent: CardAccentStyle
    let isFocused: Bool
    let tileAspect: CGFloat
    let isTVMode: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isTVMode ? 24 : 20, style: .continuous)
        let showBottomCaption = isFocused && (customCover != nil || item.title != shortBannerTitle)

        VStack(spacing: isTVMode ? 12 : 9) {
            ZStack {
                // Halo atmosférico difuso detrás de la carátula enfocada (estilo Apple TV)
                if isFocused {
                    shape
                        .fill(tileGlowColor)
                        .blur(radius: isTVMode ? 36 : 28)
                        .scaleEffect(1.06)
                        .opacity(0.60)
                }

                // Carátula unificada a sangre (imagen personalizada o banner de marca coherente)
                tileSurface(shape: shape)
                    .aspectRatio(tileAspect, contentMode: .fit)
                    .clipShape(shape)
                    .overlay(
                        shape
                            .strokeBorder(
                                LinearGradient(
                                    colors: isFocused
                                        ? theme.focusRingColors
                                        : [Color.white.opacity(0.14), Color.white.opacity(0.05)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: isFocused ? 2.8 : 1
                            )
                    )
                    .shadow(
                        color: isFocused ? Color.black.opacity(0.50) : Color.black.opacity(0.32),
                        radius: isFocused ? 24 : 12,
                        y: isFocused ? 14 : 6
                    )
            }
            .scaleEffect(isFocused ? 1.075 : 1.0)
            .zIndex(isFocused ? 2 : 0)

            // Subtítulo minimalista al enfocar (solo si tiene carátula propia o nombre completo distinto)
            Text(item.title)
                .font(.system(size: isTVMode ? 16 : 13.5, weight: .semibold, design: .default))
                .tracking(-0.2)
                .foregroundStyle(theme.textSecondary)
                .lineLimit(1)
                .opacity(showBottomCaption ? 1.0 : 0.0)
                .offset(y: showBottomCaption ? 2 : -4)
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.78), value: isFocused)
        .contentShape(Rectangle())
    }

    private var shortBannerTitle: String {
        switch item.action {
        case .openYouTubeTV: "YouTube"
        case .openSpotify: "Spotify"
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
        switch item.action {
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
                LinearGradient(
                    colors: bannerGradientColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [tileGlowColor.opacity(isFocused ? 0.36 : 0.20), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 210
                )

                RadialGradient(
                    colors: [Color.white.opacity(isFocused ? 0.10 : 0.04), .clear],
                    center: .top,
                    startRadius: 0,
                    endRadius: 140
                )

                switch item.action {
                case .openYouTubeTV:
                    bannerLockup(title: shortBannerTitle) {
                        ZStack {
                            RoundedRectangle(cornerRadius: isTVMode ? 17 : 14, style: .continuous)
                                .fill(Color(hex: 0xFF0000))
                                .frame(width: isTVMode ? 78 : 64, height: isTVMode ? 55 : 45)
                                .shadow(color: Color(hex: 0xFF0000).opacity(0.45), radius: 12, y: 5)
                            Image(systemName: "play.fill")
                                .font(.system(size: isTVMode ? 26 : 21, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: 2)
                        }
                    }

                case .openSpotify:
                    bannerLockup(title: shortBannerTitle) {
                        ZStack {
                            Circle()
                                .fill(Color(hex: 0x1DB954))
                                .frame(width: isTVMode ? 70 : 58, height: isTVMode ? 70 : 58)
                                .shadow(color: Color(hex: 0x1DB954).opacity(0.45), radius: 12, y: 5)
                            Image(systemName: "waveform")
                                .font(.system(size: isTVMode ? 31 : 25, weight: .heavy))
                                .foregroundStyle(.black)
                        }
                    }

                case .launchExternal, .launchCustomApp:
                    bannerLockup(title: shortBannerTitle) {
                        if let appIcon {
                            Image(nsImage: appIcon)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: isTVMode ? 86 : 70, height: isTVMode ? 86 : 70)
                                .clipShape(RoundedRectangle(cornerRadius: isTVMode ? 19 : 16, style: .continuous))
                                .shadow(color: Color.black.opacity(0.48), radius: 12, y: 5)
                        } else {
                            ZStack {
                                RoundedRectangle(cornerRadius: isTVMode ? 19 : 16, style: .continuous)
                                    .fill(tileGlowColor.opacity(0.22))
                                    .frame(width: isTVMode ? 74 : 62, height: isTVMode ? 74 : 62)
                                Image(systemName: item.systemImage)
                                    .font(.system(size: isTVMode ? 32 : 27, weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                        }
                    }

                case .openPackages, .openRadar, .openSettings:
                    bannerLockup(title: shortBannerTitle, muted: !isFocused) {
                        ZStack {
                            RoundedRectangle(cornerRadius: isTVMode ? 18 : 15, style: .continuous)
                                .fill(Color.white.opacity(isFocused ? 0.14 : 0.08))
                                .frame(width: isTVMode ? 64 : 54, height: isTVMode ? 64 : 54)
                            Image(systemName: item.systemImage)
                                .font(.system(size: isTVMode ? 28 : 23, weight: .semibold))
                                .foregroundStyle(isFocused ? theme.accentPrimary : accent.primary.opacity(0.95))
                        }
                    }
                }
            }
        }
    }

    private func bannerLockup<Mark: View>(title: String, muted: Bool = false, @ViewBuilder mark: () -> Mark) -> some View {
        HStack(spacing: isTVMode ? 16 : 13) {
            mark()
            Text(title)
                .font(.system(size: isTVMode ? 28 : 22, weight: .bold, design: .default))
                .tracking(-0.5)
                .foregroundStyle(muted ? theme.textPrimary.opacity(0.82) : Color.white)
                .lineLimit(1)
                .minimumScaleFactor(0.68)
        }
        .padding(.horizontal, isTVMode ? 20 : 14)
    }
}
