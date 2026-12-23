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

/// The 3D controller of a screen, moving with the one in use. It reads the state of the controller on its own, so a stick does not redraw the
/// whole screen, and it starts once the screen is in place, because creating it takes several frames.
struct Gamepad3DLiveView: View {
    let manager: GamepadManager
    let theme: SlumberTheme
    let cameraPreset: Gamepad3DCameraPreset
    var highlightedButton: MappableControllerButton? = nil
    let subject: Gamepad3DSubject
    let onAutoFocusLabelChanged: (String?) -> Void

    @State private var isScreenInPlace = false

    var body: some View {
        ZStack {
            Color.clear
            if isScreenInPlace {
                Gamepad3DSceneView(
                    snapshot: manager.state,
                    theme: theme,
                    cameraPreset: cameraPreset,
                    highlightedButton: highlightedButton,
                    subject: subject,
                    onAutoFocusLabelChanged: onAutoFocusLabelChanged
                )
            }
        }
        .task {
            guard (try? await Task.sleep(for: .slumberScreenTransition)) != nil else { return }
            isScreenInPlace = true
        }
    }
}

struct Gamepad3DSceneView: NSViewRepresentable {
    let snapshot: GamepadSnapshot
    let theme: SlumberTheme
    let cameraPreset: Gamepad3DCameraPreset
    var highlightedButton: MappableControllerButton? = nil
    /// Whose 3D model to show.
    let subject: Gamepad3DSubject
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

    private let rimLight = SCNLight()
    private let keyLight = SCNLight()
    private let fillLight = SCNLight()
    private let ambientLight = SCNLight()

    private var activeEmitColor = NSColor(srgbRed: 0.78, green: 0.76, blue: 0.64, alpha: 1)

    private static let neutralCameraPosition = SCNVector3(0, 0.04, 5.75)
    private static let neutralAngles = SCNVector3(-0.15, 0.0, 0.0)

    init(onAutoFocusLabelChanged: @escaping (String?) -> Void) {
        self.onAutoFocusLabelChanged = onAutoFocusLabelChanged
        setupCameraAndLights()
        startSubtleFloatAnimation()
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
        applyLights()
    }

    /// A model comes in its real colors, and says how much light it needs: with too much, white plastic would have no shape.
    private func applyLights() {
        let light = modelRig?.neededLight ?? 1
        keyLight.intensity = 310 * light
        rimLight.intensity = 300 * light
        fillLight.intensity = 45 * light
        ambientLight.intensity = 110 * light
    }

    // MARK: - Model of the Controller

    func showIfNeeded(_ newSubject: Gamepad3DSubject) {
        guard subject != newSubject else { return }
        show(newSubject)
    }

    /// Shows the model of a controller, or the generic one if there is none or it cannot be used. Until it is ready, what was on
    /// screen stays.
    func show(_ newSubject: Gamepad3DSubject) {
        subject = newSubject
        modelTask?.cancel()
        modelTask = Task { [weak self] in
            var model: ControllerModel?
            if let name = newSubject.name {
                do {
                    model = try await ControllerModelLibrary.shared.model(for: name, with: newSubject.extraButtons, color: newSubject.color)
                } catch {
                    SlumberLog.write("Showing the generic controller, without the 3D model of \(name): \(error.localizedDescription)")
                }
            }
            if model == nil, !Task.isCancelled {
                do {
                    model = try await ControllerModelLibrary.shared.genericModel(color: newSubject.genericColor)
                } catch {
                    SlumberLog.write("The generic 3D controller cannot be used: \(error.localizedDescription)")
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.use(model.map(Gamepad3DModelRig.init))
        }
    }

    private func use(_ rig: Gamepad3DModelRig?) {
        modelRig?.node.removeFromParentNode()
        modelRig = rig
        if let rig { rigNode.addChildNode(rig.node) }
        applyLights()
        // A button may already be pressed, and it is somewhere else now.
        currentAutoFocusPose = nil
        draw(shownSnapshot)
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
            activeEmitColor = NSColor(srgbRed: 0.784, green: 0.757, blue: 0.635, alpha: 1) // #C8C1A2
            rimLight.color = NSColor(srgbRed: 0.784, green: 0.757, blue: 0.635, alpha: 1)

        case .indigoSol:
            activeEmitColor = NSColor(srgbRed: 0.996, green: 0.965, blue: 0.596, alpha: 1) // #FEF698
            rimLight.color = NSColor(srgbRed: 0.85, green: 0.08, blue: 0.52, alpha: 1)

        case .clusterLabs:
            activeEmitColor = NSColor(srgbRed: 0.16, green: 0.32, blue: 1.0, alpha: 1)
            rimLight.color = NSColor(srgbRed: 0.23, green: 0.39, blue: 0.96, alpha: 1)

        case .oceanicGlass:
            activeEmitColor = NSColor(srgbRed: 0.92, green: 0.96, blue: 1.0, alpha: 1)
            rimLight.color = NSColor(srgbRed: 0.85, green: 0.93, blue: 1.0, alpha: 1)

        case .macosGraphite:
            activeEmitColor = NSColor(srgbRed: 0.96, green: 0.69, blue: 0.25, alpha: 1)
            rimLight.color = NSColor(srgbRed: 0.96, green: 0.69, blue: 0.25, alpha: 1)
        }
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

        modelRig?.update(visualSnapshot, glow: modelGlowColor)
        SCNTransaction.commit()
    }

    /// The color of the theme, strong enough to be told apart from white plastic: some themes have an almost white one.
    private var modelGlowColor: NSColor {
        guard let color = activeEmitColor.usingColorSpace(.sRGB) else { return activeEmitColor }
        return NSColor(hue: color.hueComponent, saturation: max(0.72, color.saturationComponent), brightness: 1, alpha: 1)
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

    /// A button the model does not have, and has no place for, is seen from the front.
    private func focusPose(for snapshot: GamepadSnapshot) -> CameraFocusPose? {
        guard let modelRig, let (part, label) = focusedPart(in: snapshot) else { return nil }
        let place = modelRig.closeUp(of: part) ?? (Self.neutralCameraPosition, Self.neutralAngles)
        return CameraFocusPose(part: part, cameraPosition: place.camera, presetAngles: place.angles, label: label)
    }

    /// The generic controller has the Xbox letters drawn on it, whatever the names in use. The other models have their own.
    private func faceLabel(_ button: ControllerButton, _ letter: String) -> String {
        let name = modelRig?.isGeneric == true ? letter : buttonName(button)
        return tr("Button \(name)", "Botón \(name)")
    }

    /// What to bring closer, and its name. Only one thing at a time: the first one that is pressed.
    private func focusedPart(in s: GamepadSnapshot) -> (Gamepad3DPart, String)? {
        // Rear paddles -> automatically rotate to the back with a slight zoom
        if s.buttonPL {
            return (.pl, tr("Rear Paddle PL", "Palanca trasera PL"))
        }
        if s.buttonPR {
            return (.pr, tr("Rear Paddle PR", "Palanca trasera PR"))
        }

        // Top buttons and triggers -> tilt forward and focus on the top edge
        if s.buttonL4 {
            return (.l4, tr("Top Bumper L4", "Botón superior L4"))
        }
        if s.buttonR4 {
            return (.r4, tr("Top Bumper R4", "Botón superior R4"))
        }
        if s.leftShoulder {
            return (.lb, tr("Button \(buttonName(.lb))", "Botón \(buttonName(.lb))"))
        }
        if s.rightShoulder {
            return (.rb, tr("Button \(buttonName(.rb))", "Botón \(buttonName(.rb))"))
        }
        if s.leftTrigger > 0.14 {
            return (.lt, tr("Trigger \(buttonName(.lt)) (\(Int(s.leftTrigger * 100))%)", "Gatillo \(buttonName(.lt)) (\(Int(s.leftTrigger * 100))%)"))
        }
        if s.rightTrigger > 0.14 {
            return (.rt, tr("Trigger \(buttonName(.rt)) (\(Int(s.rightTrigger * 100))%)", "Gatillo \(buttonName(.rt)) (\(Int(s.rightTrigger * 100))%)"))
        }

        // Face buttons A / B / X / Y -> gentle zoom toward the right side
        if s.buttonY {
            return (.y, faceLabel(.y, "Y"))
        }
        if s.buttonB {
            return (.b, faceLabel(.b, "B"))
        }
        if s.buttonA {
            return (.a, faceLabel(.a, "A"))
        }
        if s.buttonX {
            return (.x, faceLabel(.x, "X"))
        }

        // Center cluster
        if s.buttonHome {
            return (.home, modelRig?.isGeneric == true ? tr("Home Button", "Botón Home") : faceLabel(.home, "Home"))
        }
        if s.buttonOptions {
            return (.view, tr("\(buttonName(.view)) Button", "Botón \(buttonName(.view))"))
        }
        if s.buttonMenu {
            return (.menu, tr("\(buttonName(.menu)) Button", "Botón \(buttonName(.menu))"))
        }
        if s.buttonShare {
            return (.square, tr("Square Button", "Botón Square"))
        }
        if s.buttonProfile {
            return (.profile, tr("Profile Button", "Botón Profile"))
        }

        if s.buttonTouchpad {
            return (.touchpad, tr("Touchpad", "Panel táctil"))
        }

        // D-pad
        if s.dpadUp || s.dpadDown || s.dpadLeft || s.dpadRight {
            let dir = s.dpadUp ? "↑" : (s.dpadDown ? "↓" : (s.dpadLeft ? "←" : "→"))
            return (s.dpadUp ? .dpadUp : (s.dpadDown ? .dpadDown : (s.dpadLeft ? .dpadLeft : .dpadRight)), tr("D-Pad \(dir)", "Cruceta \(dir)"))
        }

        // Analog sticks / LSB & RSB clicks
        if s.leftStickClick || hypot(s.leftX, s.leftY) > 0.32 {
            return (.l3, s.leftStickClick ? tr("Left Stick Click (LSB)", "Click Stick Izq. (LSB)") : tr("Left Stick", "Stick Izquierdo"))
        }
        if s.rightStickClick || hypot(s.rightX, s.rightY) > 0.32 {
            return (.r3, s.rightStickClick ? tr("Right Stick Click (RSB)", "Click Stick Der. (RSB)") : tr("Right Stick", "Stick Derecho"))
        }

        return nil
    }
}
