import Foundation

/// What a controller model is, read from a JSON file that comes with the app. Its GLB is downloaded only if the user wants it,
/// except the one of the generic controller, which also comes with the app.
nonisolated struct ControllerModelManifest: Codable, Equatable, Identifiable, Sendable {
    /// Stays the same from one version to the next: `dualsense`.
    let id: String
    let name: String
    /// Name of the GLB once it is on this Mac.
    let file: String
    let version: String
    let license: String
    let author: String
    /// Where the original comes from.
    let source: URL
    /// Where the GLB is downloaded from. A new version needs another address, because older copies of Slumber still ask for this one.
    let download: URL
    /// Bytes of the GLB. One with another size is damaged or from another version.
    let size: Int
    /// Of the GLB. A download that does not match is thrown away.
    let sha256: String
    /// Controllers it stands for. Any controller with one of these in its name gets this model.
    let controllers: [String]
    /// Similar controllers of the same brand, for as long as they have no model of their own.
    let similar: [String]?
    /// Mesh of each button, by button. It can also be a node with several meshes, such as a cap and its symbol.
    ///
    /// Buttons: `a b x y`, `lb rb lt rt l4 r4`, `l3 r3` (the sticks), `pl pr`, `view menu home square profile touchpad`, and
    /// `dpadUp dpadDown dpadLeft dpadRight`. The ones the controller does not have are left out. Any other is ignored, like the `mute` of
    /// the DualSense, which macOS does not report.
    ///
    /// When the D-pad is one piece, `dpad` is the node with its four directions: it tilts, instead of only one of them going down.
    ///
    /// A pressed button lights up, and what is darker in it stays darker, so that its mark can still be read. If the mark is lighter than
    /// the button, its material needs a name that starts with `mark`: it turns dark.
    let buttons: [String: String]
    /// How much light it needs, compared with a white controller. A black one needs two or three times as much. `nil`: the same.
    let light: Double?
    /// Its colors. The first one is the GLB as it is.
    let colors: [Color]

    /// Another color of the same GLB: only some of its materials change.
    struct Color: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let name: Name
        /// The color that stands for it in the list, as `#RRGGBB`.
        let swatch: String
        /// Materials that get a plain color instead of theirs, or of their picture.
        let materials: [String: String]?
        /// Materials that keep their picture, multiplied by a color.
        let tints: [String: String]?
        /// How much light it needs. `nil`: the same as the model.
        let light: Double?
    }

    struct Name: Codable, Equatable, Sendable {
        let en: String
        let es: String
    }

    /// The one for every controller without a model of its own, or whose model is not on this Mac.
    var isGeneric: Bool { id == "xbox-one" }

    /// The color with that ID, or the first one.
    func color(_ id: String?) -> Color? {
        colors.first { $0.id == id } ?? colors.first
    }

    func stands(for controller: String) -> Bool {
        controllers.contains { controller.localizedCaseInsensitiveContains($0) }
    }

    /// The model of a controller, or a similar one if it has none. It must have a mesh for each of `buttons`.
    static func best(of manifests: [Self], for controller: String, with buttons: Set<String>) -> Self? {
        let able = manifests.filter { buttons.isSubset(of: $0.buttons.keys) }
        return able.first { $0.stands(for: controller) }
            ?? able.first { ($0.similar ?? []).contains { controller.localizedCaseInsensitiveContains($0) } }
    }
}
