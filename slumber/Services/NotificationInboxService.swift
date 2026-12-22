import AppKit
import Observation
import SQLite3

/// The notifications waiting in macOS Notification Center from messaging and social apps (`SocialApps`), for the
/// Quick Menu. Apps whose notifications are turned off in System Settings are left out.
///
/// macOS has no public API for other apps' notifications, so this reads Notification Center's own database, which needs
/// Full Disk Access. It is read-only, and what it reads stays in memory: it is never saved, logged or sent anywhere.
/// Nothing is read until the user opens the list for the first time.
@MainActor
@Observable
final class NotificationInboxService {
    enum Access {
        case unknown, granted
        /// Full Disk Access is missing.
        case denied
        /// The database is missing or has a layout Slumber does not know.
        case unsupported
    }

    struct Item: Identifiable {
        let id: Int64
        let bundleID: String
        let appName: String
        let icon: NSImage?
        let title: String
        let body: String
        let date: Date
    }

    private static let enabledKey = "slumber.notificationsInQuickMenu"

    private(set) var items: [Item] = []
    private(set) var access: Access = .unknown
    /// `true` once the user has opened the list, which is what allows the menu to show the count.
    private(set) var isEnabled = UserDefaults.standard.bool(forKey: enabledKey)

    /// The switch in Settings. Turning it off also forgets what was read.
    @ObservationIgnored var isAllowed = true {
        didSet {
            guard !isAllowed else { return }
            items = []
            access = .unknown
        }
    }

    @ObservationIgnored private var apps: [String: (name: String, icon: NSImage?)] = [:]
    @ObservationIgnored private var isRefreshing = false

    /// "WhatsApp 3 · Discord 1", without any message text: the menu can be open in front of other people.
    var summary: String {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for item in items {
            if counts[item.appName] == nil { order.append(item.appName) }
            counts[item.appName, default: 0] += 1
        }
        let shown = order.prefix(3).map { "\($0) \(counts[$0] ?? 0)" }.joined(separator: " · ")
        return order.count > 3 ? shown + " · …" : shown
    }

    func enable() {
        guard !isEnabled else { return }
        isEnabled = true
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
    }

    func refresh() async {
        guard isAllowed, isEnabled, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let result = await Task.detached(priority: .userInitiated) {
            NotificationDatabase.read(
                at: NotificationDatabase.systemURL,
                blocked: NotificationDatabase.blockedApps(in: NotificationDatabase.settingsURL)
            )
        }.value
        // Turned off while reading.
        guard isAllowed else { return }
        switch result {
        case .notifications(let records):
            access = .granted
            items = records.map { record in
                let app = appInfo(for: record.bundleID)
                return Item(
                    id: record.id, bundleID: record.bundleID, appName: app.name, icon: app.icon,
                    title: record.title, body: record.body, date: record.date
                )
            }
        case .denied:
            access = .denied
            items = []
        case .unsupported:
            access = .unsupported
            items = []
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func appInfo(for bundleID: String) -> (name: String, icon: NSImage?) {
        if let known = apps[bundleID] { return known }
        var info: (name: String, icon: NSImage?) = (SocialApps.names[bundleID] ?? bundleID, nil)
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = FileManager.default.displayName(atPath: url.path)
            info = (name.hasSuffix(".app") ? String(name.dropLast(4)) : name, NSWorkspace.shared.icon(forFile: url.path))
        }
        apps[bundleID] = info
        return info
    }
}

/// The apps whose notifications the Quick Menu shows. Includes iPhone versions, for notifications sent from the iPhone.
nonisolated enum SocialApps {
    static let names: [String: String] = [
        "net.whatsapp.WhatsApp": "WhatsApp",
        "com.apple.MobileSMS": "Messages",
        "com.apple.FaceTime": "FaceTime",
        "com.apple.mobilephone": "Phone",
        "com.hnc.Discord": "Discord",
        "com.hnc.DiscordPTB": "Discord PTB",
        "com.hnc.DiscordCanary": "Discord Canary",
        "com.hammerandchisel.discord": "Discord",
        "ru.keepcoder.Telegram": "Telegram",
        "com.tdesktop.Telegram": "Telegram",
        "ph.telegra.Telegraph": "Telegram",
        "org.whispersystems.signal-desktop": "Signal",
        "org.whispersystems.signal": "Signal",
        "com.facebook.archon": "Messenger",
        "com.facebook.Messenger": "Messenger",
        "com.facebook.Facebook": "Facebook",
        "com.burbn.instagram": "Instagram",
        "com.atebits.Tweetie2": "X",
        "com.zhiliaoapp.musically": "TikTok",
        "com.toyopagroup.picaboo": "Snapchat",
        "com.reddit.Reddit": "Reddit",
        "com.tinyspeck.slackmacgap": "Slack",
        "com.microsoft.teams2": "Teams",
        "com.tencent.xinWeChat": "WeChat",
        "jp.naver.line.mac": "LINE",
        "com.viber.osx": "Viber",
    ]

    private static let canonicalIDs = Dictionary(uniqueKeysWithValues: names.keys.map { ($0.lowercased(), $0) })

    /// macOS stores some identifiers in lower case and some with a prefix such as "_SYSTEM_CENTER_:". Websites use
    /// "_WEB_CENTER_:" and are never social apps here.
    static func bundleID(forStored identifier: String) -> String? {
        let plain = identifier.split(separator: ":").last.map(String.init) ?? identifier
        return canonicalIDs[plain.lowercased()]
    }
}

/// Reads Notification Center's SQLite database.
nonisolated enum NotificationDatabase {
    struct Record: Sendable {
        let id: Int64
        let bundleID: String
        let title: String
        let body: String
        let date: Date
    }

    enum Result: Sendable {
        case notifications([Record])
        case denied
        case unsupported
    }

    private static let limit = 50

    private static var container: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.usernoted")
    }

    static var systemURL: URL { container.appendingPathComponent("db2/db") }
    static var settingsURL: URL { container.appendingPathComponent("Library/Preferences/group.com.apple.usernoted.plist") }

    /// Social apps with "Allow notifications" off in System Settings (bit 25 of each app's flags). Notification Center
    /// keeps recording those. `~/Library/Preferences/com.apple.ncprefs.plist` is an old copy macOS no longer updates.
    static func blockedApps(in url: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: url),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let apps = root["apps"] as? [[String: Any]] else { return [] }
        return Set(apps.compactMap { app in
            // The "_SYSTEM_CENTER_:" entries are a separate switch for the same app.
            guard let identifier = app["bundle-id"] as? String, !identifier.contains(":"),
                  let flags = (app["flags"] as? NSNumber)?.int64Value, flags & (1 << 25) == 0 else { return nil }
            return SocialApps.bundleID(forStored: identifier)
        })
    }

    static func read(at url: URL, blocked: Set<String> = []) -> Result {
        // SQLite does not tell a missing permission from a missing file, so ask the system first.
        let descriptor = open(url.path, O_RDONLY)
        guard descriptor >= 0 else {
            return errno == EPERM || errno == EACCES ? .denied : .unsupported
        }
        close(descriptor)

        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        // With no "-wal" file nobody has the database open, and SQLite only reads it if told that it will not change.
        let isInUse = FileManager.default.fileExists(atPath: url.path + "-wal")
        let address = url.absoluteString + (isInUse ? "" : "?immutable=1")
        guard sqlite3_open_v2(address, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            return .unsupported
        }
        sqlite3_busy_timeout(database, 500)

        let query = """
        SELECT r.rec_id, a.identifier, r.data, r.delivered_date
        FROM record r JOIN app a ON a.app_id = r.app_id
        WHERE r.delivered_date IS NOT NULL
        ORDER BY r.delivered_date DESC
        """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else { return .unsupported }

        var records: [Record] = []
        while records.count < limit {
            switch sqlite3_step(statement) {
            case SQLITE_ROW:
                guard let identifier = sqlite3_column_text(statement, 1),
                      let bundleID = SocialApps.bundleID(forStored: String(cString: identifier)),
                      !blocked.contains(bundleID),
                      let blob = sqlite3_column_blob(statement, 2) else { continue }
                let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(statement, 2)))
                guard let text = text(from: data) else { continue }
                records.append(Record(
                    id: sqlite3_column_int64(statement, 0),
                    bundleID: bundleID,
                    title: text.title,
                    body: text.body,
                    date: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(statement, 3))
                ))
            case SQLITE_DONE:
                return .notifications(records)
            default:
                return .unsupported
            }
        }
        return .notifications(records)
    }

    private static func text(from data: Data) -> (title: String, body: String)? {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let request = root["req"] as? [String: Any] else { return nil }
        // Localized texts come as [key, arguments…]; plain ones as a string.
        func string(_ key: String) -> String {
            let raw = request[key] as? String ?? (request[key] as? [Any])?.first as? String ?? ""
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let title = [string("titl"), string("subt")].filter { !$0.isEmpty }.joined(separator: " · ")
        let body = string("body")
        return title.isEmpty && body.isEmpty ? nil : (title, body)
    }
}
