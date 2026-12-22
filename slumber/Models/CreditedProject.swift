import AppKit

/// A project Slumber works with, shown in Settings › Credits. `CREDITS.md` has the full license notices.
struct CreditedProject: Identifiable {
    let packageID: ManagedPackageID
    let name: String
    let author: String
    let license: String
    let url: URL

    var id: String { packageID.rawValue }

    static let all: [CreditedProject] = [
        project(.vacuumTube, "VacuumTube", "shy", "MIT", "shy1132/VacuumTube"),
        project(.spotifast, "Spotifast", "Carmine Paolino", "MIT", "crmne/spotifast"),
        project(.moonlight, "Moonlight", "Moonlight Game Streaming Project", "GPL-3.0", "moonlight-stream/moonlight-qt"),
        project(.retroarch, "RetroArch", "Libretro", "GPL-3.0", "libretro/RetroArch"),
        project(.pcsx2, "PCSX2", "PCSX2 Team", "GPL-3.0", "PCSX2/pcsx2"),
        project(.armsx2, "ARMSX2", "ARMSX2 Team", "GPL-3.0", "ARMSX2/ARMSX2"),
        project(.melonds, "melonDS", "Arisotura & melonDS Team", "GPL-3.0", "melonDS-emu/melonDS"),
        project(.kodi, "Kodi", "Team Kodi", "GPL-2.0", "xbmc/xbmc"),
    ]

    private static func project(
        _ packageID: ManagedPackageID, _ name: String, _ author: String, _ license: String, _ repository: String
    ) -> CreditedProject {
        CreditedProject(
            packageID: packageID, name: name, author: author, license: license,
            url: URL(string: "https://github.com/\(repository)")!
        )
    }
}

extension ManagedPackageID {
    /// The project's own icon, for apps that are not installed. Only projects whose license allows it have one:
    /// Kodi, Plex, Infuse, Steam and Spotify keep Slumber's symbol.
    var bundledIcon: NSImage? {
        NSImage(named: "PackageIcon-\(rawValue)")
    }
}
