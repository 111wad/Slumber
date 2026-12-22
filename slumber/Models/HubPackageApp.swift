import Foundation

/// An app from Packages that reads the controller itself and gets its own Hub tile while it is installed.
///
/// Slumber never installs one on its own. While one is in front, Slumber only listens to Home.
nonisolated struct HubPackageApp: Identifiable, Sendable {
    let packageID: ManagedPackageID
    let name: String
    /// The first one belongs to the build Slumber downloads; the rest are other builds of the same app.
    let bundleIDs: [String]
    /// Homebrew cask that publishes the official download.
    let cask: String
    let sourceName: String
    let systemImage: String
    let accentIndex: Int

    /// Also the id of its Hub tile, which saved layouts refer to.
    var id: String { packageID.rawValue }
    var appBundleName: String { "\(name).app" }

    static let all: [HubPackageApp] = [
        HubPackageApp(
            packageID: .kodi,
            name: "Kodi",
            bundleIDs: [HubAppItem.kodiBundleID],
            cask: "kodi",
            sourceName: "kodi.tv",
            systemImage: "play.tv",
            accentIndex: 1
        ),
        HubPackageApp(
            packageID: .moonlight,
            name: "Moonlight",
            bundleIDs: ["com.moonlight-stream.Moonlight"],
            cask: "moonlight",
            sourceName: "GitHub (moonlight-stream/moonlight-qt)",
            systemImage: "moon.stars.fill",
            accentIndex: 3
        ),
        // The plain `retroarch` cask is Intel only; the Metal one is universal.
        HubPackageApp(
            packageID: .retroarch,
            name: "RetroArch",
            bundleIDs: ["com.libretro.dist.RetroArch", "com.libretro.RetroArch"],
            cask: "retroarch-metal",
            sourceName: "buildbot.libretro.com",
            systemImage: "arcade.stick.console.fill",
            accentIndex: 5
        ),
    ]

    static func app(for packageID: ManagedPackageID) -> HubPackageApp? {
        all.first { $0.packageID == packageID }
    }

    var summary: String {
        switch packageID {
        case .moonlight:
            tr("Streams games from your PC. The PC needs Sunshine, and you pair it once inside Moonlight. It reads the controller itself.", "Juega en streaming desde tu PC. El PC necesita Sunshine y se empareja una vez dentro de Moonlight. Maneja el mando él mismo.")
        case .retroarch:
            tr("Front end for emulators. Cores are downloaded inside RetroArch and you add your own games. It reads the controller itself.", "Interfaz para emuladores. Los cores se descargan dentro de RetroArch y los juegos los pones tú. Maneja el mando él mismo.")
        default:
            tr("Open-source media center for your own films, series and music. It reads the controller itself.", "Centro multimedia libre para tus películas, series y música. Maneja el mando él mismo.")
        }
    }

    /// Short line for the app detection window.
    var detail: String {
        switch packageID {
        case .moonlight: tr("Game streaming from your PC", "Juegos en streaming desde tu PC")
        case .retroarch: tr("Emulators in one app, with gamepad support", "Emuladores en una sola app, con soporte de mando")
        default: tr("Open-source media center with gamepad support", "Centro multimedia libre con soporte de mando")
        }
    }
}

/// Where a `HubPackageApp` was found on this Mac.
nonisolated struct InstalledHubPackage: Equatable, Sendable {
    let path: String
    let version: String
    let bundleID: String
}
