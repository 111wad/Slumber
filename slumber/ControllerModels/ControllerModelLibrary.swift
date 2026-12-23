import AppKit
import SceneKit

// The 3D models of controllers: where they come from, and how to get one ready to draw.
//
// This folder uses nothing from the rest of Slumber. The viewer asks `ControllerModelLibrary` for the model of a controller and gets
// SceneKit nodes. It never downloads anything: `ControllerModelStore` does, when the user asks for it.

/// A place that has models.
nonisolated protocol ControllerModelSource: Sendable {
    func manifests() async throws -> [ControllerModelManifest]
    /// The GLB on this Mac, ready to read. `nil` when it is not here.
    func file(of manifest: ControllerModelManifest) async throws -> URL?
}

/// The models Slumber knows. Their manifests, `<id>.controller.json`, come with the app. Each GLB is only here if it was
/// downloaded, except the ones included in the app.
nonisolated struct DownloadableControllerModels: ControllerModelSource {
    var folder = Bundle.main.resourceURL ?? Bundle.main.bundleURL
    var downloads = URL.applicationSupportDirectory.appending(path: "Slumber/ControllerModels", directoryHint: .isDirectory)

    func manifests() throws -> [ControllerModelManifest] {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix(".controller.json") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { try JSONDecoder().decode(ControllerModelManifest.self, from: Data(contentsOf: $0)) }
    }

    func file(of manifest: ControllerModelManifest) -> URL? {
        if isIncluded(manifest) { return included(manifest) }
        let file = destination(of: manifest)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// Whether its GLB comes with the app. It is never downloaded or deleted.
    func isIncluded(_ manifest: ControllerModelManifest) -> Bool {
        FileManager.default.fileExists(atPath: included(manifest).path)
    }

    private func included(_ manifest: ControllerModelManifest) -> URL { folder.appending(path: manifest.file) }

    /// Where its GLB is, or will be, when it is downloaded.
    func destination(of manifest: ControllerModelManifest) -> URL {
        downloads.appending(path: manifest.file)
    }

    /// Whether the whole GLB of this version is here.
    func isDownloaded(_ manifest: ControllerModelManifest) -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: destination(of: manifest).path)
        return attributes?[.size] as? Int == manifest.size
    }
}

nonisolated enum ControllerModelError: LocalizedError, Equatable {
    case wrongSize(file: String, expected: Int, found: Int)
    case missingMeshes([String])
    case missingMaterials([String])

    var errorDescription: String? {
        switch self {
        case .wrongSize(let file, let expected, let found): "\(file) has \(found) bytes instead of \(expected)"
        case .missingMeshes(let meshes): "the model has no mesh called \(meshes.joined(separator: ", "))"
        case .missingMaterials(let materials): "the model has no material called \(materials.joined(separator: ", "))"
        }
    }
}

/// A model ready to draw. Whoever gets it is the only one with its nodes, so they can be read on one thread and drawn on another.
nonisolated struct ControllerModel: @unchecked Sendable {
    let manifest: ControllerModelManifest
    let node: SCNNode
    /// How much light it needs in its color, compared with a white controller.
    let light: Double
}

nonisolated struct ControllerModelLibrary: Sendable {
    static let shared = ControllerModelLibrary(sources: [DownloadableControllerModels()])

    let sources: [any ControllerModelSource]

    /// The model of a controller, or a similar one, with a mesh for each of `buttons`. `nil` when there is none, or it is not downloaded. It throws
    /// when there is one but it cannot be used: its file is damaged, or it lacks something from its manifest. A source that fails does not
    /// stop the next ones. `color`: the ID of one of its colors, or the first one.
    @concurrent
    func model(for controller: String, with buttons: Set<String> = [], color: String? = nil) async throws -> ControllerModel? {
        var failure: (any Error)?
        for source in sources {
            do {
                let manifest = ControllerModelManifest.best(of: try await source.manifests(), for: controller, with: buttons)
                if let manifest, let file = try await source.file(of: manifest) { return try Self.read(manifest, from: file, color: color) }
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
        return nil
    }

    /// The one for every controller without a model of its own.
    @concurrent
    func genericModel(color: String? = nil) async throws -> ControllerModel? {
        for source in sources {
            if let manifest = try await source.manifests().first(where: \.isGeneric), let file = try await source.file(of: manifest) {
                return try Self.read(manifest, from: file, color: color)
            }
        }
        return nil
    }

    private static func read(_ manifest: ControllerModelManifest, from file: URL, color: String?) throws -> ControllerModel {
        let data = try Data(contentsOf: file)
        guard data.count == manifest.size else {
            throw ControllerModelError.wrongSize(file: manifest.file, expected: manifest.size, found: data.count)
        }
        let node = try GLBReader.read(data)
        let missing = Set(manifest.buttons.values).filter { mesh in
            guard let found = node.childNode(withName: mesh, recursively: true) else { return true }
            return found.boundingSphere.radius <= 0
        }
        guard missing.isEmpty else { throw ControllerModelError.missingMeshes(missing.sorted()) }
        let color = manifest.color(color)
        if let color { try paint(node, color) }
        return ControllerModel(manifest: manifest, node: node, light: color?.light ?? manifest.light ?? 1)
    }

    /// The meshes and the pictures stay the same: a color is only a change of materials.
    private static func paint(_ node: SCNNode, _ color: ControllerModelManifest.Color) throws {
        let paints = color.materials ?? [:], tints = color.tints ?? [:]
        var missing = Set(paints.keys).union(tints.keys)
        guard !missing.isEmpty else { return }
        node.enumerateHierarchy { node, _ in
            for material in node.geometry?.materials ?? [] {
                guard let name = material.name else { continue }
                if let paint = paints[name].flatMap(NSColor.init(hex:)) {
                    material.diffuse.contents = paint
                    material.multiply.contents = NSColor.white
                    missing.remove(name)
                } else if let tint = tints[name].flatMap(NSColor.init(hex:)) {
                    material.multiply.contents = tint
                    missing.remove(name)
                }
            }
        }
        // glTF nodes are read on a thread without a run loop: see `GLBReader.read`.
        SCNTransaction.flush()
        guard missing.isEmpty else { throw ControllerModelError.missingMaterials(missing.sorted()) }
    }
}

nonisolated extension NSColor {
    /// From `#RRGGBB`.
    convenience init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        self.init(
            srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1
        )
    }
}
