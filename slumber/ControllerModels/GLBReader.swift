import AppKit
import ImageIO
import SceneKit

nonisolated enum GLBError: LocalizedError, Equatable {
    case damaged(String)
    case unsupported(String)

    var errorDescription: String? {
        switch self {
        case .damaged(let detail): "damaged GLB: \(detail)"
        case .unsupported(let detail): "GLB not supported: \(detail)"
        }
    }
}

/// Reads a GLB (glTF 2.0 in one file) as SceneKit nodes, because macOS only opens USDZ and OBJ.
///
/// It keeps the names and positions of the nodes, the meshes, and the materials with their textures. It does not read animations,
/// skins or compressed meshes. A file may come from the internet, so every position in it is checked before reading there.
nonisolated struct GLBReader {
    private let document: Document
    private let binary: Data
    private var geometries: [Int: SCNGeometry] = [:]
    private var materials: [Int: SCNMaterial] = [:]
    private var images: [Int: CGImage] = [:]
    private var usedNodes: Set<Int> = []

    static func read(_ data: Data) throws -> SCNNode {
        // SceneKit keeps what each thread does apart until its run loop goes round. A background thread has none, and without this the
        // materials would later ignore every change.
        defer { SCNTransaction.flush() }
        var reader = try GLBReader(data)
        return try reader.makeScene()
    }

    private init(_ data: Data) throws {
        guard data.count >= 12, Self.number(in: data, at: 0) == 0x4654_6C67 else { throw GLBError.damaged("it is not a GLB") }
        guard Self.number(in: data, at: 4) == 2 else { throw GLBError.unsupported("only glTF 2") }

        var chunks: [Int: Data] = [:]
        var offset = 12
        while data.count - offset >= 8 {
            let length = Self.number(in: data, at: offset)
            guard length <= data.count - offset - 8 else { throw GLBError.damaged("it is cut short") }
            let start = data.startIndex + offset + 8
            let kind = Self.number(in: data, at: offset + 4)
            if chunks[kind] == nil { chunks[kind] = data.subdata(in: start..<start + length) }
            offset += 8 + length
        }
        guard let json = chunks[0x4E4F_534A] else { throw GLBError.damaged("it has no description") }
        do {
            document = try JSONDecoder().decode(Document.self, from: json)
        } catch {
            throw GLBError.damaged("its description cannot be read")
        }
        binary = chunks[0x004E_4942] ?? Data()

        let known: Set = ["KHR_materials_emissive_strength", "KHR_mesh_quantization"]
        let missing = Set(document.extensionsRequired ?? []).subtracting(known)
        guard missing.isEmpty else { throw GLBError.unsupported(missing.sorted().joined(separator: ", ")) }
    }

    private static func number(in data: Data, at offset: Int) -> Int {
        data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self))) }
    }

    private func item<Item>(_ index: Int, of list: [Item]?) throws -> Item {
        guard let list, list.indices.contains(index) else { throw GLBError.damaged("something it names is missing") }
        return list[index]
    }

    // MARK: Nodes

    private mutating func makeScene() throws -> SCNNode {
        let root = SCNNode()
        for index in try item(document.scene ?? 0, of: document.scenes).nodes ?? [] {
            root.addChildNode(try makeNode(index, depth: 0))
        }
        return root
    }

    private mutating func makeNode(_ index: Int, depth: Int) throws -> SCNNode {
        // A node has only one parent. Without these checks, one inside itself or a very long chain would use up the memory.
        guard usedNodes.insert(index).inserted, depth < 64 else { throw GLBError.damaged("its nodes are tangled") }
        let source = try item(index, of: document.nodes)
        let node = SCNNode()
        node.name = source.name
        if let m = source.matrix, m.count == 16 {
            node.simdTransform = simd_float4x4(columns: (
                SIMD4(m[0], m[1], m[2], m[3]), SIMD4(m[4], m[5], m[6], m[7]), SIMD4(m[8], m[9], m[10], m[11]), SIMD4(m[12], m[13], m[14], m[15])
            ))
        } else {
            if let t = source.translation, t.count == 3 { node.simdPosition = SIMD3(t[0], t[1], t[2]) }
            if let r = source.rotation, r.count == 4 { node.simdOrientation = simd_quatf(ix: r[0], iy: r[1], iz: r[2], r: r[3]) }
            if let s = source.scale, s.count == 3 { node.simdScale = SIMD3(s[0], s[1], s[2]) }
        }
        if let mesh = source.mesh { node.geometry = try geometry(mesh) }
        for child in source.children ?? [] { node.addChildNode(try makeNode(child, depth: depth + 1)) }
        return node
    }

    // MARK: Meshes

    /// One geometry per mesh, also when several nodes use it. SceneKit wants the vertices of all its parts together, and glTF has them
    /// apart.
    private mutating func geometry(_ index: Int) throws -> SCNGeometry {
        if let geometry = geometries[index] { return geometry }
        let mesh = try item(index, of: document.meshes)
        var positions: [Float] = []
        var normals: [Float] = []
        var elements: [SCNGeometryElement] = []
        var elementMaterials: [SCNMaterial] = []
        // A part with a plain color may come without coordinates for pictures, next to one that has them.
        let layers = (0..<4).prefix { layer in mesh.primitives.contains { $0.attributes["TEXCOORD_\(layer)"] != nil } }
        var coordinates: [[Float]] = Array(repeating: [], count: layers.count)

        for primitive in mesh.primitives {
            guard primitive.mode ?? 4 == 4 else { throw GLBError.unsupported("only triangles") }
            guard let position = primitive.attributes["POSITION"], let normal = primitive.attributes["NORMAL"] else {
                throw GLBError.unsupported("meshes without normals")
            }
            let first = positions.count / 3
            let newPositions = try floats(position, perVertex: 3)
            let count = newPositions.count / 3
            positions += newPositions
            normals += try floats(normal, perVertex: 3)
            for layer in layers {
                coordinates[layer] += try primitive.attributes["TEXCOORD_\(layer)"].map { try floats($0, perVertex: 2) }
                    ?? Array(repeating: 0, count: count * 2)
            }
            guard normals.count == positions.count, coordinates.allSatisfy({ $0.count / 2 == positions.count / 3 }) else {
                throw GLBError.damaged("a mesh has missing vertices")
            }

            let indices = try primitive.indices.map { try self.indices($0, vertices: count, first: first) }
                ?? (0..<count).map { UInt32(first + $0) }
            guard indices.count.isMultiple(of: 3) else { throw GLBError.damaged("a mesh has half a triangle") }
            elements.append(SCNGeometryElement(indices: indices, primitiveType: .triangles))
            elementMaterials.append(try primitive.material.map { try material($0) } ?? Self.plainMaterial())
        }

        let sources = [
            Self.source(positions, .vertex, perVertex: 3),
            Self.source(normals, .normal, perVertex: 3),
        ] + coordinates.map { Self.source($0, .texcoord, perVertex: 2) }
        let geometry = SCNGeometry(sources: sources, elements: elements)
        geometry.name = mesh.name
        geometry.materials = elementMaterials
        geometries[index] = geometry
        return geometry
    }

    private static func source(_ values: [Float], _ semantic: SCNGeometrySource.Semantic, perVertex: Int) -> SCNGeometrySource {
        SCNGeometrySource(
            data: values.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: values.count / perVertex, usesFloatComponents: true,
            componentsPerVector: perVertex, bytesPerComponent: 4, dataOffset: 0, dataStride: perVertex * 4
        )
    }

    // MARK: Numbers

    private struct Layout {
        let start: Int, stride: Int, count: Int, perItem: Int, bytes: Int, type: Int
    }

    private func layout(_ index: Int) throws -> Layout {
        let accessor = try item(index, of: document.accessors)
        guard accessor.sparse == nil, let viewIndex = accessor.bufferView else { throw GLBError.unsupported("sparse data") }
        let view = try item(viewIndex, of: document.bufferViews)
        guard view.buffer == 0,
              let perItem = ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4][accessor.type],
              let bytes = [5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4][accessor.componentType] else {
            throw GLBError.unsupported("a kind of data")
        }
        let (viewStart, start) = (view.byteOffset ?? 0, accessor.byteOffset ?? 0)
        let stride = view.byteStride ?? perItem * bytes
        // Each number on its own first, so that the sums below cannot overflow.
        guard [viewStart, view.byteLength, start, accessor.count].allSatisfy((0...binary.count).contains), accessor.count > 0,
              (perItem * bytes...252).contains(stride),
              viewStart + view.byteLength <= binary.count,
              start + (accessor.count - 1) * stride + perItem * bytes <= view.byteLength else {
            throw GLBError.damaged("its data ends too soon")
        }
        return Layout(start: viewStart + start, stride: stride, count: accessor.count, perItem: perItem, bytes: bytes, type: accessor.componentType)
    }

    private func floats(_ index: Int, perVertex: Int) throws -> [Float] {
        let layout = try layout(index)
        guard layout.perItem == perVertex else { throw GLBError.damaged("a mesh has data of another kind") }
        let normalized = try item(index, of: document.accessors).normalized ?? false
        let total = layout.count * perVertex
        return binary.withUnsafeBytes { bytes in
            if layout.type == 5126, layout.stride == perVertex * 4 {
                return [Float](unsafeUninitializedCapacity: total) { values, count in
                    UnsafeMutableRawBufferPointer(values).copyMemory(from: UnsafeRawBufferPointer(rebasing: bytes[layout.start..<layout.start + total * 4]))
                    count = total
                }
            }
            func value<Number: BinaryInteger & FixedWidthInteger>(_ offset: Int, _: Number.Type) -> Float {
                let number = Float(Number(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: Number.self)))
                return normalized ? max(number / Float(Number.max), -1) : number
            }
            return (0..<total).map { position in
                let offset = layout.start + position / perVertex * layout.stride + position % perVertex * layout.bytes
                return switch layout.type {
                case 5120: value(offset, Int8.self)
                case 5121: value(offset, UInt8.self)
                case 5122: value(offset, Int16.self)
                case 5123: value(offset, UInt16.self)
                case 5125: value(offset, UInt32.self)
                default: bytes.loadUnaligned(fromByteOffset: offset, as: Float.self)
                }
            }
        }
    }

    /// `first`: where the vertices of this part start in its geometry.
    private func indices(_ index: Int, vertices: Int, first: Int) throws -> [UInt32] {
        let layout = try layout(index)
        guard layout.perItem == 1, [5121, 5123, 5125].contains(layout.type) else { throw GLBError.damaged("a mesh has data of another kind") }
        let limit = UInt32(vertices)
        return try binary.withUnsafeBytes { bytes in
            try (0..<layout.count).map { position in
                let offset = layout.start + position * layout.stride
                let vertex: UInt32 = switch layout.type {
                case 5121: UInt32(bytes[offset])
                case 5123: UInt32(UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self)))
                default: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                }
                guard vertex < limit else { throw GLBError.damaged("a mesh has missing vertices") }
                return vertex + UInt32(first)
            }
        }
    }

    // MARK: Materials

    private static func plainMaterial() -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = NSColor.white
        material.metalness.contents = 1.0
        material.roughness.contents = 1.0
        return material
    }

    private mutating func material(_ index: Int) throws -> SCNMaterial {
        if let material = materials[index] { return material }
        let source = try item(index, of: document.materials)
        let material = Self.plainMaterial()
        material.name = source.name
        material.isDoubleSided = source.doubleSided ?? false

        let surface = source.pbrMetallicRoughness
        let color = surface?.baseColorFactor ?? [1, 1, 1, 1]
        if let texture = surface?.baseColorTexture {
            try apply(texture, to: material.diffuse)
            material.multiply.contents = Self.color(color)
        } else {
            material.diffuse.contents = Self.color(color)
        }
        material.metalness.contents = Double(surface?.metallicFactor ?? 1)
        material.roughness.contents = Double(surface?.roughnessFactor ?? 1)
        if let texture = surface?.metallicRoughnessTexture {
            try apply(texture, to: material.metalness)
            material.metalness.textureComponents = .blue
            material.metalness.intensity = CGFloat(surface?.metallicFactor ?? 1)
            try apply(texture, to: material.roughness)
            material.roughness.textureComponents = .green
            material.roughness.intensity = CGFloat(surface?.roughnessFactor ?? 1)
        }
        if let texture = source.normalTexture {
            try apply(texture, to: material.normal)
            material.normal.intensity = CGFloat(texture.scale ?? 1)
        }
        if let glow = source.emissiveFactor, glow.contains(where: { $0 > 0 }) {
            material.emission.contents = Self.color(glow)
            material.emission.intensity = CGFloat(source.extensions?.emissiveStrength?.emissiveStrength ?? 1)
        }
        let isSeeThrough = source.alphaMode ?? "OPAQUE" != "OPAQUE"
        material.blendMode = isSeeThrough ? .alpha : .replace
        material.writesToDepthBuffer = !isSeeThrough
        materials[index] = material
        return material
    }

    /// glTF gives colors as linear light, not as sRGB.
    private static func color(_ values: [Float]) -> NSColor {
        let parts = (values + [1, 1, 1, 1]).prefix(4).enumerated().map { CGFloat($0.offset < values.count ? $0.element : 1) }
        return CGColorSpace(name: CGColorSpace.linearSRGB)
            .flatMap { CGColor(colorSpace: $0, components: parts) }
            .flatMap(NSColor.init(cgColor:)) ?? .white
    }

    private mutating func apply(_ reference: Document.TextureReference, to property: SCNMaterialProperty) throws {
        let texture = try item(reference.index, of: document.textures)
        guard let source = texture.source else { throw GLBError.unsupported("a kind of picture") }
        property.contents = try image(source)
        property.mappingChannel = reference.texCoord ?? 0
        let sampler = try texture.sampler.map { try item($0, of: document.samplers) }
        property.wrapS = Self.wrapMode(sampler?.wrapS)
        property.wrapT = Self.wrapMode(sampler?.wrapT)
        property.mipFilter = .linear
    }

    private static func wrapMode(_ code: Int?) -> SCNWrapMode {
        switch code {
        case 33071: .clamp
        case 33648: .mirror
        default: .repeat
        }
    }

    /// Only pictures inside the GLB. It never opens a path or an address written in it.
    private mutating func image(_ index: Int) throws -> CGImage {
        if let image = images[index] { return image }
        guard let viewIndex = try item(index, of: document.images).bufferView else { throw GLBError.unsupported("pictures outside the file") }
        let view = try item(viewIndex, of: document.bufferViews)
        let start = view.byteOffset ?? 0
        guard (0...binary.count).contains(start), (0...binary.count - start).contains(view.byteLength) else {
            throw GLBError.damaged("its data ends too soon")
        }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithData(binary.subdata(in: start..<start + view.byteLength) as CFData, nil),
              let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = size[kCGImagePropertyPixelWidth] as? Int, let height = size[kCGImagePropertyPixelHeight] as? Int,
              max(width, height) <= 4096,
              let image = CGImageSourceCreateImageAtIndex(source, 0, options) else {
            throw GLBError.damaged("a picture cannot be read")
        }
        images[index] = image
        return image
    }
}

/// The parts of the glTF description that `GLBReader` uses, with their names in the format.
private nonisolated struct Document: Decodable {
    struct Scene: Decodable { let nodes: [Int]? }

    struct Node: Decodable {
        let name: String?
        let mesh: Int?
        let children: [Int]?
        let matrix, translation, rotation, scale: [Float]?
    }

    struct Mesh: Decodable {
        struct Primitive: Decodable {
            let attributes: [String: Int]
            let indices, material, mode: Int?
        }

        let name: String?
        let primitives: [Primitive]
    }

    struct Accessor: Decodable {
        struct Sparse: Decodable {}

        let bufferView, byteOffset: Int?
        let componentType, count: Int
        let type: String
        let normalized: Bool?
        let sparse: Sparse?
    }

    struct BufferView: Decodable {
        let buffer, byteLength: Int
        let byteOffset, byteStride: Int?
    }

    struct TextureReference: Decodable {
        let index: Int
        let texCoord: Int?
        /// Only in normal maps.
        let scale: Float?
    }

    struct Material: Decodable {
        struct Surface: Decodable {
            let baseColorFactor: [Float]?
            let baseColorTexture, metallicRoughnessTexture: TextureReference?
            let metallicFactor, roughnessFactor: Float?
        }

        struct Extensions: Decodable {
            struct EmissiveStrength: Decodable { let emissiveStrength: Float? }

            let emissiveStrength: EmissiveStrength?

            enum CodingKeys: String, CodingKey { case emissiveStrength = "KHR_materials_emissive_strength" }
        }

        let name: String?
        let pbrMetallicRoughness: Surface?
        let normalTexture: TextureReference?
        let emissiveFactor: [Float]?
        let alphaMode: String?
        let doubleSided: Bool?
        let extensions: Extensions?
    }

    struct Texture: Decodable { let source, sampler: Int? }
    struct Sampler: Decodable { let wrapS, wrapT: Int? }
    struct Image: Decodable { let bufferView: Int? }

    let scene: Int?
    let scenes: [Scene]?
    let nodes: [Node]?
    let meshes: [Mesh]?
    let accessors: [Accessor]?
    let bufferViews: [BufferView]?
    let materials: [Material]?
    let textures: [Texture]?
    let samplers: [Sampler]?
    let images: [Image]?
    let extensionsRequired: [String]?
}
