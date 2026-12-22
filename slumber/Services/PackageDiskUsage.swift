import Foundation

/// Disk space of an installed package: the app itself and what it keeps in the user's Library.
nonisolated struct PackageDiskUsage: Sendable, Equatable {
    let app: Int64
    let data: Int64
    var total: Int64 { app + data }

    static func text(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Space on disk of a file or a folder. Links are not followed.
    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        func fileSize(_ url: URL) -> Int64 {
            guard let values = try? url.resourceValues(forKeys: keys), values.isDirectory != true else { return 0 }
            return Int64(values.totalFileAllocatedSize ?? 0)
        }
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else {
            return fileSize(url)
        }
        var total = fileSize(url)
        for case let file as URL in files { total += fileSize(file) }
        return total
    }
}

/// Where each package keeps its settings, accounts and saves. Only its own folders, always inside the user's Library.
nonisolated enum PackageDataLocations {
    static func existing(for packageID: ManagedPackageID) -> [URL] {
        let library = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)
        let (bundleIDs, folders) = locations(for: packageID)
        let paths = folders + bundleIDs.flatMap { id in
            ["Preferences/\(id).plist", "Caches/\(id)", "HTTPStorages/\(id)", "HTTPStorages/\(id).binarycookies", "WebKit/\(id)"]
        }
        return paths.map { library.appendingPathComponent($0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func bundleIDs(for packageID: ManagedPackageID) -> [String] {
        locations(for: packageID).bundleIDs
    }

    private static func locations(for packageID: ManagedPackageID) -> (bundleIDs: [String], folders: [String]) {
        switch packageID {
        case .plexHTPC:
            ([AppLauncherService.plexHTPCBundleID], ["Application Support/Plex HTPC", "Caches/Plex HTPC", "Logs/Plex HTPC"])
        case .plexMediaServer:
            ([AppLauncherService.plexServerBundleID],
             ["Application Support/Plex Media Server", "Caches/PlexMediaServer", "Logs/Plex Media Server"])
        case .vacuumTube: ([AppLauncherService.vacuumTubeBundleID], ["Application Support/VacuumTube"])
        case .spontrol: ([AppLauncherService.spontrolBundleID], ["Application Support/Spontrol"])
        case .spotifast:
            ([AppLauncherService.spotifastBundleID, "me.paolino.spotifast"],
             ["Application Support/spotifast", "Application Support/me.paolino.spotifast"])
        case .spotifyOfficial: ([AppLauncherService.spotifyBundleID], ["Application Support/Spotify"])
        case .steam: (["com.valvesoftware.steam"], ["Application Support/Steam", "Caches/Steam"])
        case .kodi: ([HubAppItem.kodiBundleID], ["Application Support/Kodi", "Logs/kodi.log", "Logs/kodi.old.log"])
        case .moonlight: (["com.moonlight-stream.Moonlight"], ["Caches/Moonlight Game Streaming Project"])
        case .retroarch: (["com.libretro.dist.RetroArch", "com.libretro.RetroArch"], ["Application Support/RetroArch"])
        case .pcsx2: (["net.pcsx2.pcsx2"], ["Application Support/PCSX2"])
        case .armsx2: (["net.armsx2.armsx2"], ["Application Support/ARMSX2"])
        case .melonds: ([HubPackageApp.melonDSBundleID], ["Preferences/melonDS"])
        // Infuse's data lives in a protected container: only looking at it makes macOS ask the user.
        case .infuse, .youtubeTV: ([], [])
        }
    }

    /// What "Delete Everything" takes with it, to read before choosing.
    static func deletionNote(for packageID: ManagedPackageID) -> String {
        switch packageID {
        case .steam:
            tr("Also your account and the games downloaded in Steam's own folder", "También tu cuenta y los juegos descargados en la carpeta de Steam")
        case .pcsx2, .armsx2:
            tr("Also memory cards, saved states, BIOS and settings", "También tarjetas de memoria, estados guardados, BIOS y ajustes")
        case .retroarch:
            tr("Also cores and settings. What it keeps in Documents stays", "También cores y ajustes. Lo que guarda en Documentos se queda")
        case .melonds:
            tr("Also its settings. Your games and the saves next to them stay", "También sus ajustes. Tus juegos y las partidas que hay junto a ellos se quedan")
        case .kodi:
            tr("Also its library, add-ons and settings", "También su biblioteca, complementos y ajustes")
        case .plexMediaServer:
            tr("Also its library database. Your media files stay", "También su base de datos. Tus vídeos y música se quedan")
        case .moonlight:
            tr("Also its settings and paired PCs", "También sus ajustes y los PC emparejados")
        default:
            tr("Also its settings, session and cache", "También sus ajustes, sesión y caché")
        }
    }
}
