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

    static let kodiID = "kodi"
    nonisolated static let kodiBundleID = "org.xbmc.kodi"

    /// `kodiPath`: where Kodi is installed, if it is. Its tile only exists then, since Slumber never installs it.
    static func combinedItems(customApps: [CustomHubApp], kodiPath: String? = nil) -> [HubAppItem] {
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
        // Skipped when the user already added Kodi to the Hub by hand.
        if let kodiPath, !customApps.contains(where: { $0.bundleIdentifier == kodiBundleID }) {
            let kodi = CustomHubApp(id: kodiID, name: "Kodi", bundleIdentifier: kodiBundleID, appPath: kodiPath)
            result.insert(
                HubAppItem(id: kodiID, title: "Kodi", systemImage: "play.tv", accentIndex: 1, action: .launchCustomApp(kodi)),
                at: min(insertIndex, result.count)
            )
        }
        return result
    }
}
