import AppKit
import SceneKit

/// Everything the 3D viewer can press, light up and bring closer. The raw values are the buttons of `ControllerModelManifest`.
enum Gamepad3DPart: String, CaseIterable, Sendable {
    case a, b, x, y
    case lb, rb, lt, rt, l4, r4
    case l3, r3
    case pl, pr
    case view, menu, home, square, profile, touchpad
    case dpadUp, dpadDown, dpadLeft, dpadRight
    /// The four directions together, in the controllers where they are one piece.
    case dpad

    fileprivate static let directions: Set<Gamepad3DPart> = [.dpadUp, .dpadDown, .dpadLeft, .dpadRight]
}

/// The controller the 3D viewer is about, to find its model.
struct Gamepad3DSubject: Equatable {
    /// `nil` without a controller: the generic one.
    let name: String?
    /// The buttons that not every controller has. A model without them would leave them without zoom or light, so it is not used.
    let extraButtons: Set<String>
    /// The viewer loads the model again when any of these changes.
    private let isAvailable: Bool
    let color: String?
    let genericColor: String?

    /// `model`: `nil` without a controller. Someone who asks for PlayStation names with another brand's controller sees a DualSense, like in
    /// the rest of Slumber.
    init(model: String?, buttons: [MappableControllerButton]) {
        let isPlayStation = model.map { $0.localizedCaseInsensitiveContains("DualSense") || $0.localizedCaseInsensitiveContains("DualShock") } ?? false
        let wantsPlayStation = ControllerLayoutStore.shared.preference == .playStation
        let name = wantsPlayStation && !isPlayStation ? "DualSense" : model
        self.init(name: name, extraButtons: Set(buttons.filter { [.l4, .r4, .pl, .pr].contains($0) }.map(\.rawValue)))
    }

    /// A model by itself, whatever controller is connected.
    init(_ manifest: ControllerModelManifest) {
        self.init(name: manifest.controllers.first ?? manifest.name, extraButtons: [])
    }

    private init(name: String?, extraButtons: Set<String>) {
        let store = ControllerModelStore.shared
        let manifest = name.flatMap { store.manifest(for: $0, with: extraButtons) }
        self.name = name
        self.extraButtons = extraButtons
        isAvailable = manifest.map(store.isAvailable) ?? false
        color = manifest.flatMap(store.color)?.id
        genericColor = store.generic.flatMap(store.color)?.id
    }
}

/// A `ControllerModel` standing in the 3D viewer. It works out how to move, light up and frame each button from its mesh, so a new model
/// only needs its manifest.
@MainActor
final class Gamepad3DModelRig {
    let node = SCNNode()
    /// How much light it needs, compared with a white controller.
    let neededLight: Double
    let isGeneric: Bool

    private struct Part {
        let node: SCNNode
        /// Where it is at rest in the rig, and how to go from there to the coordinates of its parent.
        let rest: simd_float4x4
        let toParent: simd_float4x4
        let low: SIMD3<Float>
        let high: SIMD3<Float>
        let lamps: [Lamp]

        var center: SIMD3<Float> { (low + high) / 2 }
    }

    /// A material of a button. No other mesh uses it.
    private struct Lamp {
        let material: SCNMaterial
        /// Its look at rest. With a picture, `color` is the tint of the picture.
        let color: NSColor
        let emission: Any?
        let hasPicture: Bool
        /// From 0 to 1: how much it lights up. Marks darker than their button stay darker, so they can still be read.
        let share: CGFloat
    }

    private struct State: Equatable {
        var amount: Float = 0
        var x: Float = 0
        var y: Float = 0
    }

    private var parts: [Gamepad3DPart: Part] = [:]
    private var states: [Gamepad3DPart: State] = [:]
    private var glow: NSColor?

    /// Every model is this wide, and at this height.
    private static let width: Float = 3.5
    private static let height: Float = -0.1

    init(_ model: ControllerModel) {
        neededLight = model.light
        isGeneric = model.manifest.isGeneric
        // glTF models lie face up, as on a table, with the triggers at the back. Here they stand and face the camera.
        let stand = SCNNode()
        stand.addChildNode(model.node)
        stand.simdOrientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        node.addChildNode(stand)
        let (low, high) = Self.bounds(of: node)
        let scale = Self.width / (high.x - low.x)
        stand.simdScale = SIMD3(repeating: scale)
        stand.simdPosition = [0, Self.height, 0] - (low + high) / 2 * scale

        for (button, mesh) in model.manifest.buttons {
            guard let part = Gamepad3DPart(rawValue: button), let found = node.childNode(withName: mesh, recursively: true) else { continue }
            // The directions of a one-piece D-pad light up on their own.
            parts[part] = makePart(found, lamps: part == .dpad ? [] : makeLamps(found))
        }
    }

    private static func bounds(of node: SCNNode) -> (SIMD3<Float>, SIMD3<Float>) {
        let (low, high) = node.boundingBox
        return (SIMD3(low), SIMD3(high))
    }

    private func makePart(_ found: SCNNode, lamps: [Lamp]) -> Part {
        let rest = node.simdConvertTransform(found.simdTransform, from: found.parent)
        let (low, high) = Self.bounds(of: found)
        let corners = (0..<8).map { corner -> SIMD3<Float> in
            let point = SIMD4(corner & 1 == 0 ? low.x : high.x, corner & 2 == 0 ? low.y : high.y, corner & 4 == 0 ? low.z : high.z, 1)
            let moved = rest * point
            return SIMD3(moved.x, moved.y, moved.z)
        }
        return Part(
            node: found,
            rest: rest,
            toParent: found.simdTransform * rest.inverse,
            low: corners.dropFirst().reduce(corners[0]) { simd_min($0, $1) },
            high: corners.dropFirst().reduce(corners[0]) { simd_max($0, $1) },
            lamps: lamps
        )
    }

    private func makeLamps(_ found: SCNNode) -> [Lamp] {
        var materials: [SCNMaterial] = []
        for mesh in [found] + found.childNodes(passingTest: { _, _ in true }) {
            guard let geometry = mesh.geometry?.copy() as? SCNGeometry else { continue }
            // Its own copies: other buttons may share the mesh or its materials, and they must not light up too.
            geometry.materials = geometry.materials.compactMap { $0.copy() as? SCNMaterial }
            mesh.geometry = geometry
            // Clear plastic stays clear: what is under it lights up.
            materials += geometry.materials.filter { ($0.diffuse.contents as? NSColor)?.alphaComponent ?? 1 == 1 }
        }
        func brightness(_ material: SCNMaterial) -> CGFloat {
            (material.diffuse.contents as? NSColor)?.usingColorSpace(.genericGray)?.whiteComponent ?? 1
        }
        func isMark(_ material: SCNMaterial) -> Bool { material.name?.hasPrefix("mark") == true }
        let brightest = materials.filter { !isMark($0) }.map(brightness).max() ?? 1
        return materials.map { material in
            let value = brightness(material)
            let color = material.diffuse.contents as? NSColor
            if color == nil {
                // It shines with its own drawing. Ready from the start: SceneKit takes a moment to prepare a new picture.
                material.emission.contents = material.diffuse.contents
                material.emission.mappingChannel = material.diffuse.mappingChannel
                material.emission.wrapS = material.diffuse.wrapS
                material.emission.wrapT = material.diffuse.wrapT
                material.emission.mipFilter = material.diffuse.mipFilter
                material.emission.intensity = 0
            }
            return Lamp(
                material: material,
                color: color ?? material.multiply.contents as? NSColor ?? .white,
                emission: material.emission.contents,
                hasPicture: color == nil,
                // A light mark on a dark button turns dark, or it would be the only thing to light up.
                share: isMark(material) ? 0.35 : value == brightest ? 1 : max(0.12, value / brightest)
            )
        }
    }

    // MARK: Pressing

    func update(_ snapshot: GamepadSnapshot, glow color: NSColor) {
        if glow != color {
            glow = color
            states = [:]
        }
        for (key, part) in parts {
            let state = Self.state(of: key, in: snapshot)
            guard states[key] != state else { continue }
            states[key] = state
            move(key, part, to: state)
            light(part, CGFloat(state.amount), color)
        }
    }

    private static func state(of part: Gamepad3DPart, in s: GamepadSnapshot) -> State {
        func pressed(_ isPressed: Bool) -> State { State(amount: isPressed ? 1 : 0) }
        // A stick glows softly while it moves, and fully when it is pressed.
        func stick(_ x: Float, _ y: Float, _ isPressed: Bool) -> State {
            State(amount: isPressed ? 1 : min(1, hypot(x, y)) * 0.45, x: x, y: y)
        }
        return switch part {
        case .a: pressed(s.buttonA)
        case .b: pressed(s.buttonB)
        case .x: pressed(s.buttonX)
        case .y: pressed(s.buttonY)
        case .lb: pressed(s.leftShoulder)
        case .rb: pressed(s.rightShoulder)
        case .lt: State(amount: s.leftTrigger)
        case .rt: State(amount: s.rightTrigger)
        case .l4: pressed(s.buttonL4)
        case .r4: pressed(s.buttonR4)
        case .l3: stick(s.leftX, s.leftY, s.leftStickClick)
        case .r3: stick(s.rightX, s.rightY, s.rightStickClick)
        case .pl: pressed(s.buttonPL)
        case .pr: pressed(s.buttonPR)
        case .view: pressed(s.buttonOptions)
        case .menu: pressed(s.buttonMenu)
        case .home: pressed(s.buttonHome)
        case .square: pressed(s.buttonShare)
        case .profile: pressed(s.buttonProfile)
        case .touchpad: pressed(s.buttonTouchpad)
        case .dpadUp: pressed(s.dpadUp)
        case .dpadDown: pressed(s.dpadDown)
        case .dpadLeft: pressed(s.dpadLeft)
        case .dpadRight: pressed(s.dpadRight)
        case .dpad: State(x: (s.dpadRight ? 1 : 0) - (s.dpadLeft ? 1 : 0), y: (s.dpadUp ? 1 : 0) - (s.dpadDown ? 1 : 0))
        }
    }

    private func move(_ key: Gamepad3DPart, _ part: Part, to state: State) {
        // The directions of a one-piece D-pad go where it goes.
        if parts[.dpad] != nil, Gamepad3DPart.directions.contains(key) { return }
        var offset = SIMD3<Float>.zero
        var turn = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var pivot = part.center
        switch key {
        case .lb, .rb, .l4, .r4:
            offset.y = -0.045 * state.amount
        case .lt, .rt:
            // The hinge is the edge next to the face of the controller.
            pivot = [part.center.x, part.low.y, part.high.z]
            turn = simd_quatf(angle: -0.32 * state.amount, axis: [1, 0, 0])
        case .l3, .r3:
            pivot.z = part.low.z
            turn = simd_quatf(angle: -0.34 * state.y, axis: [1, 0, 0]) * simd_quatf(angle: 0.34 * state.x, axis: [0, 1, 0])
            if state.amount == 1 { offset.z = -0.05 }
        case .dpad:
            turn = simd_quatf(angle: -0.14 * state.y, axis: [1, 0, 0]) * simd_quatf(angle: 0.14 * state.x, axis: [0, 1, 0])
        case .pl, .pr:
            // They barely stand out: any more and they would sink into the shell.
            offset.z = 0.018 * state.amount
        case .touchpad:
            offset.z = -0.015 * state.amount
        default:
            // The flat ones move less, or they would sink into the shell.
            offset.z = -min(0.03, 0.2 * (part.high.z - part.low.z)) * state.amount
        }
        part.node.simdTransform = part.toParent * Self.moving(by: pivot + offset) * simd_float4x4(turn) * Self.moving(by: -pivot) * part.rest
    }

    private static func moving(by offset: SIMD3<Float>) -> simd_float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(offset, 1)
        return matrix
    }

    /// The button gives off its own light, and its plastic takes that color too: the lights of the scene keep its shape visible.
    private func light(_ part: Part, _ amount: CGFloat, _ color: NSColor) {
        for lamp in part.lamps {
            let tint = color.scaled(by: lamp.share)
            if lamp.hasPicture {
                lamp.material.emission.intensity = 0.8 * amount
                lamp.material.multiply.contents = lamp.color.blended(withFraction: amount, of: tint) ?? tint
            } else {
                lamp.material.emission.contents = amount > 0 ? tint.scaled(by: 0.72 * amount) : lamp.emission
                lamp.material.diffuse.contents = lamp.color.blended(withFraction: amount, of: tint.scaled(by: 0.75)) ?? tint
            }
        }
    }

    // MARK: Zoom

    /// Where the camera goes to see a button up close, and how the controller turns to show it. `nil`: this model has no place for it.
    ///
    /// The generic controller also stands for others with more buttons. What it lacks does not light up, but the camera goes to where it
    /// would be: Share, between View and Menu; L4 and R4, next to the bumpers; PL and PR, behind the grips.
    func closeUp(of key: Gamepad3DPart) -> (camera: SCNVector3, angles: SCNVector3)? {
        let group: [(low: SIMD3<Float>, high: SIMD3<Float>)]
        func boxes(_ keys: [Gamepad3DPart]) -> [(low: SIMD3<Float>, high: SIMD3<Float>)] {
            keys.compactMap { parts[$0] }.map { ($0.low, $0.high) }
        }
        if Gamepad3DPart.directions.contains(key) {
            // The whole D-pad at once: going from one direction to the next does not move the camera.
            group = boxes(Array(Gamepad3DPart.directions))
        } else if parts[key] != nil {
            group = boxes([key])
        } else {
            group = switch key {
            case .square, .profile: boxes([.view, .menu])
            case .l4: boxes([.lb])
            case .r4: boxes([.rb])
            case .pl: [([-1.16, -0.75, -0.4], [-0.88, -0.13, -0.3])]
            case .pr: [([0.88, -0.75, -0.4], [1.16, -0.13, -0.3])]
            default: []
            }
        }
        guard !group.isEmpty else { return nil }
        let low = group.dropFirst().reduce(group[0].low) { simd_min($0, $1.low) }
        let high = group.dropFirst().reduce(group[0].high) { simd_max($0, $1.high) }
        let center = (low + high) / 2

        let isBehind = key == .pl || key == .pr
        let tilt: Float = switch key {
        case .lb, .rb, .l4, .r4: 0.80
        case .lt, .rt: 1.05
        case .pl, .pr: 0.14
        default: -0.14
        }
        let turned = SCNNode()
        turned.simdEulerAngles = [tilt, (isBehind ? .pi : 0) - 0.14 * center.x, 0]
        let seen = turned.simdConvertPosition(center, to: nil)
        let distance = 3.0 + 0.8 * max(high.x - low.x, high.y - low.y)
        return (SCNVector3(seen.x * 0.9, seen.y * 0.9, seen.z + distance), turned.eulerAngles)
    }
}

private extension NSColor {
    func scaled(by factor: CGFloat) -> NSColor {
        guard let color = usingColorSpace(.extendedSRGB) else { return self }
        return NSColor(
            colorSpace: .extendedSRGB,
            components: [color.redComponent * factor, color.greenComponent * factor, color.blueComponent * factor, color.alphaComponent],
            count: 4
        )
    }
}
