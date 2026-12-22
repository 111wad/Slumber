import Carbon
import Foundation

/// Reads melonDS's own settings. Slumber never writes them.
nonisolated enum MelonDSConfig {
    enum Button: String, CaseIterable, Sendable {
        case a = "A", b = "B", x = "X", y = "Y", l = "L", r = "R"
        case select = "Select", start = "Start"
        case up = "Up", down = "Down", left = "Left", right = "Right"
    }

    private static var contents: String? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/melonDS/melonDS.toml")
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Games opened in melonDS, last one first. melonDS keeps ten and saves them as soon as it opens a game.
    static var recentGames: [URL] {
        guard let contents, let start = contents.range(of: "RecentROM = [") else { return [] }
        var paths: [String] = []
        var quote: Character?
        var isEscaped = false
        var path = ""
        for character in contents[start.upperBound...] {
            if let open = quote {
                if isEscaped {
                    path.append(character)
                    isEscaped = false
                } else if character == "\\", open == "\"" {
                    isEscaped = true
                } else if character == open {
                    paths.append(path)
                    path = ""
                    quote = nil
                } else {
                    path.append(character)
                }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "]" {
                break
            }
        }
        return paths.map { URL(fileURLWithPath: $0) }
    }

    /// Folder of the last game opened in melonDS that is still there.
    static var recentGamesFolder: URL? {
        recentGames.first { FileManager.default.fileExists(atPath: $0.path) }?.deletingLastPathComponent()
    }

    /// The key each DS button has in melonDS, so Slumber can press it for the controller. Empty when the user has
    /// assigned the controller in melonDS itself: then melonDS reads it, and keys would press everything twice.
    static func keysForController() -> [Button: CGKeyCode] {
        guard let contents else { return [:] }
        let joystick = values(in: "[Instance0.Joystick]", of: contents)
        guard Button.allCases.allSatisfy({ joystick[$0.rawValue] ?? -1 == -1 }) else { return [:] }
        let keyboard = values(in: "[Instance0.Keyboard]", of: contents)
        return Dictionary(uniqueKeysWithValues: Button.allCases.compactMap { button in
            keyboard[button.rawValue].flatMap(keyCode(forQtKey:)).map { (button, $0) }
        })
    }

    private static func values(in section: String, of contents: String) -> [String: Int] {
        var result: [String: Int] = [:]
        var isInside = false
        for line in contents.split(separator: "\n") {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                isInside = line == section
            } else if isInside {
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, let value = Int(parts[1]) { result[parts[0]] = value }
            }
        }
        return result
    }

    /// Letters, digits, arrows and the usual large keys. Qt uses the character for letters and digits.
    private static func keyCode(forQtKey key: Int) -> CGKeyCode? {
        qtKeys[key].map { CGKeyCode($0) }
    }

    private static let qtKeys: [Int: Int] = [
        65: kVK_ANSI_A, 66: kVK_ANSI_B, 67: kVK_ANSI_C, 68: kVK_ANSI_D, 69: kVK_ANSI_E, 70: kVK_ANSI_F,
        71: kVK_ANSI_G, 72: kVK_ANSI_H, 73: kVK_ANSI_I, 74: kVK_ANSI_J, 75: kVK_ANSI_K, 76: kVK_ANSI_L,
        77: kVK_ANSI_M, 78: kVK_ANSI_N, 79: kVK_ANSI_O, 80: kVK_ANSI_P, 81: kVK_ANSI_Q, 82: kVK_ANSI_R,
        83: kVK_ANSI_S, 84: kVK_ANSI_T, 85: kVK_ANSI_U, 86: kVK_ANSI_V, 87: kVK_ANSI_W, 88: kVK_ANSI_X,
        89: kVK_ANSI_Y, 90: kVK_ANSI_Z,
        48: kVK_ANSI_0, 49: kVK_ANSI_1, 50: kVK_ANSI_2, 51: kVK_ANSI_3, 52: kVK_ANSI_4,
        53: kVK_ANSI_5, 54: kVK_ANSI_6, 55: kVK_ANSI_7, 56: kVK_ANSI_8, 57: kVK_ANSI_9,
        0x20: kVK_Space, 0x0100_0001: kVK_Tab, 0x0100_0003: kVK_Delete, 0x0100_0004: kVK_Return,
        0x0100_0012: kVK_LeftArrow, 0x0100_0013: kVK_UpArrow, 0x0100_0014: kVK_RightArrow, 0x0100_0015: kVK_DownArrow,
    ]
}
