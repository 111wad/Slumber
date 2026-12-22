import AppKit

/// A project Slumber works with, or a 3D model of a controller, shown in Settings › Credits. `CREDITS.md` has the full license notices.
struct CreditedProject: Identifiable {
    let id: String
    /// `nil` for the 3D models, which are not apps.
    let packageID: ManagedPackageID?
    let name: String
    let author: String
    let license: String
    let url: URL

    var title: String { packageID == nil ? tr("\(name) 3D Model", "Modelo 3D de \(name)") : name }
    var systemImage: String { packageID == nil ? "gamecontroller.fill" : "shippingbox.fill" }
    /// The website `url` opens.
    var site: String {
        let host = url.host() ?? ""
        return ["github.com": "GitHub", "sketchfab.com": "Sketchfab"][host] ?? host
    }

    static let all: [CreditedProject] = [
        project(.vacuumTube, "VacuumTube", "shy", "MIT", "shy1132/VacuumTube"),
        project(.spotifast, "Spotifast", "Carmine Paolino", "MIT", "crmne/spotifast"),
        project(.moonlight, "Moonlight", "Moonlight Game Streaming Project", "GPL-3.0", "moonlight-stream/moonlight-qt"),
        project(.retroarch, "RetroArch", "Libretro", "GPL-3.0", "libretro/RetroArch"),
        project(.pcsx2, "PCSX2", "PCSX2 Team", "GPL-3.0", "PCSX2/pcsx2"),
        project(.armsx2, "ARMSX2", "ARMSX2 Team", "GPL-3.0", "ARMSX2/ARMSX2"),
        project(.melonds, "melonDS", "Arisotura & melonDS Team", "GPL-3.0", "melonDS-emu/melonDS"),
        project(.kodi, "Kodi", "Team Kodi", "GPL-2.0", "xbmc/xbmc"),
    ] + models

    /// Their manifests already say who made them.
    private static var models: [CreditedProject] {
        ControllerModelStore.shared.catalog.map {
            CreditedProject(id: $0.id, packageID: nil, name: $0.name, author: $0.author, license: $0.license, url: $0.source)
        }
    }

    private static func project(
        _ packageID: ManagedPackageID, _ name: String, _ author: String, _ license: String, _ repository: String
    ) -> CreditedProject {
        CreditedProject(
            id: packageID.rawValue, packageID: packageID, name: name, author: author, license: license,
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
