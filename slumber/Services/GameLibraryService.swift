import AppKit
import Observation

/// The Nintendo DS games Slumber lists for melonDS, whose own menus are not made for a controller.
@MainActor
@Observable
final class GameLibraryService {
    struct Game: Identifiable {
        let url: URL
        let title: String
        let icon: NSImage?
        var id: String { url.path }
    }

    private static let folderKey = "slumber.melonDSGamesFolder"

    private(set) var games: [Game] = []
    private(set) var isLoading = false
    private(set) var folder: URL?
    @ObservationIgnored private var refreshID = 0

    /// The folder the user chose or, until then, the one of the last game opened in melonDS.
    func refresh() async {
        refreshID += 1
        let id = refreshID
        isLoading = true
        let chosen = UserDefaults.standard.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
        let (folder, found) = await Task.detached(priority: .userInitiated) {
            let folder = chosen ?? MelonDSConfig.recentGamesFolder
            return (folder, folder.map(DSGameFile.games(in:)) ?? [])
        }.value
        // The user chose another folder meanwhile.
        guard id == refreshID else { return }
        isLoading = false
        self.folder = folder
        games = found.map { Game(url: $0.url, title: $0.title, icon: $0.iconPixels.flatMap(Self.image(from:))) }
    }

    /// `false` when the user cancels.
    func chooseFolder() -> Bool {
        let panel = NSOpenPanel()
        panel.title = tr("Choose the folder with your Nintendo DS games", "Elige la carpeta con tus juegos de Nintendo DS")
        panel.prompt = tr("Use Folder", "Usar carpeta")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = folder
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        UserDefaults.standard.set(url.path, forKey: Self.folderKey)
        return true
    }

    private static func image(from pixels: [UInt8]) -> NSImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(
                  width: 32, height: 32, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 128,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: 32, height: 32))
    }
}

/// A DS game on disk. Its title and icon come from the banner every DS game carries.
nonisolated struct DSGameFile: Sendable {
    let url: URL
    let title: String
    /// 32×32 RGBA.
    let iconPixels: [UInt8]?

    private static let extensions: Set<String> = ["nds", "dsi", "srl"]

    static func games(in folder: URL) -> [DSGameFile] {
        guard let files = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var games: [DSGameFile] = []
        for case let url as URL in files {
            if files.level > 4 { files.skipDescendants() }
            guard extensions.contains(url.pathExtension.lowercased()) else { continue }
            games.append(read(url))
        }
        return games.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    static func read(_ url: URL) -> DSGameFile {
        let banner = banner(of: url)
        return DSGameFile(
            url: url,
            title: banner.flatMap(title(from:)) ?? url.deletingPathExtension().lastPathComponent,
            iconPixels: banner.map(iconPixels(from:))
        )
    }

    private static func banner(of url: URL) -> [UInt8]? {
        guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? file.close() }
        guard let header = try? file.read(upToCount: 0x6C), header.count == 0x6C else { return nil }
        let offset = header.suffix(4).reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard offset != 0, (try? file.seek(toOffset: offset)) != nil,
              let data = try? file.read(upToCount: 0x840), data.count == 0x840 else { return nil }
        return [UInt8](data)
    }

    /// Lines such as "Pokémon / Black Version 2 / Nintendo": the last one is the publisher.
    private static func title(from banner: [UInt8]) -> String? {
        let start = tr("en", "es") == "es" ? 0x740 : 0x340
        let units = stride(from: start, to: start + 0x100, by: 2)
            .map { UInt16(banner[$0]) | UInt16(banner[$0 + 1]) << 8 }
            .prefix { $0 != 0 && $0 != 0xFFFF }
        var lines = String(decoding: units, as: UTF16.self)
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if lines.count > 1 { lines.removeLast() }
        return lines.isEmpty ? nil : lines.joined(separator: " ")
    }

    /// 4-bit tiles of 8×8 with a 16-color BGR555 palette, whose first color is transparent.
    private static func iconPixels(from banner: [UInt8]) -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: 32 * 32 * 4)
        for index in 0..<1024 {
            let byte = banner[0x20 + index / 2]
            let color = Int(index.isMultiple(of: 2) ? byte & 0xF : byte >> 4)
            guard color != 0 else { continue }
            let tile = index / 64
            let x = tile % 4 * 8 + index % 8
            let y = tile / 4 * 8 + index % 64 / 8
            let bgr = Int(banner[0x220 + color * 2]) | Int(banner[0x221 + color * 2]) << 8
            for channel in 0..<3 {
                pixels[(y * 32 + x) * 4 + channel] = UInt8((bgr >> (channel * 5) & 0x1F) * 255 / 31)
            }
            pixels[(y * 32 + x) * 4 + 3] = 255
        }
        return pixels
    }
}
