import AppKit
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

    // Botones adicionales (8BitDo Ultimate 2 y mandos avanzados)
    var buttonShare = false // Square
    var buttonProfile = false // Profile (normalmente hardware en 8BitDo; se captura si el firmware lo expone)
    var buttonL4 = false
    var buttonR4 = false
    var buttonPL = false
    var buttonPR = false
}

nonisolated struct ControllerBatteryStatus: Equatable, Sendable {
    let level: Float
    let isCharging: Bool
    let isFull: Bool

    var percentage: Int {
        max(0, min(100, Int((level * 100).rounded())))
    }

    var isLow: Bool {
        !isCharging && percentage <= 20
    }

    var symbolName: String {
        if isCharging {
            return "battery.100percent.bolt"
        }
        switch percentage {
        case 85...100: return "battery.100percent"
        case 60..<85: return "battery.75percent"
        case 35..<60: return "battery.50percent"
        case 15..<35: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

struct ConnectedGamepadInfo: Identifiable, Sendable {
    let id: String
    let name: String
    let category: String
    let profileType: String
    let detectedExtras: [String]
    let totalButtonCount: Int
}

enum GamepadDirection: Equatable, Sendable {
    case up
    case down
    case left
    case right

    var action: GamepadAction {
        switch self {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        }
    }
}

enum GamepadAction: Equatable, Sendable {
    case up
    case down
    case left
    case right
    case confirm
    case back
    case secondary
    case tertiary
    case leftShoulder
    case rightShoulder
    case menu
    case options
    case home
    case share
    case profile
    case l4
    case r4
    case pl
    case pr
}

@MainActor
@Observable
final class GamepadManager {
    var connectedControllers: [ConnectedGamepadInfo] = []
    var state = GamepadSnapshot()
    var eventLog: [String] = []
    var activeControllerName: String = "Ninguno"
    var activeProfileSummary: String = "Sin mando"
    var activeControllerBattery: ControllerBatteryStatus?
    var detectedExtraInputs: [String] = []

    /// Callback para acciones discretas de navegación (solo se dispara con la app en primer plano).
    @ObservationIgnored var onAction: ((GamepadAction) -> Void)?

    /// Callback para traducir botones/cruceta en segundo plano cuando una app controlada (Infuse) está al frente.
    @ObservationIgnored var onBackgroundAction: ((GamepadAction) -> Void)?

    /// Callback continuo con snapshot en segundo plano (usado por el puntero de rescate de Infuse).
    @ObservationIgnored var onBackgroundSnapshot: ((GamepadSnapshot) -> Void)?

    /// Callback global cuando el usuario mantiene View (-) + Menú (+) desde otra app (p. ej. Plex / Infuse).
    @ObservationIgnored var onGlobalReturnToHub: (() -> Void)?

    /// Callback global cuando el usuario pulsa View (-) + Y desde otra app para alternar pantalla completa.
    @ObservationIgnored var onGlobalToggleFullScreen: (() -> Void)?

    /// Se desactiva automáticamente durante passthrough estricto (Steam Big Picture) para no interferir con juegos.
    var isGlobalReturnChordEnabled: Bool = true

    /// Solo se activa cuando Infuse está en primer plano para traducir mando a atajos de teclado y ratón de rescate.
    var isBackgroundForwardingEnabled: Bool = false

    /// Solicita a macOS desactivar el gesto de sistema del botón Home (Apple Games) para poder usarlo en Slumber.
    var captureHomeButton: Bool = false {
        didSet {
            reapplySystemGesturePreferences()
        }
    }

    /// Callback al cambiar el mando conectado activo (para cargar su perfil automáticamente).
    @ObservationIgnored var onActiveControllerChanged: ((String) -> Void)?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var previousState = GamepadSnapshot()
    @ObservationIgnored private var activeDirection: GamepadDirection?
    @ObservationIgnored private var directionRepeatTask: Task<Void, Never>?
    @ObservationIgnored private var globalReturnChordTask: Task<Void, Never>?
    @ObservationIgnored private var batteryPollingTask: Task<Void, Never>?
    @ObservationIgnored private var hidBatteryMonitor: HIDBatteryMonitor?
    @ObservationIgnored private var hidBatteriesByProduct: [String: ControllerBatteryStatus] = [:]

    var stickEngageThreshold: Float = 0.52
    var stickReleaseThreshold: Float = 0.30
    var repeatIntervalMs: Int = 145

    func applyProfile(_ profile: ControllerProfile) {
        stickEngageThreshold = profile.deadzone.engageThreshold
        stickReleaseThreshold = profile.deadzone.releaseThreshold
        repeatIntervalMs = profile.repeatIntervalMs
    }

    init() {
        // Permite leer el mando aunque Infuse, Plex o YouTube estén en primer plano
        GCController.shouldMonitorBackgroundEvents = true
        setupNotifications()
        startHIDBatteryMonitor()
        refreshControllers()
        startBatteryPolling()
    }

    private func startHIDBatteryMonitor() {
        let monitor = HIDBatteryMonitor { [weak self] productName, status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let key = productName.lowercased()
                if let status {
                    self.hidBatteriesByProduct[key] = status
                } else {
                    self.hidBatteriesByProduct.removeValue(forKey: key)
                }
                self.refreshActiveBattery()
            }
        }
        monitor.start()
        hidBatteryMonitor = monitor
    }

    private func startBatteryPolling() {
        batteryPollingTask?.cancel()
        batteryPollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled else { return }
                self?.refreshActiveBattery()
            }
        }
    }

    func refreshActiveBattery() {
        guard let controller = GCController.controllers().first else {
            activeControllerBattery = nil
            return
        }

        // 1. Fuente nativa de macOS (DualSense, DualShock 4, Xbox Series S/X, Switch Pro)
        if let battery = controller.battery,
           battery.batteryState != .unknown || battery.batteryLevel > 0 {
            let clamped = max(0, min(1, battery.batteryLevel))
            activeControllerBattery = ControllerBatteryStatus(
                level: clamped,
                isCharging: battery.batteryState == .charging,
                isFull: battery.batteryState == .full
            )
            return
        }

        // 2. Respaldo HID pasivo (8BitDo Ultimate 2 Wireless en BLE y mandos HID con BatteryPercent)
        let vendorKey = (controller.vendorName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = hidBatteriesByProduct[vendorKey] {
            activeControllerBattery = exact
            return
        }
        if let partial = hidBatteriesByProduct.first(where: { !vendorKey.isEmpty && ($0.key.contains(vendorKey) || vendorKey.contains($0.key)) })?.value {
            activeControllerBattery = partial
            return
        }
        activeControllerBattery = hidBatteriesByProduct.count == 1 ? hidBatteriesByProduct.values.first : nil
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

        let resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.cancelDirectionRepeat()
            }
        }

        let becomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reapplySystemGesturePreferences()
                self?.cancelGlobalReturnChord()
                self?.refreshActiveBattery()
            }
        }

        observers = [connectObserver, disconnectObserver, resignActiveObserver, becomeActiveObserver]
    }

    func refreshControllers() {
        let controllers = GCController.controllers()
        connectedControllers = controllers.enumerated().map { index, controller in
            let extras = Self.inspectExtraInputs(on: controller)
            let profileType = String(describing: type(of: controller.physicalInputProfile))
            let buttonCount = controller.input.buttons.count
            return ConnectedGamepadInfo(
                id: "\(index)-\(controller.vendorName ?? "unknown")",
                name: controller.vendorName ?? "Mando genérico",
                category: controller.productCategory,
                profileType: profileType,
                detectedExtras: extras,
                totalButtonCount: buttonCount
            )
        }

        if let first = connectedControllers.first {
            activeControllerName = first.name
            detectedExtraInputs = first.detectedExtras
            activeProfileSummary = "\(first.profileType) · \(first.totalButtonCount) botones reportados por macOS"
            refreshActiveBattery()
            onActiveControllerChanged?(first.name)
        } else {
            activeControllerName = "Ninguno"
            activeProfileSummary = "Sin mando"
            activeControllerBattery = nil
            detectedExtraInputs = []
            state = GamepadSnapshot()
            previousState = GamepadSnapshot()
            cancelDirectionRepeat()
            cancelGlobalReturnChord()
            onActiveControllerChanged?("Ninguno")
        }

        for controller in controllers {
            configure(controller)
        }
    }

    private func reapplySystemGesturePreferences() {
        for controller in GCController.controllers() {
            configureSystemGestures(for: controller)
        }
    }

    private func configureSystemGestures(for controller: GCController) {
        // Elimina el delay de ~300 ms en el botón View (Options) y evita capturas en Square (Share).
        controller.extendedGamepad?.buttonOptions?.preferredSystemGestureState = .disabled
        controller.physicalInputProfile.buttons[GCInputButtonOptions]?.preferredSystemGestureState = .disabled
        controller.physicalInputProfile.buttons[GCInputButtonShare]?.preferredSystemGestureState = .disabled
        (controller.extendedGamepad as? GCXboxGamepad)?.buttonShare?.preferredSystemGestureState = .disabled

        // El botón Home depende del ajuste del usuario: capturar en Slumber (.disabled) o dejar Apple Games (.enabled).
        let homeGestureState: GCControllerElement.SystemGestureState = captureHomeButton ? .disabled : .enabled
        controller.extendedGamepad?.buttonHome?.preferredSystemGestureState = homeGestureState
        controller.physicalInputProfile.buttons[GCInputButtonHome]?.preferredSystemGestureState = homeGestureState
    }

    private func configure(_ controller: GCController) {
        configureSystemGestures(for: controller)
        let controllerName = controller.vendorName ?? "Mando genérico"
        let liveInput = controller.input

        controller.extendedGamepad?.valueChangedHandler = nil
        controller.physicalInputProfile.valueDidChangeHandler = nil

        liveInput.elementValueDidChangeHandler = { [weak self] physicalInput, element in
            let snapshot = Self.makeSnapshot(from: physicalInput)
            let description = Self.describe(element: element, in: physicalInput)

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleSnapshot(snapshot, controllerName: controllerName, description: description)
            }
        }
    }

    private func handleSnapshot(
        _ snapshot: GamepadSnapshot,
        controllerName: String,
        description: String?
    ) {
        let previous = previousState
        activeControllerName = controllerName
        state = snapshot
        previousState = snapshot

        if let description {
            appendLog("\(controllerName): \(description)")
        }

        if !NSApplication.shared.isActive {
            updateGlobalReturnChord(with: snapshot)

            // Atajo global View (-) + Y para forzar/salir de pantalla completa en cualquier app no-Steam
            if isGlobalReturnChordEnabled && snapshot.buttonOptions && !previous.buttonY && snapshot.buttonY {
                onGlobalToggleFullScreen?()
                return
            }

            if isBackgroundForwardingEnabled {
                onBackgroundSnapshot?(snapshot)
                // Evita disparar acciones sueltas mientras se mantiene View (-) para combos globales
                if !snapshot.buttonOptions {
                    emitButtonEdges(from: previous, to: snapshot, inBackground: true)
                    updateDirectionalNavigation(with: snapshot, inBackground: true)
                } else {
                    cancelDirectionRepeat()
                }
            } else {
                cancelDirectionRepeat()
            }
            return
        }

        cancelGlobalReturnChord()
        emitButtonEdges(from: previous, to: snapshot, inBackground: false)
        updateDirectionalNavigation(with: snapshot, inBackground: false)
    }

    private func updateGlobalReturnChord(with snapshot: GamepadSnapshot) {
        let chordHeld = isGlobalReturnChordEnabled && snapshot.buttonOptions && snapshot.buttonMenu
        guard chordHeld else {
            cancelGlobalReturnChord()
            return
        }

        guard globalReturnChordTask == nil else { return }
        globalReturnChordTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard let self,
                  !Task.isCancelled,
                  self.isGlobalReturnChordEnabled,
                  self.state.buttonOptions,
                  self.state.buttonMenu,
                  !NSApplication.shared.isActive else {
                return
            }
            self.globalReturnChordTask = nil
            self.onGlobalReturnToHub?()
        }
    }

    private func cancelGlobalReturnChord() {
        globalReturnChordTask?.cancel()
        globalReturnChordTask = nil
    }

    private func emitButtonEdges(
        from previous: GamepadSnapshot,
        to current: GamepadSnapshot,
        inBackground: Bool
    ) {
        if !previous.buttonA && current.buttonA { emit(.confirm, inBackground: inBackground) }
        if !previous.buttonB && current.buttonB { emit(.back, inBackground: inBackground) }
        if !previous.buttonX && current.buttonX { emit(.secondary, inBackground: inBackground) }
        if !previous.buttonY && current.buttonY { emit(.tertiary, inBackground: inBackground) }
        if !previous.leftShoulder && current.leftShoulder { emit(.leftShoulder, inBackground: inBackground) }
        if !previous.rightShoulder && current.rightShoulder { emit(.rightShoulder, inBackground: inBackground) }
        if !previous.buttonMenu && current.buttonMenu { emit(.menu, inBackground: inBackground) }
        if !previous.buttonOptions && current.buttonOptions { emit(.options, inBackground: inBackground) }
        if !previous.buttonHome && current.buttonHome { emit(.home, inBackground: inBackground) }
        if !previous.buttonShare && current.buttonShare { emit(.share, inBackground: inBackground) }
        if !previous.buttonProfile && current.buttonProfile { emit(.profile, inBackground: inBackground) }
        if !previous.buttonL4 && current.buttonL4 { emit(.l4, inBackground: inBackground) }
        if !previous.buttonR4 && current.buttonR4 { emit(.r4, inBackground: inBackground) }
        if !previous.buttonPL && current.buttonPL { emit(.pl, inBackground: inBackground) }
        if !previous.buttonPR && current.buttonPR { emit(.pr, inBackground: inBackground) }
    }

    private func updateDirectionalNavigation(with snapshot: GamepadSnapshot, inBackground: Bool) {
        let nextDirection = resolveDirection(from: snapshot)
        guard nextDirection != activeDirection else { return }

        cancelDirectionRepeat()
        activeDirection = nextDirection

        guard let nextDirection else { return }
        emit(nextDirection.action, inBackground: inBackground)

        directionRepeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(340))
            while !Task.isCancelled {
                guard let self,
                      self.activeDirection == nextDirection else {
                    break
                }
                if inBackground {
                    guard !NSApplication.shared.isActive, self.isBackgroundForwardingEnabled else { break }
                } else {
                    guard NSApplication.shared.isActive else { break }
                }
                self.emit(nextDirection.action, inBackground: inBackground)
                try? await Task.sleep(for: .milliseconds(self.repeatIntervalMs))
            }
        }
    }

    private func resolveDirection(from snapshot: GamepadSnapshot) -> GamepadDirection? {
        if snapshot.dpadUp { return .up }
        if snapshot.dpadDown { return .down }
        if snapshot.dpadLeft { return .left }
        if snapshot.dpadRight { return .right }

        let threshold = activeDirection == nil ? stickEngageThreshold : stickReleaseThreshold
        let absX = abs(snapshot.leftX)
        let absY = abs(snapshot.leftY)

        guard max(absX, absY) >= threshold else { return nil }

        if absX >= absY {
            return snapshot.leftX > 0 ? .right : .left
        } else {
            return snapshot.leftY > 0 ? .up : .down
        }
    }

    private func cancelDirectionRepeat() {
        directionRepeatTask?.cancel()
        directionRepeatTask = nil
        activeDirection = nil
    }

    private func emit(_ action: GamepadAction, inBackground: Bool) {
        if inBackground {
            onBackgroundAction?(action)
        } else {
            onAction?(action)
        }
    }

    private func appendLog(_ message: String) {
        if eventLog.first == message { return }
        eventLog.insert(message, at: 0)
        if eventLog.count > 12 {
            eventLog.removeLast(eventLog.count - 12)
        }
    }

    // MARK: - Live Physical Input Extraction

    private static func inspectExtraInputs(on controller: GCController) -> [String] {
        var extras: [String] = []
        let buttons = controller.input.buttons

        if buttons[.share] != nil || controller.physicalInputProfile.buttons[GCInputButtonShare] != nil {
            extras.append("Square (Share)")
        }
        if buttons[.leftBumper] != nil || buttons[GCButtonElementName(rawValue: GCInputXboxPaddleThree)] != nil {
            extras.append("L4")
        }
        if buttons[.rightBumper] != nil || buttons[GCButtonElementName(rawValue: GCInputXboxPaddleOne)] != nil {
            extras.append("R4")
        }
        if buttons[.backLeftButton(position: 0)] != nil
            || buttons[.leftPaddle] != nil
            || buttons[GCButtonElementName(rawValue: GCInputXboxPaddleFour)] != nil {
            extras.append("PL")
        }
        if buttons[.backRightButton(position: 0)] != nil
            || buttons[.rightPaddle] != nil
            || buttons[GCButtonElementName(rawValue: GCInputXboxPaddleTwo)] != nil {
            extras.append("PR")
        }

        let knownAliases: Set<String> = [
            GCInputButtonA, GCInputButtonB, GCInputButtonX, GCInputButtonY,
            GCInputLeftShoulder, GCInputRightShoulder, GCInputLeftTrigger, GCInputRightTrigger,
            GCInputLeftThumbstickButton, GCInputRightThumbstickButton,
            GCInputButtonMenu, GCInputButtonOptions, GCInputButtonHome, GCInputButtonShare,
            GCButtonElementName.leftBumper.rawValue, GCButtonElementName.rightBumper.rawValue,
            GCInputLeftPaddle, GCInputRightPaddle,
            GCInputXboxPaddleOne, GCInputXboxPaddleTwo, GCInputXboxPaddleThree, GCInputXboxPaddleFour,
            GCButtonElementName.backLeftButton(position: 0).rawValue,
            GCButtonElementName.backRightButton(position: 0).rawValue,
            GCButtonElementName.backLeftButton(position: 1).rawValue,
            GCButtonElementName.backRightButton(position: 1).rawValue,
        ]

        for button in buttons {
            if button.aliases.isDisjoint(with: knownAliases) {
                let label = button.localizedName ?? button.aliases.sorted().first ?? "Botón extra"
                if !extras.contains(label) {
                    extras.append(label)
                }
            }
        }

        return extras
    }

    nonisolated private static func isPressed(
        _ input: any GCDevicePhysicalInputState,
        names: [GCButtonElementName]
    ) -> Bool {
        for name in names {
            if input.buttons[name]?.pressedInput.isPressed == true {
                return true
            }
        }
        return false
    }

    nonisolated private static func makeSnapshot(from input: any GCDevicePhysicalInputState) -> GamepadSnapshot {
        let leftStick = input.dpads[.leftThumbstick]
        let rightStick = input.dpads[.rightThumbstick]
        let dpad = input.dpads[.directionPad]

        return GamepadSnapshot(
            leftX: leftStick?.xAxis.value ?? 0,
            leftY: leftStick?.yAxis.value ?? 0,
            rightX: rightStick?.xAxis.value ?? 0,
            rightY: rightStick?.yAxis.value ?? 0,
            dpadUp: dpad?.up.isPressed ?? false,
            dpadDown: dpad?.down.isPressed ?? false,
            dpadLeft: dpad?.left.isPressed ?? false,
            dpadRight: dpad?.right.isPressed ?? false,
            buttonA: input.buttons[.a]?.pressedInput.isPressed ?? false,
            buttonB: input.buttons[.b]?.pressedInput.isPressed ?? false,
            buttonX: input.buttons[.x]?.pressedInput.isPressed ?? false,
            buttonY: input.buttons[.y]?.pressedInput.isPressed ?? false,
            leftShoulder: input.buttons[.leftShoulder]?.pressedInput.isPressed ?? false,
            rightShoulder: input.buttons[.rightShoulder]?.pressedInput.isPressed ?? false,
            leftTrigger: input.buttons[.leftTrigger]?.pressedInput.value ?? 0,
            rightTrigger: input.buttons[.rightTrigger]?.pressedInput.value ?? 0,
            leftStickClick: input.buttons[.leftThumbstickButton]?.pressedInput.isPressed ?? false,
            rightStickClick: input.buttons[.rightThumbstickButton]?.pressedInput.isPressed ?? false,
            buttonMenu: input.buttons[.menu]?.pressedInput.isPressed ?? false,
            buttonOptions: input.buttons[.options]?.pressedInput.isPressed ?? false,
            buttonHome: input.buttons[.home]?.pressedInput.isPressed ?? false,
            buttonShare: isPressed(input, names: [.share]),
            buttonProfile: false,
            buttonL4: isPressed(input, names: [
                .leftBumper,
                .backLeftButton(position: 1),
                GCButtonElementName(rawValue: GCInputXboxPaddleThree),
            ]),
            buttonR4: isPressed(input, names: [
                .rightBumper,
                .backRightButton(position: 1),
                GCButtonElementName(rawValue: GCInputXboxPaddleOne),
            ]),
            buttonPL: isPressed(input, names: [
                .backLeftButton(position: 0),
                .leftPaddle,
                GCButtonElementName(rawValue: GCInputXboxPaddleFour),
            ]),
            buttonPR: isPressed(input, names: [
                .backRightButton(position: 0),
                .rightPaddle,
                GCButtonElementName(rawValue: GCInputXboxPaddleTwo),
            ])
        )
    }

    nonisolated private static func describe(
        element: any GCPhysicalInputElement,
        in input: any GCDevicePhysicalInputState
    ) -> String? {
        if let dpad = element as? any GCDirectionPadElement {
            if element.aliases.contains(GCInputDirectionPad) {
                if dpad.up.isPressed { return "Cruceta Arriba" }
                if dpad.down.isPressed { return "Cruceta Abajo" }
                if dpad.left.isPressed { return "Cruceta Izquierda" }
                if dpad.right.isPressed { return "Cruceta Derecha" }
            }
            return nil
        }

        guard let button = element as? any GCButtonElement else { return nil }
        let aliases = element.aliases

        if aliases.contains(GCInputLeftTrigger) {
            let value = button.pressedInput.value
            return value > 0.5 ? String(format: "Gatillo LT (%.0f%%)", value * 100) : nil
        }
        if aliases.contains(GCInputRightTrigger) {
            let value = button.pressedInput.value
            return value > 0.5 ? String(format: "Gatillo RT (%.0f%%)", value * 100) : nil
        }

        guard button.pressedInput.isPressed else { return nil }

        if aliases.contains(GCInputButtonA) { return "Botón A pulsado" }
        if aliases.contains(GCInputButtonB) { return "Botón B pulsado" }
        if aliases.contains(GCInputButtonX) { return "Botón X pulsado" }
        if aliases.contains(GCInputButtonY) { return "Botón Y pulsado" }
        if aliases.contains(GCInputLeftShoulder) { return "LB / L1 pulsado" }
        if aliases.contains(GCInputRightShoulder) { return "RB / R1 pulsado" }
        if aliases.contains(GCInputButtonMenu) { return "Botón Menú (+) pulsado" }
        if aliases.contains(GCInputButtonOptions) { return "Botón View (-) pulsado" }
        if aliases.contains(GCInputButtonHome) { return "Botón Home pulsado" }
        if aliases.contains(GCInputButtonShare) { return "Botón Square (Share) pulsado" }
        if aliases.contains(GCInputLeftThumbstickButton) { return "Clic Stick Izq (LSB)" }
        if aliases.contains(GCInputRightThumbstickButton) { return "Clic Stick Der (RSB)" }

        if aliases.contains(GCButtonElementName.leftBumper.rawValue)
            || aliases.contains(GCButtonElementName.backLeftButton(position: 1).rawValue)
            || aliases.contains(GCInputXboxPaddleThree) {
            return "Botón L4 pulsado"
        }
        if aliases.contains(GCButtonElementName.rightBumper.rawValue)
            || aliases.contains(GCButtonElementName.backRightButton(position: 1).rawValue)
            || aliases.contains(GCInputXboxPaddleOne) {
            return "Botón R4 pulsado"
        }
        if aliases.contains(GCButtonElementName.backLeftButton(position: 0).rawValue)
            || aliases.contains(GCInputLeftPaddle)
            || aliases.contains(GCInputXboxPaddleFour) {
            return "Palanca PL pulsada"
        }
        if aliases.contains(GCButtonElementName.backRightButton(position: 0).rawValue)
            || aliases.contains(GCInputRightPaddle)
            || aliases.contains(GCInputXboxPaddleTwo) {
            return "Palanca PR pulsada"
        }

        let fallbackName = element.localizedName ?? aliases.sorted().first ?? "Botón extra"
        return "\(fallbackName) [\(aliases.sorted().joined(separator: ", "))] pulsado"
    }
}
