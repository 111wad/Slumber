import Foundation
import GameController
import Observation

struct GamepadSnapshot: Sendable {
    var leftX: Float = 0
    var leftY: Float = 0
    var rightX: Float = 0
    var rightY: Float = 0

    var dpadUp = false
    var dpadDown = false
    var dpadLeft = false
    var dpadRight = false

    var buttonA = false
    var buttonB = false
    var buttonX = false
    var buttonY = false

    var leftShoulder = false
    var rightShoulder = false
    var leftTrigger: Float = 0
    var rightTrigger: Float = 0

    var leftStickClick = false
    var rightStickClick = false

    var buttonMenu = false
    var buttonOptions = false
    var buttonHome = false
}

struct ConnectedGamepadInfo: Identifiable, Sendable {
    let id: String
    let name: String
    let category: String
}

@MainActor
@Observable
final class GamepadManager {
    var connectedControllers: [ConnectedGamepadInfo] = []
    var state = GamepadSnapshot()
    var eventLog: [String] = []
    var activeControllerName: String = "Ninguno"

    private var observers: [NSObjectProtocol] = []

    init() {
        // Permite leer el mando aunque Infuse, Plex o YouTube estén en primer plano
        GCController.shouldMonitorBackgroundEvents = true
        setupNotifications()
        refreshControllers()
    }

    private func setupNotifications() {
        let connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshControllers()
            }
        }

        let disconnectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshControllers()
            }
        }

        observers = [connectObserver, disconnectObserver]
    }

    func refreshControllers() {
        let controllers = GCController.controllers()
        connectedControllers = controllers.enumerated().map { index, controller in
            ConnectedGamepadInfo(
                id: "\(index)-\(controller.vendorName ?? "unknown")",
                name: controller.vendorName ?? "Mando genérico",
                category: controller.productCategory
            )
        }

        if let first = connectedControllers.first {
            activeControllerName = first.name
        } else {
            activeControllerName = "Ninguno"
            state = GamepadSnapshot()
        }

        for controller in controllers {
            configure(controller)
        }
    }

    private func configure(_ controller: GCController) {
        guard let gamepad = controller.extendedGamepad else { return }
        let controllerName = controller.vendorName ?? "Mando genérico"

        gamepad.valueChangedHandler = { [weak self] pad, element in
            let snapshot = Self.makeSnapshot(from: pad)
            let description = Self.describe(element: element, in: pad)

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeControllerName = controllerName
                self.state = snapshot
                if let description {
                    self.appendLog("\(controllerName): \(description)")
                }
            }
        }
    }

    private func appendLog(_ message: String) {
        if eventLog.first == message { return }
        eventLog.insert(message, at: 0)
        if eventLog.count > 10 {
            eventLog.removeLast(eventLog.count - 10)
        }
    }

    nonisolated private static func makeSnapshot(from pad: GCExtendedGamepad) -> GamepadSnapshot {
        GamepadSnapshot(
            leftX: pad.leftThumbstick.xAxis.value,
            leftY: pad.leftThumbstick.yAxis.value,
            rightX: pad.rightThumbstick.xAxis.value,
            rightY: pad.rightThumbstick.yAxis.value,
            dpadUp: pad.dpad.up.isPressed,
            dpadDown: pad.dpad.down.isPressed,
            dpadLeft: pad.dpad.left.isPressed,
            dpadRight: pad.dpad.right.isPressed,
            buttonA: pad.buttonA.isPressed,
            buttonB: pad.buttonB.isPressed,
            buttonX: pad.buttonX.isPressed,
            buttonY: pad.buttonY.isPressed,
            leftShoulder: pad.leftShoulder.isPressed,
            rightShoulder: pad.rightShoulder.isPressed,
            leftTrigger: pad.leftTrigger.value,
            rightTrigger: pad.rightTrigger.value,
            leftStickClick: pad.leftThumbstickButton?.isPressed ?? false,
            rightStickClick: pad.rightThumbstickButton?.isPressed ?? false,
            buttonMenu: pad.buttonMenu.isPressed,
            buttonOptions: pad.buttonOptions?.isPressed ?? false,
            buttonHome: pad.buttonHome?.isPressed ?? false
        )
    }

    nonisolated private static func describe(element: GCControllerElement, in pad: GCExtendedGamepad) -> String? {
        if element === pad.buttonA { return pad.buttonA.isPressed ? "Botón A pulsado" : nil }
        if element === pad.buttonB { return pad.buttonB.isPressed ? "Botón B pulsado" : nil }
        if element === pad.buttonX { return pad.buttonX.isPressed ? "Botón X pulsado" : nil }
        if element === pad.buttonY { return pad.buttonY.isPressed ? "Botón Y pulsado" : nil }
        if element === pad.leftShoulder { return pad.leftShoulder.isPressed ? "L1 / LB pulsado" : nil }
        if element === pad.rightShoulder { return pad.rightShoulder.isPressed ? "R1 / RB pulsado" : nil }
        if element === pad.buttonMenu { return pad.buttonMenu.isPressed ? "Botón Menú pulsado" : nil }
        if element === pad.buttonOptions { return (pad.buttonOptions?.isPressed == true) ? "Botón Opciones pulsado" : nil }
        if element === pad.buttonHome { return (pad.buttonHome?.isPressed == true) ? "Botón Home pulsado" : nil }
        if element === pad.leftThumbstickButton { return (pad.leftThumbstickButton?.isPressed == true) ? "Clic Stick Izq (L3)" : nil }
        if element === pad.rightThumbstickButton { return (pad.rightThumbstickButton?.isPressed == true) ? "Clic Stick Der (R3)" : nil }

        if element === pad.dpad {
            if pad.dpad.up.isPressed { return "Cruceta Arriba" }
            if pad.dpad.down.isPressed { return "Cruceta Abajo" }
            if pad.dpad.left.isPressed { return "Cruceta Izquierda" }
            if pad.dpad.right.isPressed { return "Cruceta Derecha" }
            return nil
        }

        if element === pad.leftTrigger && pad.leftTrigger.value > 0.5 {
            return String(format: "Gatillo L2 (%.0f%%)", pad.leftTrigger.value * 100)
        }
        if element === pad.rightTrigger && pad.rightTrigger.value > 0.5 {
            return String(format: "Gatillo R2 (%.0f%%)", pad.rightTrigger.value * 100)
        }

        return nil
    }
}
