import Foundation

/// An app from Packages that gets its own Hub tile while it is installed. Slumber never installs one on its own.
nonisolated struct HubPackageApp: Identifiable, Sendable {
    enum Source: Sendable {
        /// Homebrew cask that points to the official download.
        case cask(String)
        /// Newest GitHub release. `tagPrefix` is for projects that publish their Mac versions under their own tags.
        case github(repo: String, tagPrefix: String? = nil, assetSuffix: String)
    }

    /// What Slumber does with the controller while the app is in front. Home always returns to the Hub.
    enum ControllerMode: Sendable {
        /// The app reads the controller itself, menus included: Slumber only listens to Home.
        case app
        /// The app has no menus for the controller: Slumber adds a pointer, and presses its keys in games.
        case pointer
    }

    let packageID: ManagedPackageID
    let name: String
    /// The first one belongs to the build Slumber downloads; the rest are other builds of the same app.
    let bundleIDs: [String]
    let source: Source
    let sourceName: String
    let systemImage: String
    let accentIndex: Int
    var controllerMode = ControllerMode.app
    var launchArguments: [String] = []
    /// Added when Slumber opens apps in full screen.
    var fullScreenArguments: [String] = []
    /// A normal quit makes ARMSX2 crash on its way out (it exits without stopping its thread) and macOS shows a
    /// window that needs the mouse. SIGTERM takes its clean path, without asking for confirmation. Same code in PCSX2.
    var quitsWithSignal = false

    /// Also the id of its Hub tile, which saved layouts refer to.
    var id: String { packageID.rawValue }
    var appBundleName: String { "\(name).app" }

    static let all: [HubPackageApp] = [
        HubPackageApp(
            packageID: .kodi,
            name: "Kodi",
            bundleIDs: [HubAppItem.kodiBundleID],
            source: .cask("kodi"),
            sourceName: "kodi.tv",
            systemImage: "play.tv",
            accentIndex: 1
        ),
        HubPackageApp(
            packageID: .moonlight,
            name: "Moonlight",
            bundleIDs: ["com.moonlight-stream.Moonlight"],
            source: .cask("moonlight"),
            sourceName: "GitHub (moonlight-stream/moonlight-qt)",
            systemImage: "moon.stars.fill",
            accentIndex: 3
        ),
        // The plain `retroarch` cask is Intel only; the Metal one is universal.
        HubPackageApp(
            packageID: .retroarch,
            name: "RetroArch",
            bundleIDs: ["com.libretro.dist.RetroArch", "com.libretro.RetroArch"],
            source: .cask("retroarch-metal"),
            sourceName: "buildbot.libretro.com",
            systemImage: "arcade.stick.console.fill",
            accentIndex: 5
        ),
        // Intel only: it needs Rosetta, which macOS 28 limits to some old games.
        HubPackageApp(
            packageID: .pcsx2,
            name: "PCSX2",
            bundleIDs: ["net.pcsx2.pcsx2"],
            source: .cask("pcsx2"),
            sourceName: "GitHub (PCSX2/pcsx2)",
            systemImage: "opticaldisc.fill",
            accentIndex: 0,
            launchArguments: ["-bigpicture"],
            fullScreenArguments: ["-fullscreen"],
            quitsWithSignal: true
        ),
        // Its plain releases are for Android; the Mac ones have their own tags.
        HubPackageApp(
            packageID: .armsx2,
            name: "ARMSX2",
            bundleIDs: ["net.armsx2.armsx2"],
            source: .github(repo: "ARMSX2/ARMSX2", tagPrefix: "MacOSv", assetSuffix: ".zip"),
            sourceName: "GitHub (ARMSX2/ARMSX2)",
            systemImage: "opticaldisc",
            accentIndex: 2,
            launchArguments: ["-bigpicture"],
            fullScreenArguments: ["-fullscreen"],
            quitsWithSignal: true
        ),
        HubPackageApp(
            packageID: .melonds,
            name: "melonDS",
            bundleIDs: [melonDSBundleID],
            source: .github(repo: "melonDS-emu/melonDS", assetSuffix: "macos-universal.zip"),
            sourceName: "GitHub (melonDS-emu/melonDS)",
            systemImage: "rectangle.split.1x2.fill",
            accentIndex: 4,
            controllerMode: .pointer
        ),
    ]

    static let melonDSBundleID = "net.kuribo64.melonDS"

    static func app(forBundleID bundleID: String?) -> HubPackageApp? {
        guard let bundleID else { return nil }
        return all.first { $0.bundleIDs.contains(bundleID) }
    }

    static func app(for packageID: ManagedPackageID) -> HubPackageApp? {
        all.first { $0.packageID == packageID }
    }

    var summary: String {
        switch packageID {
        case .moonlight:
            tr("Streams games from your PC. The PC needs Sunshine, and you pair it once inside Moonlight. It reads the controller itself.", "Juega en streaming desde tu PC. El PC necesita Sunshine y se empareja una vez dentro de Moonlight. Maneja el mando él mismo.")
        case .retroarch:
            tr("Front end for emulators. Cores are downloaded inside RetroArch and you add your own games. It reads the controller itself.", "Interfaz para emuladores. Los cores se descargan dentro de RetroArch y los juegos los pones tú. Maneja el mando él mismo.")
        case .pcsx2:
            tr("PlayStation 2 emulator, opened in Big Picture so it works with the controller. Intel app: it needs Rosetta and may stop working on macOS 28. You add the BIOS and games.", "Emulador de PlayStation 2, abierto en Big Picture para usarlo con mando. App Intel: necesita Rosetta y puede dejar de funcionar en macOS 28. La BIOS y los juegos los pones tú.")
        case .armsx2:
            tr("PCSX2 fork built for Apple Silicon, opened in Big Picture so it works with the controller. You add the BIOS and games.", "Versión de PCSX2 hecha para Apple Silicon, abierta en Big Picture para usarla con mando. La BIOS y los juegos los pones tú.")
        case .melonds:
            tr("Nintendo DS emulator. \(Self.pointerHint). Not notarized by Apple. You add your own games.", "Emulador de Nintendo DS. \(Self.pointerHint). No está notarizado por Apple. Los juegos los pones tú.")
        default:
            tr("Open-source media center for your own films, series and music. It reads the controller itself.", "Centro multimedia libre para tus películas, series y música. Maneja el mando él mismo.")
        }
    }

    /// The controls Slumber adds in `ControllerMode.pointer`.
    static var pointerHint: String {
        tr(
            "Right stick: touch pen · \(buttonName(.rt)): touch",
            "Stick derecho: lápiz táctil · \(buttonName(.rt)): tocar"
        )
    }

    /// Short line for the app detection window.
    var detail: String {
        switch packageID {
        case .moonlight: tr("Game streaming from your PC", "Juegos en streaming desde tu PC")
        case .retroarch: tr("Emulators in one app, with gamepad support", "Emuladores en una sola app, con soporte de mando")
        case .pcsx2: tr("PlayStation 2 emulator (Intel, needs Rosetta)", "Emulador de PlayStation 2 (Intel, necesita Rosetta)")
        case .armsx2: tr("PlayStation 2 emulator for Apple Silicon", "Emulador de PlayStation 2 para Apple Silicon")
        case .melonds: tr("Nintendo DS emulator with a controller pointer", "Emulador de Nintendo DS con puntero para el mando")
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
