import Foundation

/// Frees the View button inside Kodi for Slumber's Quick Menu.
///
/// Kodi reads the controller itself and uses View to jump to its home screen or to leave the video, so one press would
/// do both things. This adds one extra keymap to the user's Kodi folder that turns only that button off. Nothing of
/// the user's is changed: deleting `slumber.xml` undoes it. Kodi reads keymaps when it starts.
enum KodiKeymap {
    /// Every Kodi window whose default keymap uses View.
    private static let windows = ["global", "FullscreenVideo", "FullscreenLiveTV", "FullscreenRadio", "TVGuide", "RadioGuide"]

    private static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Kodi/userdata/keymaps/slumber.xml")
    }

    static var contents: String {
        let sections = windows.map { window in
            """
              <\(window)>
                <joystick profile="game.controller.default">
                  <back>noop</back>
                </joystick>
              </\(window)>
            """
        }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!-- Added by Slumber: View opens Slumber's Quick Menu. Delete this file to give the button back to Kodi. -->
        <keymap>
        \(sections.joined(separator: "\n"))
        </keymap>

        """
    }

    /// Call before opening Kodi. With the Quick Menu on another button, View goes back to Kodi.
    static func sync(viewOpensQuickMenu: Bool) {
        let url = fileURL
        guard viewOpensQuickMenu else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard (try? String(contentsOf: url, encoding: .utf8)) != contents else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            SlumberLog.write("[Kodi] could not write the keymap: \(error.localizedDescription)")
        }
    }
}
