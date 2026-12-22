import Foundation

struct CustomHubApp: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let bundleIdentifier: String?
    let appPath: String
}

enum HubItemAction: Sendable, Equatable {
    case launchExternal(ExternalAppTarget)
    case launchCustomApp(CustomHubApp)
    case openYouTubeTV
    case openSpotify
    case openPackages
    case openRadar
    case openSettings
}

struct HubAppItem: Identifiable, Sendable, Equatable {
    let id: String
    private let rawTitle: String
    let systemImage: String
    let accentIndex: Int
    let action: HubItemAction

    init(id: String, title: String, systemImage: String, accentIndex: Int, action: HubItemAction) {
        self.id = id
        self.rawTitle = title
        self.systemImage = systemImage
        self.accentIndex = accentIndex
        self.action = action
    }

    var title: String {
        switch id {
        case "packages": tr("Packages", "Paquetes")
        case "radar": tr("Controllers", "Mandos")
        case "settings": tr("Settings", "Ajustes")
        default: rawTitle
        }
    }

    /// Bundle IDs of the external app the tile opens. Empty for Slumber's own screens.
    var appBundleIDs: [String] {
        switch action {
        case .launchExternal(let target): target.candidateBundleIdentifiers
        case .launchCustomApp(let app): [app.bundleIdentifier].compactMap { $0 }.filter { $0 != Bundle.main.bundleIdentifier }
        case .openYouTubeTV: [AppLauncherService.vacuumTubeBundleID]
        case .openSpotify: [AppLauncherService.spontrolBundleID]
        case .openPackages, .openRadar, .openSettings: []
        }
    }

    static let builtInItems: [HubAppItem] = [
        HubAppItem(
            id: "infuse",
            title: "Infuse",
            systemImage: "film.stack.fill",
            accentIndex: 0,
            action: .launchExternal(.infuse)
        ),
        HubAppItem(
            id: "plex",
            title: "Plex HTPC",
            systemImage: "play.tv.fill",
            accentIndex: 1,
            action: .launchExternal(.plex)
        ),
        HubAppItem(
            id: "youtube",
            title: "YouTube TV",
            systemImage: "play.rectangle.fill",
            accentIndex: 2,
            action: .openYouTubeTV
        ),
        HubAppItem(
            id: "steam",
            title: "Steam Big Picture",
            systemImage: "gamecontroller.fill",
            accentIndex: 3,
            action: .launchExternal(.steamBigPicture)
        ),
        HubAppItem(
            id: "spotify",
            title: "Spontrol",
            systemImage: "waveform",
            accentIndex: 4,
            action: .openSpotify
        ),
        HubAppItem(
            id: "packages",
            title: "Paquetes",
            systemImage: "shippingbox.fill",
            accentIndex: 4,
            action: .openPackages
        ),
        HubAppItem(
            id: "radar",
            title: "Mandos",
            systemImage: "antenna.radiowaves.left.and.right",
            accentIndex: 5,
            action: .openRadar
        ),
        HubAppItem(
            id: "settings",
            title: "Ajustes",
            systemImage: "gearshape.fill",
            accentIndex: 0,
            action: .openSettings
        ),
    ]

    /// Apps and players. Slumber's own sections always stay on the Hub.
    var canLeaveHub: Bool {
        switch action {
        case .openPackages, .openRadar, .openSettings: false
        default: true
        }
    }

    nonisolated static let kodiBundleID = "org.xbmc.kodi"

    /// `installedPackages`: apps such as Kodi or RetroArch found on this Mac. Their tiles only exist while installed.
    static func combinedItems(
        customApps: [CustomHubApp],
        installedPackages: [ManagedPackageID: InstalledHubPackage] = [:]
    ) -> [HubAppItem] {
        var result = builtInItems
let insertIndex = 5 // Insert user apps immediately after the main apps
        let mappedCustom = customApps
            .filter { app in
                app.bundleIdentifier != AppLauncherService.plexServerBundleID
                    && !app.appPath.hasSuffix("/Plex Media Server.app")
            }
            .enumerated()
            .map { offset, app in
            HubAppItem(
                id: "custom-\(app.id)",
                title: app.name,
                systemImage: "app.fill",
                accentIndex: (offset + 2) % 6,
                action: .launchCustomApp(app)
            )
        }
        result.insert(contentsOf: mappedCustom, at: min(insertIndex, result.count))
        let packageItems = HubPackageApp.all.compactMap { app -> HubAppItem? in
            // Skipped when the user already added it to the Hub by hand.
            guard let installed = installedPackages[app.packageID],
                  !customApps.contains(where: { $0.bundleIdentifier == installed.bundleID }) else { return nil }
            let target = CustomHubApp(id: app.id, name: app.name, bundleIdentifier: installed.bundleID, appPath: installed.path)
            return HubAppItem(
                id: app.id,
                title: app.name,
                systemImage: app.systemImage,
                accentIndex: app.accentIndex,
                action: .launchCustomApp(target)
            )
        }
        result.insert(contentsOf: packageItems, at: min(insertIndex, result.count))
        return result
    }
}
