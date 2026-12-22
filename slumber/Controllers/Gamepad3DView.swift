import AppKit
import QuartzCore
import SceneKit
import SwiftUI

enum Gamepad3DCameraPreset: String, CaseIterable, Identifiable, Sendable {
    case autoFocus = "auto"
    case front = "front"
    case topShoulders = "top"
    case rearPaddles = "rear"
    case freeOrbit = "orbit"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .autoFocus: tr("Auto-Zoom", "Auto-Zoom")
        case .front: tr("Front", "Frontal")
        case .topShoulders: tr("Top", "Superior")
        case .rearPaddles: tr("Rear", "Trasera")
        case .freeOrbit: tr("360° Orbit", "Girar 360°")
        }
    }

    var systemImage: String {
        switch self {
        case .autoFocus: "scope"
        case .front: "gamecontroller.fill"
        case .topShoulders: "arrow.down.to.line"
        case .rearPaddles: "arrow.triangle.2.circlepath"
        case .freeOrbit: "rotate.3d"
        }
    }

    var next: Gamepad3DCameraPreset {
        switch self {
        case .autoFocus: .front
        case .front: .topShoulders
        case .topShoulders: .rearPaddles
        case .rearPaddles: .freeOrbit
        case .freeOrbit: .autoFocus
        }
    }
}

struct Gamepad3DSceneView: NSViewRepresentable {
    let snapshot: GamepadSnapshot
    let theme: SlumberTheme
    let cameraPreset: Gamepad3DCameraPreset
    var highlightedButton: MappableControllerButton? = nil
    /// To show its own 3D model, if there is one.
    let subject: Gamepad3DSubject?
    let onAutoFocusLabelChanged: (String?) -> Void

    func makeCoordinator() -> Gamepad3DCoordinator {
        Gamepad3DCoordinator(onAutoFocusLabelChanged: onAutoFocusLabelChanged)
    }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.isJitteringEnabled = false
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.cameraNode
        view.allowsCameraControl = (cameraPreset == .freeOrbit)

        context.coordinator.show(subject)
        context.coordinator.applyTheme(theme)
        context.coordinator.applyCameraPreset(cameraPreset, animated: false)
        context.coordinator.update(snapshot: snapshot, theme: theme)
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        let wantsFreeOrbit = (cameraPreset == .freeOrbit)
        if nsView.allowsCameraControl != wantsFreeOrbit {
            nsView.allowsCameraControl = wantsFreeOrbit
            if !wantsFreeOrbit {
                nsView.pointOfView = context.coordinator.cameraNode
            }
        }

        context.coordinator.onAutoFocusLabelChanged = onAutoFocusLabelChanged
        context.coordinator.showIfNeeded(subject)
        context.coordinator.applyThemeIfNeeded(theme)
        context.coordinator.applyCameraPresetIfNeeded(cameraPreset)
        context.coordinator.update(snapshot: snapshot, theme: theme, highlightedButton: highlightedButton)
    }
}

private struct CameraFocusPose: Equatable {
    let part: Gamepad3DPart
    let cameraPosition: SCNVector3
    let presetAngles: SCNVector3
    let label: String?

    static func == (lhs: CameraFocusPose, rhs: CameraFocusPose) -> Bool {
        lhs.label == rhs.label
            && abs(lhs.cameraPosition.x - rhs.cameraPosition.x) < 0.01
            && abs(lhs.cameraPosition.y - rhs.cameraPosition.y) < 0.01
            && abs(lhs.cameraPosition.z - rhs.cameraPosition.z) < 0.01
            && abs(lhs.presetAngles.x - rhs.presetAngles.x) < 0.01
            && abs(lhs.presetAngles.y - rhs.presetAngles.y) < 0.01
            && abs(lhs.presetAngles.z - rhs.presetAngles.z) < 0.01
    }
}

@MainActor
final class Gamepad3DCoordinator {
    let scene = SCNScene()
    let cameraNode = SCNNode()

    var onAutoFocusLabelChanged: (String?) -> Void

    private let floatNode = SCNNode()
    private let presetNode = SCNNode()
    private let rigNode = SCNNode()
    /// The controller drawn in code, for the ones without a model.
    private let builtInNode = SCNNode()
    private var modelRig: Gamepad3DModelRig?
    private var modelTask: Task<Void, Never>?
    private var subject: Gamepad3DSubject?

    private var appliedPalette: SlumberPalette?
    private var appliedPreset: Gamepad3DCameraPreset?
    private var currentAutoFocusPose: CameraFocusPose?
    private var resetFocusTask: Task<Void, Never>?
    private var reportedFocusLabel: String?
    /// What is on screen: the controller as it is now, plus the button chosen in the map.
    private var shownSnapshot = GamepadSnapshot()

    // PBR materials updated to match the active palette
    private let shellMaterial = SCNMaterial()
    private let backShellMaterial = SCNMaterial()
    private let accentTrimMaterial = SCNMaterial()
    private let idleButtonMaterial = SCNMaterial()
    private let stickWellMaterial = SCNMaterial()
    private let ledDotMaterial = SCNMaterial()

    // Animated nodes and base positions
    private var buttonNodes: [String: (node: SCNNode, basePos: SCNVector3, pressDelta: SCNVector3, material: SCNMaterial)] = [:]

    private let leftStickPivot = SCNNode()
    private let leftStickBasePos = SCNVector3(-1.02, 0.28, 0.22)
    private let leftFireRingMaterial = SCNMaterial()

    private let rightStickPivot = SCNNode()
    private let rightStickBasePos = SCNVector3(0.62, -0.22, 0.22)
    private let rightFireRingMaterial = SCNMaterial()

    private let dpadPivot = SCNNode()
    private var dpadArmMaterials: [String: SCNMaterial] = [:]

    private let leftTriggerPivot = SCNNode()
    private let leftTriggerMaterial = SCNMaterial()
    private let rightTriggerPivot = SCNNode()
    private let rightTriggerMaterial = SCNMaterial()

    private let rimLight = SCNLight()
    private let keyLight = SCNLight()
    private let fillLight = SCNLight()
    private let ambientLight = SCNLight()

    private var activeEmitColor = NSColor(srgbRed: 0.78, green: 0.76, blue: 0.64, alpha: 1)
    private var secondaryEmitColor = NSColor(srgbRed: 0.58, green: 0.59, blue: 0.48, alpha: 1)

    private static let neutralCameraPosition = SCNVector3(0, 0.04, 5.75)
    private static let neutralAngles = SCNVector3(-0.15, 0.0, 0.0)

    init(onAutoFocusLabelChanged: @escaping (String?) -> Void) {
        self.onAutoFocusLabelChanged = onAutoFocusLabelChanged
        setupMaterials()
        setupCameraAndLights()
        buildControllerGeometry()
        startSubtleFloatAnimation()
    }

    private func setupMaterials() {
        shellMaterial.lightingModel = .physicallyBased
        shellMaterial.roughness.contents = 0.38
        shellMaterial.metalness.contents = 0.14

        backShellMaterial.lightingModel = .physicallyBased
        backShellMaterial.roughness.contents = 0.58
        backShellMaterial.metalness.contents = 0.08

        accentTrimMaterial.lightingModel = .physicallyBased
        accentTrimMaterial.roughness.contents = 0.26
        accentTrimMaterial.metalness.contents = 0.48

        idleButtonMaterial.lightingModel = .physicallyBased
        idleButtonMaterial.roughness.contents = 0.28
        idleButtonMaterial.metalness.contents = 0.20

        stickWellMaterial.lightingModel = .physicallyBased
        stickWellMaterial.roughness.contents = 0.65
        stickWellMaterial.metalness.contents = 0.10
        stickWellMaterial.diffuse.contents = NSColor(srgbRed: 0.05, green: 0.06, blue: 0.09, alpha: 1)

        ledDotMaterial.lightingModel = .physicallyBased
        ledDotMaterial.roughness.contents = 0.2
    }

    private func setupCameraAndLights() {
        let camera = SCNCamera()
        camera.fieldOfView = 37
        camera.zNear = 0.1
        camera.zFar = 50
        cameraNode.camera = camera
        cameraNode.position = Self.neutralCameraPosition
        scene.rootNode.addChildNode(cameraNode)

        // Soft main studio light (upper-left)
        keyLight.type = .directional
        keyLight.color = NSColor(srgbRed: 1.0, green: 0.98, blue: 0.96, alpha: 1)
        let keyNode = SCNNode()
        keyNode.light = keyLight
        keyNode.eulerAngles = SCNVector3(-0.52, 0.42, 0)
        scene.rootNode.addChildNode(keyNode)

        // Rear rim light (active palette tint)
        rimLight.type = .omni
        let rimNode = SCNNode()
        rimNode.light = rimLight
        rimNode.position = SCNVector3(3.2, 2.3, -2.8)
        scene.rootNode.addChildNode(rimNode)

        // Lower-left fill light to define the grips
        fillLight.type = .omni
        fillLight.color = NSColor(srgbRed: 0.88, green: 0.92, blue: 1.0, alpha: 1)
        let fillNode = SCNNode()
        fillNode.light = fillLight
        fillNode.position = SCNVector3(-3.4, -2.1, 3.2)
        scene.rootNode.addChildNode(fillNode)

        // Balanced ambient light to keep the back easy to see when rotating
        ambientLight.type = .ambient
        ambientLight.color = NSColor(white: 0.88, alpha: 1)
        let ambientNode = SCNNode()
        ambientNode.light = ambientLight
        scene.rootNode.addChildNode(ambientNode)

        scene.rootNode.addChildNode(floatNode)
        floatNode.addChildNode(presetNode)
        presetNode.addChildNode(rigNode)
        rigNode.addChildNode(builtInNode)
        // Until it is known whether the controller has a model.
        builtInNode.isHidden = true
        applyLights()
    }

    /// A model comes in its real colors. With the light the built-in controller needs, white plastic would have no shape, so a model says how
    /// much it needs.
    private func applyLights() {
        let model = modelRig?.neededLight
        keyLight.intensity = model.map { 310 * $0 } ?? 1080
        rimLight.intensity = model.map { 300 * $0 } ?? 820
        fillLight.intensity = model.map { 45 * $0 } ?? 420
        ambientLight.intensity = model.map { 110 * $0 } ?? 310
    }

    // MARK: - Model of the Controller

    func showIfNeeded(_ newSubject: Gamepad3DSubject?) {
        guard subject != newSubject else { return }
        show(newSubject)
    }

    /// Shows the model of a controller, or the built-in one if there is none or it cannot be used. Until that is known, what was on
    /// screen stays.
    func show(_ newSubject: Gamepad3DSubject?) {
        subject = newSubject
        modelTask?.cancel()
        guard let newSubject else { return use(nil) }
        modelTask = Task { [weak self] in
            var model: ControllerModel?
            do {
                model = try await ControllerModelLibrary.shared.model(
                    for: newSubject.name, with: newSubject.extraButtons, color: newSubject.color
                )
            } catch {
                SlumberLog.write("Showing the built-in controller, without the 3D model of \(newSubject.name): \(error.localizedDescription)")
            }
            guard let self, !Task.isCancelled else { return }
            self.use(model.map(Gamepad3DModelRig.init))
        }
    }

    private func use(_ rig: Gamepad3DModelRig?) {
        modelRig?.node.removeFromParentNode()
        modelRig = rig
        builtInNode.isHidden = rig != nil
        if let rig { rigNode.addChildNode(rig.node) }
        applyLights()
        // A button may already be pressed, and it is somewhere else now.
        currentAutoFocusPose = nil
        draw(shownSnapshot)
    }

    // MARK: - Sculpted Seamless Controller Silhouette

    private func makeControllerSilhouettePath() -> NSBezierPath {
        let p = NSBezierPath()
        p.flatness = 0.015

        // Continuous, symmetrical ergonomic silhouette (8BitDo Ultimate 2 / Pro style)
        p.move(to: NSPoint(x: 0.0, y: 0.90))
        // Upper right shoulder
        p.curve(
            to: NSPoint(x: 1.30, y: 0.84),
            controlPoint1: NSPoint(x: 0.56, y: 0.92),
            controlPoint2: NSPoint(x: 1.00, y: 0.93)
        )
        // Right outer cheek toward the grip
        p.curve(
            to: NSPoint(x: 1.74, y: -0.08),
            controlPoint1: NSPoint(x: 1.62, y: 0.72),
            controlPoint2: NSPoint(x: 1.75, y: 0.36)
        )
        // Right outer grip down to the rounded bottom tip
        p.curve(
            to: NSPoint(x: 1.54, y: -1.26),
            controlPoint1: NSPoint(x: 1.80, y: -0.58),
            controlPoint2: NSPoint(x: 1.79, y: -1.08)
        )
        // Rounded bottom tip of the right grip
        p.curve(
            to: NSPoint(x: 1.00, y: -1.18),
            controlPoint1: NSPoint(x: 1.35, y: -1.39),
            controlPoint2: NSPoint(x: 1.11, y: -1.35)
        )
        // Inner face of the right grip rising toward the center bridge
        p.curve(
            to: NSPoint(x: 0.52, y: -0.70),
            controlPoint1: NSPoint(x: 0.85, y: -0.94),
            controlPoint2: NSPoint(x: 0.72, y: -0.72)
        )
        // Lower center bridge
        p.curve(
            to: NSPoint(x: -0.52, y: -0.70),
            controlPoint1: NSPoint(x: 0.18, y: -0.68),
            controlPoint2: NSPoint(x: -0.18, y: -0.68)
        )
        // Inner face of the left grip descending to the tip
        p.curve(
            to: NSPoint(x: -1.00, y: -1.18),
            controlPoint1: NSPoint(x: -0.72, y: -0.72),
            controlPoint2: NSPoint(x: -0.85, y: -0.94)
        )
        // Rounded bottom tip of the left grip
        p.curve(
            to: NSPoint(x: -1.54, y: -1.26),
            controlPoint1: NSPoint(x: -1.11, y: -1.35),
            controlPoint2: NSPoint(x: -1.35, y: -1.39)
        )
        // Left outer grip rising to the cheek
        p.curve(
            to: NSPoint(x: -1.74, y: -0.08),
            controlPoint1: NSPoint(x: -1.79, y: -1.08),
            controlPoint2: NSPoint(x: -1.80, y: -0.58)
        )
        // Left outer cheek toward the upper shoulder
        p.curve(
            to: NSPoint(x: -1.30, y: 0.84),
            controlPoint1: NSPoint(x: -1.75, y: 0.36),
            controlPoint2: NSPoint(x: -1.62, y: 0.72)
        )
        // Upper closure toward the center
        p.curve(
            to: NSPoint(x: 0.0, y: 0.90),
            controlPoint1: NSPoint(x: -1.00, y: 0.93),
            controlPoint2: NSPoint(x: -0.56, y: 0.92)
        )
        p.close()
        return p
    }

    private func buildControllerGeometry() {
        let silhouette = makeControllerSilhouettePath()

        // 1. One-piece sculpted front shell (no cuts or overlaps)
        let frontShell = SCNShape(path: silhouette, extrusionDepth: 0.28)
        frontShell.chamferRadius = 0.13
        frontShell.chamferMode = .both
        frontShell.materials = [shellMaterial]
        let frontShellNode = SCNNode(geometry: frontShell)
        frontShellNode.position = SCNVector3(0, 0, 0.06)
        builtInNode.addChildNode(frontShellNode)

        // Slightly deeper two-tone rear shell (ergonomic grip)
        let backShell = SCNShape(path: silhouette, extrusionDepth: 0.34)
        backShell.chamferRadius = 0.15
        backShell.chamferMode = .both
        backShell.materials = [backShellMaterial]
        let backShellNode = SCNNode(geometry: backShell)
        backShellNode.position = SCNVector3(0, -0.01, -0.14)
        backShellNode.scale = SCNVector3(0.985, 0.985, 1.0)
        builtInNode.addChildNode(backShellNode)

        // Metallic top detail / centered USB-C port
        let topStrip = SCNBox(width: 0.92, height: 0.06, length: 0.18, chamferRadius: 0.025)
        topStrip.materials = [accentTrimMaterial]
        let topStripNode = SCNNode(geometry: topStrip)
        topStripNode.position = SCNVector3(0, 0.91, -0.02)
        builtInNode.addChildNode(topStripNode)

        let usbPort = SCNBox(width: 0.22, height: 0.045, length: 0.08, chamferRadius: 0.02)
        usbPort.materials = [stickWellMaterial]
        let usbNode = SCNNode(geometry: usbPort)
        usbNode.position = SCNVector3(0, 0.93, -0.02)
        builtInNode.addChildNode(usbNode)

        // 3 profile micro-LEDs at the lower center (as on the 8BitDo Ultimate 2)
        for index in 0..<3 {
            let dot = SCNSphere(radius: 0.022)
            dot.materials = [index == 0 ? ledDotMaterial : stickWellMaterial]
            let dotNode = SCNNode(geometry: dot)
            dotNode.position = SCNVector3(0, -0.15 - CGFloat(index) * 0.085, 0.21)
            builtInNode.addChildNode(dotNode)
        }

        // 2. Asymmetrical sticks with dark wells and luminous Fire Rings
        buildThumbstick(
            pivot: leftStickPivot,
            position: leftStickBasePos,
            fireRingMaterial: leftFireRingMaterial
        )
        buildThumbstick(
            pivot: rightStickPivot,
            position: rightStickBasePos,
            fireRingMaterial: rightFireRingMaterial
        )

        // 3. Tilting D-pad
        buildDPad(at: SCNVector3(-0.62, -0.22, 0.22))

        // 4. Face buttons A / B / X / Y (clear diamond layout)
        addFaceButton(key: "Y", label: "Y", position: SCNVector3(1.02, 0.54, 0.23), radius: 0.135)
        addFaceButton(key: "A", label: "A", position: SCNVector3(1.02, 0.02, 0.23), radius: 0.135)
        addFaceButton(key: "X", label: "X", position: SCNVector3(0.76, 0.28, 0.23), radius: 0.135)
        addFaceButton(key: "B", label: "B", position: SCNVector3(1.28, 0.28, 0.23), radius: 0.135)

        // 5. Center cluster (View -, Home, Menu +, Square, Star, Profile)
        addFaceButton(key: "View", label: "-", position: SCNVector3(-0.42, 0.54, 0.22), radius: 0.088)
        addFaceButton(key: "Home", label: "⌂", position: SCNVector3(0.0, 0.54, 0.23), radius: 0.118)
        addFaceButton(key: "Menu", label: "+", position: SCNVector3(0.42, 0.54, 0.22), radius: 0.088)
        addFaceButton(key: "Square", label: "■", position: SCNVector3(-0.26, 0.26, 0.22), radius: 0.078)
        addFaceButton(key: "Star", label: "★", position: SCNVector3(0.26, 0.26, 0.22), radius: 0.078)
        addPillButton(
            key: "Profile",
            size: SCNVector3(0.20, 0.075, 0.07),
            position: SCNVector3(0.0, 0.03, 0.22),
            pressDelta: SCNVector3(0, 0, -0.04)
        )

        // 6. Top buttons: LB, RB, and extra L4, R4 micro-bumpers
        addPillButton(
            key: "LB",
            size: SCNVector3(0.66, 0.13, 0.26),
            position: SCNVector3(-1.12, 0.94, 0.02),
            pressDelta: SCNVector3(0, -0.055, 0),
            eulerAngles: SCNVector3(0, 0, 0.12)
        )
        addPillButton(
            key: "RB",
            size: SCNVector3(0.66, 0.13, 0.26),
            position: SCNVector3(1.12, 0.94, 0.02),
            pressDelta: SCNVector3(0, -0.055, 0),
            eulerAngles: SCNVector3(0, 0, -0.12)
        )
        addPillButton(
            key: "L4",
            size: SCNVector3(0.30, 0.11, 0.22),
            position: SCNVector3(-0.56, 0.96, -0.04),
            pressDelta: SCNVector3(0, -0.045, 0),
            eulerAngles: SCNVector3(0, 0, 0.04)
        )
        addPillButton(
            key: "R4",
            size: SCNVector3(0.30, 0.11, 0.22),
            position: SCNVector3(0.56, 0.96, -0.04),
            pressDelta: SCNVector3(0, -0.045, 0),
            eulerAngles: SCNVector3(0, 0, -0.04)
        )

        // 7. LT / RT analog triggers pivoting on the upper rear face
        buildTrigger(pivot: leftTriggerPivot, material: leftTriggerMaterial, x: -1.12)
        buildTrigger(pivot: rightTriggerPivot, material: rightTriggerMaterial, x: 1.12)

        // 8. Rear paddles PL / PR integrated into the back of the grips
        addPillButton(
            key: "PL",
            size: SCNVector3(0.28, 0.62, 0.10),
            position: SCNVector3(-1.02, -0.44, -0.34),
            pressDelta: SCNVector3(0, 0, 0.06),
            eulerAngles: SCNVector3(0, 0, -0.18)
        )
        addPillButton(
            key: "PR",
            size: SCNVector3(0.28, 0.62, 0.10),
            position: SCNVector3(1.02, -0.44, -0.34),
            pressDelta: SCNVector3(0, 0, 0.06),
            eulerAngles: SCNVector3(0, 0, 0.18)
        )
    }

    private func buildThumbstick(
        pivot: SCNNode,
        position: SCNVector3,
        fireRingMaterial: SCNMaterial
    ) {
        fireRingMaterial.lightingModel = .physicallyBased
        fireRingMaterial.roughness.contents = 0.22

        // Dark well under the stick for added depth
        let well = SCNCylinder(radius: 0.26, height: 0.04)
        well.materials = [stickWellMaterial]
        let wellNode = SCNNode(geometry: well)
        wellNode.position = SCNVector3(position.x, position.y, position.z - 0.01)
        wellNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        builtInNode.addChildNode(wellNode)

        // Luminous Fire Ring around the edge
        let ring = SCNTorus(ringRadius: 0.265, pipeRadius: 0.024)
        ring.materials = [fireRingMaterial]
        let ringNode = SCNNode(geometry: ring)
        ringNode.position = SCNVector3(position.x, position.y, position.z + 0.005)
        ringNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        builtInNode.addChildNode(ringNode)

        pivot.position = position
        builtInNode.addChildNode(pivot)

        let stem = SCNCylinder(radius: 0.088, height: 0.20)
        stem.materials = [backShellMaterial]
        let stemNode = SCNNode(geometry: stem)
        stemNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        stemNode.position = SCNVector3(0, 0, 0.07)
        pivot.addChildNode(stemNode)

        let cap = SCNCylinder(radius: 0.215, height: 0.065)
        cap.materials = [idleButtonMaterial]
        let capNode = SCNNode(geometry: cap)
        capNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        capNode.position = SCNVector3(0, 0, 0.18)
        pivot.addChildNode(capNode)

        let lip = SCNTorus(ringRadius: 0.195, pipeRadius: 0.024)
        lip.materials = [accentTrimMaterial]
        let lipNode = SCNNode(geometry: lip)
        lipNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        lipNode.position = SCNVector3(0, 0, 0.215)
        pivot.addChildNode(lipNode)
    }

    private func buildDPad(at position: SCNVector3) {
        let basePlate = SCNCylinder(radius: 0.29, height: 0.03)
        basePlate.materials = [stickWellMaterial]
        let basePlateNode = SCNNode(geometry: basePlate)
        basePlateNode.position = SCNVector3(position.x, position.y, position.z - 0.01)
        basePlateNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        builtInNode.addChildNode(basePlateNode)

        dpadPivot.position = position
        builtInNode.addChildNode(dpadPivot)

        let centerHub = SCNCylinder(radius: 0.115, height: 0.09)
        centerHub.materials = [idleButtonMaterial]
        let centerNode = SCNNode(geometry: centerHub)
        centerNode.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)
        centerNode.position = SCNVector3(0, 0, 0.025)
        dpadPivot.addChildNode(centerNode)

        let arms: [(String, SCNVector3, SCNVector3)] = [
            ("up", SCNVector3(0.165, 0.21, 0.095), SCNVector3(0, 0.16, 0.03)),
            ("down", SCNVector3(0.165, 0.21, 0.095), SCNVector3(0, -0.16, 0.03)),
            ("left", SCNVector3(0.21, 0.165, 0.095), SCNVector3(-0.16, 0, 0.03)),
            ("right", SCNVector3(0.21, 0.165, 0.095), SCNVector3(0.16, 0, 0.03)),
        ]

        for (key, size, pos) in arms {
            let mat = makeButtonMaterial()
            let box = SCNBox(width: size.x, height: size.y, length: size.z, chamferRadius: 0.028)
            box.materials = [mat]
            let node = SCNNode(geometry: box)
            node.position = pos
            dpadPivot.addChildNode(node)
            dpadArmMaterials[key] = mat
        }
    }

    private func buildTrigger(pivot: SCNNode, material: SCNMaterial, x: CGFloat) {
        material.lightingModel = .physicallyBased
        material.roughness.contents = 0.34
        material.metalness.contents = 0.22

        pivot.position = SCNVector3(x, 0.80, -0.26)
        builtInNode.addChildNode(pivot)

        let blade = SCNBox(width: 0.54, height: 0.38, length: 0.16, chamferRadius: 0.065)
        blade.materials = [material]
        let bladeNode = SCNNode(geometry: blade)
        bladeNode.position = SCNVector3(0, -0.15, -0.10)
        bladeNode.eulerAngles = SCNVector3(-0.34, 0, 0)
        pivot.addChildNode(bladeNode)
    }

    private func addFaceButton(key: String, label: String, position: SCNVector3, radius: CGFloat) {
        let mat = makeButtonMaterial()
        let cyl = SCNCylinder(radius: radius, height: 0.10)
        cyl.materials = [mat]
        let node = SCNNode(geometry: cyl)
        node.position = position
        node.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0)

        let textGeo = SCNText(string: label, extrusionDepth: 0.01)
        textGeo.font = NSFont.systemFont(ofSize: radius * 0.92, weight: .bold)
        textGeo.flatness = 0.08
        let textMat = SCNMaterial()
        textMat.diffuse.contents = NSColor.white.withAlphaComponent(0.95)
        textMat.emission.contents = NSColor.white.withAlphaComponent(0.4)
        textGeo.materials = [textMat]

        let textNode = SCNNode(geometry: textGeo)
        let (minB, maxB) = textGeo.boundingBox
        let w = maxB.x - minB.x
        let h = maxB.y - minB.y
        textNode.position = SCNVector3(-w / 2 - minB.x, 0.056, h / 2 + minB.y)
        textNode.eulerAngles = SCNVector3(-CGFloat.pi / 2, 0, 0)
        node.addChildNode(textNode)

        builtInNode.addChildNode(node)
        buttonNodes[key] = (node: node, basePos: position, pressDelta: SCNVector3(0, 0, -0.05), material: mat)
    }

    private func addPillButton(
        key: String,
        size: SCNVector3,
        position: SCNVector3,
        pressDelta: SCNVector3,
        eulerAngles: SCNVector3 = SCNVector3Zero
    ) {
        let mat = makeButtonMaterial()
        let box = SCNBox(width: size.x, height: size.y, length: size.z, chamferRadius: min(size.x, size.y) * 0.36)
        box.materials = [mat]
        let node = SCNNode(geometry: box)
        node.position = position
        node.eulerAngles = eulerAngles
        builtInNode.addChildNode(node)
        buttonNodes[key] = (node: node, basePos: position, pressDelta: pressDelta, material: mat)
    }

    private func makeButtonMaterial() -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.roughness.contents = 0.28
        mat.metalness.contents = 0.20
        return mat
    }

    private func startSubtleFloatAnimation() {
        let up = SCNAction.moveBy(x: 0, y: 0.035, z: 0, duration: 2.1)
        up.timingMode = .easeInEaseOut
        let down = SCNAction.moveBy(x: 0, y: -0.035, z: 0, duration: 2.1)
        down.timingMode = .easeInEaseOut
        floatNode.runAction(.repeatForever(.sequence([up, down])))
    }

    // MARK: - Live Theme, Camera & Auto-Zoom Focus

    func applyThemeIfNeeded(_ theme: SlumberTheme) {
        guard appliedPalette != theme.palette else { return }
        applyTheme(theme)
    }

    func applyTheme(_ theme: SlumberTheme) {
        appliedPalette = theme.palette

        switch theme.palette {
        case .carbonSalvia, .carbonPatchwork:
            shellMaterial.diffuse.contents = NSColor(srgbRed: 0.18, green: 0.24, blue: 0.28, alpha: 1)
            backShellMaterial.diffuse.contents = NSColor(srgbRed: 0.11, green: 0.15, blue: 0.18, alpha: 1)
            accentTrimMaterial.diffuse.contents = NSColor(srgbRed: 0.62, green: 0.64, blue: 0.52, alpha: 1)
            idleButtonMaterial.diffuse.contents = NSColor(srgbRed: 0.26, green: 0.32, blue: 0.31, alpha: 1)
            activeEmitColor = NSColor(srgbRed: 0.784, green: 0.757, blue: 0.635, alpha: 1) // #C8C1A2
            secondaryEmitColor = NSColor(srgbRed: 0.584, green: 0.592, blue: 0.482, alpha: 1) // #95977B
            rimLight.color = NSColor(srgbRed: 0.784, green: 0.757, blue: 0.635, alpha: 1)

        case .indigoSol:
            shellMaterial.diffuse.contents = NSColor(srgbRed: 0.19, green: 0.15, blue: 0.42, alpha: 1)
            backShellMaterial.diffuse.contents = NSColor(srgbRed: 0.11, green: 0.07, blue: 0.26, alpha: 1)
            accentTrimMaterial.diffuse.contents = NSColor(srgbRed: 0.85, green: 0.08, blue: 0.52, alpha: 1) // #D1087D
            idleButtonMaterial.diffuse.contents = NSColor(srgbRed: 0.29, green: 0.17, blue: 0.52, alpha: 1)
            activeEmitColor = NSColor(srgbRed: 0.996, green: 0.965, blue: 0.596, alpha: 1) // #FEF698
            secondaryEmitColor = NSColor(srgbRed: 0.988, green: 0.624, blue: 0.227, alpha: 1) // #FC9F3A
            rimLight.color = NSColor(srgbRed: 0.85, green: 0.08, blue: 0.52, alpha: 1)

        case .clusterLabs:
            shellMaterial.diffuse.contents = NSColor(srgbRed: 0.92, green: 0.92, blue: 0.90, alpha: 1) // matte porcelain
            backShellMaterial.diffuse.contents = NSColor(srgbRed: 0.80, green: 0.81, blue: 0.84, alpha: 1)
            accentTrimMaterial.diffuse.contents = NSColor(srgbRed: 0.16, green: 0.32, blue: 1.0, alpha: 1) // #2952FF
            idleButtonMaterial.diffuse.contents = NSColor(srgbRed: 0.86, green: 0.88, blue: 0.94, alpha: 1)
            activeEmitColor = NSColor(srgbRed: 0.16, green: 0.32, blue: 1.0, alpha: 1)
            secondaryEmitColor = NSColor(srgbRed: 0.23, green: 0.39, blue: 0.96, alpha: 1)
            rimLight.color = NSColor(srgbRed: 0.23, green: 0.39, blue: 0.96, alpha: 1)

        case .oceanicGlass:
            shellMaterial.diffuse.contents = NSColor(srgbRed: 0.16, green: 0.34, blue: 0.62, alpha: 1)
            backShellMaterial.diffuse.contents = NSColor(srgbRed: 0.10, green: 0.22, blue: 0.44, alpha: 1)
            accentTrimMaterial.diffuse.contents = NSColor(srgbRed: 0.72, green: 0.85, blue: 1.0, alpha: 1)
            idleButtonMaterial.diffuse.contents = NSColor(srgbRed: 0.21, green: 0.42, blue: 0.72, alpha: 1)
            activeEmitColor = NSColor(srgbRed: 0.92, green: 0.96, blue: 1.0, alpha: 1)
            secondaryEmitColor = NSColor(srgbRed: 0.58, green: 0.77, blue: 0.99, alpha: 1)
            rimLight.color = NSColor(srgbRed: 0.85, green: 0.93, blue: 1.0, alpha: 1)

        case .macosGraphite:
            shellMaterial.diffuse.contents = NSColor(srgbRed: 0.15, green: 0.15, blue: 0.16, alpha: 1)
            backShellMaterial.diffuse.contents = NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1)
            accentTrimMaterial.diffuse.contents = NSColor(srgbRed: 0.96, green: 0.69, blue: 0.25, alpha: 1) // #F5B041
            idleButtonMaterial.diffuse.contents = NSColor(srgbRed: 0.22, green: 0.22, blue: 0.24, alpha: 1)
            activeEmitColor = NSColor(srgbRed: 0.96, green: 0.69, blue: 0.25, alpha: 1)
            secondaryEmitColor = NSColor(srgbRed: 0.96, green: 0.96, blue: 0.96, alpha: 1)
            rimLight.color = NSColor(srgbRed: 0.96, green: 0.69, blue: 0.25, alpha: 1)
        }

        ledDotMaterial.diffuse.contents = activeEmitColor
        ledDotMaterial.emission.contents = activeEmitColor.withAlphaComponent(0.9)

        for entry in buttonNodes.values {
            entry.material.diffuse.contents = idleButtonMaterial.diffuse.contents
        }
        for mat in dpadArmMaterials.values {
            mat.diffuse.contents = idleButtonMaterial.diffuse.contents
        }
        leftTriggerMaterial.diffuse.contents = idleButtonMaterial.diffuse.contents
        rightTriggerMaterial.diffuse.contents = idleButtonMaterial.diffuse.contents
        leftFireRingMaterial.diffuse.contents = secondaryEmitColor
        rightFireRingMaterial.diffuse.contents = secondaryEmitColor
    }

    func applyCameraPresetIfNeeded(_ preset: Gamepad3DCameraPreset) {
        guard appliedPreset != preset else { return }
        applyCameraPreset(preset, animated: true)
    }

    func applyCameraPreset(_ preset: Gamepad3DCameraPreset, animated: Bool) {
        appliedPreset = preset
        resetFocusTask?.cancel()
        resetFocusTask = nil
        currentAutoFocusPose = nil
        reportFocusLabel(nil)

        let targetAngles: SCNVector3 = switch preset {
        case .autoFocus, .front, .freeOrbit:
            Self.neutralAngles
        case .topShoulders:
            SCNVector3(0.92, 0.0, 0.0)
        case .rearPaddles:
            SCNVector3(0.14, CGFloat.pi, 0.0)
        }

        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.45 : 0.0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        presetNode.eulerAngles = targetAngles
        cameraNode.position = Self.neutralCameraPosition
        SCNTransaction.commit()
    }

    func update(snapshot: GamepadSnapshot, theme: SlumberTheme, highlightedButton: MappableControllerButton? = nil) {
        shownSnapshot = Self.applyingHighlight(highlightedButton, to: snapshot)
        draw(shownSnapshot)
    }

    private func draw(_ visualSnapshot: GamepadSnapshot) {
        // 1. Auto-zoom and dynamic focus without issuing commands when pressing any button or selecting it on the map
        if appliedPreset == .autoFocus {
            updateAutoFocusCamera(for: visualSnapshot)
        }

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.07

        // Subtle physical controller tilt from the sticks in front/auto view
        if appliedPreset == .front || appliedPreset == .autoFocus {
            let tiltX = -CGFloat(visualSnapshot.leftY + visualSnapshot.rightY) * 0.04
            let tiltY = CGFloat(visualSnapshot.leftX + visualSnapshot.rightX) * 0.055
            rigNode.eulerAngles = SCNVector3(tiltX, tiltY, 0)
        } else {
            rigNode.eulerAngles = SCNVector3Zero
        }

        if let modelRig {
            modelRig.update(visualSnapshot, glow: modelGlowColor)
        } else {
            drawBuiltIn(visualSnapshot)
        }
        SCNTransaction.commit()
    }

    /// The color of the theme, strong enough to be told apart from white plastic: some themes have an almost white one.
    private var modelGlowColor: NSColor {
        guard let color = activeEmitColor.usingColorSpace(.sRGB) else { return activeEmitColor }
        return NSColor(hue: color.hueComponent, saturation: max(0.72, color.saturationComponent), brightness: 1, alpha: 1)
    }

    private func drawBuiltIn(_ visualSnapshot: GamepadSnapshot) {
        // 3D sticks + Fire Rings
        updateStick(
            pivot: leftStickPivot,
            basePos: leftStickBasePos,
            x: visualSnapshot.leftX,
            y: visualSnapshot.leftY,
            clicked: visualSnapshot.leftStickClick,
            fireRingMaterial: leftFireRingMaterial
        )
        updateStick(
            pivot: rightStickPivot,
            basePos: rightStickBasePos,
            x: visualSnapshot.rightX,
            y: visualSnapshot.rightY,
            clicked: visualSnapshot.rightStickClick,
            fireRingMaterial: rightFireRingMaterial
        )

        // Tilting D-pad + directional lighting
        let dpadPitch = (visualSnapshot.dpadUp ? -0.18 : 0.0) + (visualSnapshot.dpadDown ? 0.18 : 0.0)
        let dpadYaw = (visualSnapshot.dpadLeft ? -0.18 : 0.0) + (visualSnapshot.dpadRight ? 0.18 : 0.0)
        dpadPivot.eulerAngles = SCNVector3(dpadPitch, dpadYaw, 0)
        setEmission(dpadArmMaterials["up"], active: visualSnapshot.dpadUp)
        setEmission(dpadArmMaterials["down"], active: visualSnapshot.dpadDown)
        setEmission(dpadArmMaterials["left"], active: visualSnapshot.dpadLeft)
        setEmission(dpadArmMaterials["right"], active: visualSnapshot.dpadRight)

        // Face, system, shoulder, and rear paddle buttons
        updateButton("A", active: visualSnapshot.buttonA)
        updateButton("B", active: visualSnapshot.buttonB)
        updateButton("X", active: visualSnapshot.buttonX)
        updateButton("Y", active: visualSnapshot.buttonY)
        updateButton("View", active: visualSnapshot.buttonOptions)
        updateButton("Home", active: visualSnapshot.buttonHome)
        updateButton("Menu", active: visualSnapshot.buttonMenu)
        updateButton("Square", active: visualSnapshot.buttonShare)
        updateButton("Profile", active: visualSnapshot.buttonProfile)
        updateButton("LB", active: visualSnapshot.leftShoulder)
        updateButton("RB", active: visualSnapshot.rightShoulder)
        updateButton("L4", active: visualSnapshot.buttonL4)
        updateButton("R4", active: visualSnapshot.buttonR4)
        updateButton("PL", active: visualSnapshot.buttonPL)
        updateButton("PR", active: visualSnapshot.buttonPR)

        // LT / RT analog triggers
        leftTriggerPivot.eulerAngles = SCNVector3(CGFloat(visualSnapshot.leftTrigger) * 0.44, 0, 0)
        leftTriggerMaterial.emission.contents = activeEmitColor.withAlphaComponent(CGFloat(visualSnapshot.leftTrigger) * 0.95)
        rightTriggerPivot.eulerAngles = SCNVector3(CGFloat(visualSnapshot.rightTrigger) * 0.44, 0, 0)
        rightTriggerMaterial.emission.contents = activeEmitColor.withAlphaComponent(CGFloat(visualSnapshot.rightTrigger) * 0.95)
    }

    private static func applyingHighlight(_ button: MappableControllerButton?, to base: GamepadSnapshot) -> GamepadSnapshot {
        guard let button else { return base }
        var s = base
        switch button {
        case .lb: s.leftShoulder = true
        case .lt: s.leftTrigger = max(s.leftTrigger, 0.92)
        case .l4: s.buttonL4 = true
        case .rb: s.rightShoulder = true
        case .rt: s.rightTrigger = max(s.rightTrigger, 0.92)
        case .r4: s.buttonR4 = true
        case .l3: s.leftStickClick = true
        case .r3: s.rightStickClick = true
        case .pl: s.buttonPL = true
        case .pr: s.buttonPR = true
        case .view: s.buttonOptions = true
        case .home: s.buttonHome = true
        case .menu: s.buttonMenu = true
        case .square: s.buttonShare = true
        case .y: s.buttonY = true
        case .x: s.buttonX = true
        case .b: s.buttonB = true
        case .a: s.buttonA = true
        }
        return s
    }

    private func updateAutoFocusCamera(for snapshot: GamepadSnapshot) {
        if let target = focusPose(for: snapshot) {
            resetFocusTask?.cancel()
            resetFocusTask = nil
            if currentAutoFocusPose != target {
                currentAutoFocusPose = target
                reportFocusLabel(target.label)
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.28
                SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeOut)
                cameraNode.position = target.cameraPosition
                presetNode.eulerAngles = target.presetAngles
                SCNTransaction.commit()
            }
        } else if currentAutoFocusPose != nil && resetFocusTask == nil {
            resetFocusTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(950))
                guard let self, !Task.isCancelled, self.appliedPreset == .autoFocus else { return }
                self.currentAutoFocusPose = nil
                self.resetFocusTask = nil
                self.reportFocusLabel(nil)
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.52
                SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                self.cameraNode.position = Self.neutralCameraPosition
                self.presetNode.eulerAngles = Self.neutralAngles
                SCNTransaction.commit()
            }
        }
    }

    private func reportFocusLabel(_ label: String?) {
        guard reportedFocusLabel != label else { return }
        reportedFocusLabel = label
        let callback = onAutoFocusLabelChanged
        Task { @MainActor in
            callback(label)
        }
    }

    /// `resolveFocusPose` knows where the buttons of the built-in controller are. A model gives the place of its own.
    private func focusPose(for snapshot: GamepadSnapshot) -> CameraFocusPose? {
        let pose = resolveFocusPose(for: snapshot)
        guard let pose, let modelRig else { return pose }
        let place = modelRig.closeUp(of: pose.part) ?? (Self.neutralCameraPosition, Self.neutralAngles)
        return CameraFocusPose(part: pose.part, cameraPosition: place.camera, presetAngles: place.angles, label: pose.label)
    }

    /// The built-in controller has the Xbox letters drawn on it. A model has its own, so its buttons are called like in the rest of Slumber.
    private func faceLabel(_ button: ControllerButton, _ letter: String) -> String {
        let name = modelRig == nil ? letter : buttonName(button)
        return tr("Button \(name)", "Botón \(name)")
    }

    private func resolveFocusPose(for s: GamepadSnapshot) -> CameraFocusPose? {
        // Rear paddles -> automatically rotate to the back with a slight zoom
        if s.buttonPL {
            return CameraFocusPose(
                part: .pl,
                cameraPosition: SCNVector3(0.45, -0.20, 4.45),
                presetAngles: SCNVector3(0.14, CGFloat.pi - 0.14, 0),
                label: tr("Rear Paddle PL", "Palanca trasera PL")
            )
        }
        if s.buttonPR {
            return CameraFocusPose(
                part: .pr,
                cameraPosition: SCNVector3(-0.45, -0.20, 4.45),
                presetAngles: SCNVector3(0.14, CGFloat.pi + 0.14, 0),
                label: tr("Rear Paddle PR", "Palanca trasera PR")
            )
        }

        // Top buttons and triggers -> tilt forward and focus on the top edge
        if s.buttonL4 {
            return CameraFocusPose(
                part: .l4,
                cameraPosition: SCNVector3(-0.34, 0.38, 4.35),
                presetAngles: SCNVector3(0.84, 0.12, 0),
                label: tr("Top Bumper L4", "Botón superior L4")
            )
        }
        if s.buttonR4 {
            return CameraFocusPose(
                part: .r4,
                cameraPosition: SCNVector3(0.34, 0.38, 4.35),
                presetAngles: SCNVector3(0.84, -0.12, 0),
                label: tr("Top Bumper R4", "Botón superior R4")
            )
        }
        if s.leftShoulder {
            return CameraFocusPose(
                part: .lb,
                cameraPosition: SCNVector3(-0.62, 0.38, 4.35),
                presetAngles: SCNVector3(0.80, 0.18, 0),
                label: tr("Button \(buttonName(.lb))", "Botón \(buttonName(.lb))")
            )
        }
        if s.rightShoulder {
            return CameraFocusPose(
                part: .rb,
                cameraPosition: SCNVector3(0.62, 0.38, 4.35),
                presetAngles: SCNVector3(0.80, -0.18, 0),
                label: tr("Button \(buttonName(.rb))", "Botón \(buttonName(.rb))")
            )
        }
        if s.leftTrigger > 0.14 {
            return CameraFocusPose(
                part: .lt,
                cameraPosition: SCNVector3(-0.62, 0.34, 4.45),
                presetAngles: SCNVector3(1.05, 0.22, 0),
                label: tr("Trigger \(buttonName(.lt)) (\(Int(s.leftTrigger * 100))%)", "Gatillo \(buttonName(.lt)) (\(Int(s.leftTrigger * 100))%)")
            )
        }
        if s.rightTrigger > 0.14 {
            return CameraFocusPose(
                part: .rt,
                cameraPosition: SCNVector3(0.62, 0.34, 4.45),
                presetAngles: SCNVector3(1.05, -0.22, 0),
                label: tr("Trigger \(buttonName(.rt)) (\(Int(s.rightTrigger * 100))%)", "Gatillo \(buttonName(.rt)) (\(Int(s.rightTrigger * 100))%)")
            )
        }

        // Face buttons A / B / X / Y -> gentle zoom toward the right side
        if s.buttonY {
            return CameraFocusPose(
                part: .y,
                cameraPosition: SCNVector3(0.62, 0.32, 4.30),
                presetAngles: SCNVector3(-0.14, -0.18, 0),
                label: faceLabel(.y, "Y")
            )
        }
        if s.buttonB {
            return CameraFocusPose(
                part: .b,
                cameraPosition: SCNVector3(0.76, 0.18, 4.30),
                presetAngles: SCNVector3(-0.14, -0.22, 0),
                label: faceLabel(.b, "B")
            )
        }
        if s.buttonA {
            return CameraFocusPose(
                part: .a,
                cameraPosition: SCNVector3(0.62, 0.02, 4.30),
                presetAngles: SCNVector3(-0.12, -0.18, 0),
                label: faceLabel(.a, "A")
            )
        }
        if s.buttonX {
            return CameraFocusPose(
                part: .x,
                cameraPosition: SCNVector3(0.46, 0.18, 4.30),
                presetAngles: SCNVector3(-0.14, -0.14, 0),
                label: faceLabel(.x, "X")
            )
        }

        // Center cluster
        if s.buttonHome {
            return CameraFocusPose(
                part: .home,
                cameraPosition: SCNVector3(0.0, 0.34, 4.25),
                presetAngles: SCNVector3(-0.14, 0.0, 0),
                label: modelRig == nil ? tr("Home Button", "Botón Home") : faceLabel(.home, "Home")
            )
        }
        if s.buttonOptions {
            return CameraFocusPose(
                part: .view,
                cameraPosition: SCNVector3(-0.26, 0.34, 4.25),
                presetAngles: SCNVector3(-0.14, 0.08, 0),
                label: tr("\(buttonName(.view)) Button", "Botón \(buttonName(.view))")
            )
        }
        if s.buttonMenu {
            return CameraFocusPose(
                part: .menu,
                cameraPosition: SCNVector3(0.26, 0.34, 4.25),
                presetAngles: SCNVector3(-0.14, -0.08, 0),
                label: tr("\(buttonName(.menu)) Button", "Botón \(buttonName(.menu))")
            )
        }
        if s.buttonShare {
            return CameraFocusPose(
                part: .square,
                cameraPosition: SCNVector3(-0.18, 0.18, 4.25),
                presetAngles: SCNVector3(-0.14, 0.06, 0),
                label: tr("Square Button", "Botón Square")
            )
        }
        if s.buttonProfile {
            return CameraFocusPose(
                part: .profile,
                cameraPosition: SCNVector3(0.0, 0.04, 4.25),
                presetAngles: SCNVector3(-0.12, 0.0, 0),
                label: tr("Profile Button", "Botón Profile")
            )
        }

        // Only some models have it, so there is nowhere to go in the built-in controller
        if s.buttonTouchpad {
            return CameraFocusPose(
                part: .touchpad,
                cameraPosition: Self.neutralCameraPosition,
                presetAngles: Self.neutralAngles,
                label: tr("Touchpad", "Panel táctil")
            )
        }

        // D-pad
        if s.dpadUp || s.dpadDown || s.dpadLeft || s.dpadRight {
            let dir = s.dpadUp ? "↑" : (s.dpadDown ? "↓" : (s.dpadLeft ? "←" : "→"))
            return CameraFocusPose(
                part: s.dpadUp ? .dpadUp : (s.dpadDown ? .dpadDown : (s.dpadLeft ? .dpadLeft : .dpadRight)),
                cameraPosition: SCNVector3(-0.42, -0.14, 4.40),
                presetAngles: SCNVector3(-0.10, 0.14, 0),
                label: tr("D-Pad \(dir)", "Cruceta \(dir)")
            )
        }

        // Analog sticks / LSB & RSB clicks
        if s.leftStickClick || hypot(s.leftX, s.leftY) > 0.32 {
            return CameraFocusPose(
                part: .l3,
                cameraPosition: SCNVector3(-0.62, 0.20, 4.45),
                presetAngles: SCNVector3(-0.14, 0.18, 0),
                label: s.leftStickClick ? tr("Left Stick Click (LSB)", "Click Stick Izq. (LSB)") : tr("Left Stick", "Stick Izquierdo")
            )
        }
        if s.rightStickClick || hypot(s.rightX, s.rightY) > 0.32 {
            return CameraFocusPose(
                part: .r3,
                cameraPosition: SCNVector3(0.42, -0.14, 4.45),
                presetAngles: SCNVector3(-0.10, -0.14, 0),
                label: s.rightStickClick ? tr("Right Stick Click (RSB)", "Click Stick Der. (RSB)") : tr("Right Stick", "Stick Derecho")
            )
        }

        return nil
    }

    private func updateStick(
        pivot: SCNNode,
        basePos: SCNVector3,
        x: Float,
        y: Float,
        clicked: Bool,
        fireRingMaterial: SCNMaterial
    ) {
        pivot.eulerAngles = SCNVector3(CGFloat(-y) * 0.44, CGFloat(x) * 0.44, 0)
        pivot.position = SCNVector3(basePos.x, basePos.y, basePos.z + (clicked ? -0.045 : 0))

        let mag = min(1.0, hypot(CGFloat(x), CGFloat(y)))
        let glowStrength = clicked ? 1.0 : max(0.22, mag * 0.95)
        fireRingMaterial.emission.contents = (clicked ? activeEmitColor : secondaryEmitColor)
            .withAlphaComponent(glowStrength)
    }

    private func updateButton(_ key: String, active: Bool) {
        guard let entry = buttonNodes[key] else { return }
        entry.node.position = active
            ? SCNVector3(
                entry.basePos.x + entry.pressDelta.x,
                entry.basePos.y + entry.pressDelta.y,
                entry.basePos.z + entry.pressDelta.z
            )
            : entry.basePos
        setEmission(entry.material, active: active)
    }

    private func setEmission(_ material: SCNMaterial?, active: Bool) {
        guard let material else { return }
        material.emission.contents = active ? activeEmitColor : NSColor.black
    }
}
