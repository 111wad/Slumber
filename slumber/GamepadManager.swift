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

struct ConnectedGamepadInfo: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let profileType: String
    let detectedExtras: [String]
    let totalButtonCount: Int
    var battery: ControllerBatteryStatus? = nil
    var isWired: Bool = false

    /// Nombre compacto pensado para mostrar 2 o 3 mandos en paralelo sin saturar la barra superior.
    var shortName: String {
        var cleaned = name
            .replacingOccurrences(of: " Wireless Controller", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " Controller", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " Wireless", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { cleaned = name }
        if cleaned.count > 18 {
            return "\(cleaned.prefix(16))…"
        }
        return cleaned
    }

    /// Nombre ultracompacto cuando hay 3 o más mandos (o falta ancho en la barra superior).
    var ultraShortName: String {
        let base = shortName
        if base.count <= 10 { return base }
        if let firstWord = base.split(separator: " ").first, firstWord.count >= 3 {
            let word = String(firstWord)
            return word.count > 10 ? "\(word.prefix(9))…" : word
        }
        return "\(base.prefix(9))…"
    }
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
    case leftTrigger
    case rightTrigger
    case rightStickClick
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

    /// Cuando es `true` (en el Hub libre), mantener pulsado `A` ~0,45 s entra en modo organizar apps (estilo móvil)
    /// y una pulsación corta abre la app al soltar.
    var isHubConfirmLongPressEnabled: Bool = false {
        didSet {
            if !isHubConfirmLongPressEnabled {
                cancelConfirmHold()
            }
        }
    }

    /// Callback al mantener pulsado `A` en el Hub para entrar en modo organizar (como en móviles/Apple TV).
    @ObservationIgnored var onConfirmLongPress: (() -> Void)?

    /// Callback para traducir botones/cruceta en segundo plano cuando una app controlada (Infuse) está al frente.
    @ObservationIgnored var onBackgroundAction: ((GamepadAction) -> Void)?

    /// Callback continuo con snapshot en segundo plano (usado por el puntero de rescate de Infuse).
    @ObservationIgnored var onBackgroundSnapshot: ((GamepadSnapshot) -> Void)?

    /// Callback de giroscopio bruto, usado para el puntero opcional de Infuse en 8BitDo Ultimate 2.
    @ObservationIgnored var onGyroMotion: ((HIDGyroMotionSample?) -> Void)?

    @ObservationIgnored var infuseGyroMouseEnabled = false {
        didSet {
            hidBatteryMonitor?.setGyroReportingEnabled(infuseGyroMouseEnabled)
        }
    }

    /// Callback global cuando el usuario mantiene View (-) + Menú (+) desde otra app (p. ej. Plex / Infuse).
    @ObservationIgnored var onGlobalReturnToHub: (() -> Void)?

    /// Callback global cuando el usuario pulsa View (-) + Y desde otra app para alternar pantalla completa.
    @ObservationIgnored var onGlobalToggleFullScreen: (() -> Void)?

    /// Callback global cuando el usuario pulsa un botón o combo remapeado (volumen, brillo, multimedia, etc.).
    @ObservationIgnored var onSystemAction: ((SystemControlAction) -> Void)?

    /// Se activa mientras el Menú Rápido flotante (`NSPanel`) está superpuesto (incluso sobre apps externas).
    var isQuickMenuActive: Bool = false {
        didSet {
            cancelBindingRepeat()
            cancelGlobalReturnChord()
            cancelDirectionRepeat()
        }
    }

    /// Callback exclusivo para navegar el Menú Rápido flotante (funciona también en segundo plano sobre apps externas).
    @ObservationIgnored var onQuickMenuAction: ((GamepadAction) -> Void)?

    /// Se invoca cuando la ventana a pantalla completa de Slumber ya llena la pantalla visible
    /// tras cerrar una app externa pero macOS dejó el foco en Finder/Xcode.
    @ObservationIgnored var onRequestAutoActivateSlumber: (() -> Void)?

    /// Devuelve la clave de ámbito activa (`global`, `app.youtube`, `com.firecore.infuse`, etc.) para resolver sobrescrituras por app.
    @ObservationIgnored var activeBindingScopeProvider: (() -> String)?

    /// Si es `true`, Slumber está en un menú propio (Hub/Ajustes/Paquetes/Menú rápido) y se protege `A`/`B` para no bloquear la navegación.
    var isInSlumberNavigationMenu: Bool = true

    /// Si es `true`, Slumber muestra la consola nativa de Spotify y reserva sus botones de transporte/navegación.
    var isSpotifyConsoleActive: Bool = false

    /// Si está asignado (modo «Detectar botón» estilo Yuzu), la próxima pulsación física devuelve el botón y no navega.
    @ObservationIgnored var onCapturePhysicalButton: ((MappableControllerButton) -> Void)?

    /// Si está asignado (modo «Grabar macro»), entrega en vivo el conjunto de botones mantenidos en el mando.
    @ObservationIgnored var onCaptureMacroKeys: ((Set<MacroTriggerKey>) -> Void)?

    /// Se desactiva automáticamente durante passthrough estricto (Steam Big Picture) para no interferir con juegos.
    var isGlobalReturnChordEnabled: Bool = true {
        didSet {
            if !isGlobalReturnChordEnabled {
                cancelBindingRepeat()
                cancelGlobalReturnChord()
            }
        }
    }

    /// Se activa mientras el usuario está en el Visor 3D para poder probar L4/R4/PL/PR sin disparar volumen/brillo.
    var isControllerTesterActive: Bool = false {
        didSet {
            if isControllerTesterActive {
                cancelBindingRepeat()
            }
        }
    }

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
    @ObservationIgnored private var lastGCSnapshotByID: [String: GamepadSnapshot] = [:]
    @ObservationIgnored private var lastHIDExtras = HIDExtraButtonsState()
    private(set) var activeControllerID: String?
    @ObservationIgnored private var confirmHoldTask: Task<Void, Never>?
    @ObservationIgnored private var confirmLongPressFired: Bool = false
    @ObservationIgnored private var currentProfile: ControllerProfile = .fallbackProfile
    @ObservationIgnored private var activeDirection: GamepadDirection?
    @ObservationIgnored private var directionRepeatTask: Task<Void, Never>?
    @ObservationIgnored private var globalReturnChordTask: Task<Void, Never>?
    @ObservationIgnored private var bindingRepeatTask: Task<Void, Never>?
    @ObservationIgnored private var repeatingBindingButton: MappableControllerButton?
    @ObservationIgnored private var macroHoldTask: Task<Void, Never>?
    @ObservationIgnored private var holdingMacroID: UUID?
    @ObservationIgnored private var macroRepeatTask: Task<Void, Never>?
    @ObservationIgnored private var repeatingMacroID: UUID?
    @ObservationIgnored private var batteryPollingTask: Task<Void, Never>?
    @ObservationIgnored private var hidBatteryMonitor: HIDBatteryMonitor?
    @ObservationIgnored private var hidBatteriesByProduct: [String: ControllerBatteryStatus] = [:]
    @ObservationIgnored private var hidWiredByProduct: [String: Bool] = [:]

    var stickEngageThreshold: Float = 0.52
    var stickReleaseThreshold: Float = 0.30
    var repeatIntervalMs: Int = 145

    func applyProfile(_ profile: ControllerProfile) {
        stickEngageThreshold = profile.deadzone.engageThreshold
        stickReleaseThreshold = profile.deadzone.releaseThreshold
        repeatIntervalMs = profile.repeatIntervalMs
        currentProfile = profile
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
        let monitor = HIDBatteryMonitor(
            onBatteryUpdate: { [weak self] productName, status in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let key = Self.normalizeProductKey(productName)
                    guard !key.isEmpty else { return }
                    if let status {
                        self.hidBatteriesByProduct[key] = status
                    } else {
                        self.hidBatteriesByProduct.removeValue(forKey: key)
                    }
                    self.refreshActiveBattery()
                }
            },
            onTransportUpdate: { [weak self] productName, isWired in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let key = Self.normalizeProductKey(productName)
                    guard !key.isEmpty else { return }
                    if let isWired {
                        self.hidWiredByProduct[key] = isWired
                    } else {
                        self.hidWiredByProduct.removeValue(forKey: key)
                    }
                    self.refreshActiveBattery()
                }
            },
            onExtraButtonsUpdate: { [weak self] productName, extras in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let prevExtras = self.lastHIDExtras
                    self.lastHIDExtras = extras
                    let label = Self.describeExtraButtonChange(from: prevExtras, to: extras)
                    let targetID = self.matchingControllerID(forProductName: productName) ?? self.activeControllerID ?? productName
                    let baseGC = self.lastGCSnapshotByID[targetID] ?? GamepadSnapshot()
                    let prevMerged = self.mergedSnapshot(gc: baseGC, hid: prevExtras)
                    let merged = self.mergedSnapshot(gc: baseGC, hid: extras)
                    let name = self.connectedControllers.first(where: { $0.id == targetID })?.name ?? productName
                    self.handleSnapshot(merged, previousOverride: prevMerged, controllerID: targetID, controllerName: name, description: label)
                }
            },
            onGyroUpdate: { [weak self] _, sample in
                Task { @MainActor [weak self] in
                    guard let self,
                          self.infuseGyroMouseEnabled,
                          NSWorkspace.shared.frontmostApplication?.bundleIdentifier == AccessibilityControlService.infuseBundleID else {
                        return
                    }
                    self.onGyroMotion?(sample)
                }
            }
        )
        monitor.setGyroReportingEnabled(infuseGyroMouseEnabled)
        monitor.start()
        hidBatteryMonitor = monitor
    }

    private func mergedSnapshot(gc: GamepadSnapshot, hid: HIDExtraButtonsState) -> GamepadSnapshot {
        var merged = gc
        merged.buttonL4 = merged.buttonL4 || hid.l4
        merged.buttonR4 = merged.buttonR4 || hid.r4
        merged.buttonPL = merged.buttonPL || hid.pl
        merged.buttonPR = merged.buttonPR || hid.pr
        merged.buttonShare = merged.buttonShare || hid.share
        merged.buttonHome = merged.buttonHome || hid.home
        return merged
    }

    private static func describeExtraButtonChange(
        from previous: HIDExtraButtonsState,
        to current: HIDExtraButtonsState
    ) -> String? {
        if !previous.l4 && current.l4 { return "Botón L4 pulsado (HID)" }
        if !previous.r4 && current.r4 { return "Botón R4 pulsado (HID)" }
        if !previous.pl && current.pl { return "Palanca PL pulsada (HID)" }
        if !previous.pr && current.pr { return "Palanca PR pulsada (HID)" }
        if !previous.share && current.share { return "Botón Square pulsado (HID)" }
        if !previous.home && current.home { return "Botón Home pulsado (HID)" }
        return nil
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

    private nonisolated static func normalizeProductKey(_ raw: String?) -> String {
        (raw ?? "")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    private static func controllerIdentifier(for controller: GCController) -> String {
        let ptr = Unmanaged.passUnretained(controller).toOpaque()
        return "\(ptr)-\(controller.vendorName ?? "unknown")"
    }

    private func matchingControllerID(forProductName productName: String) -> String? {
        let key = Self.normalizeProductKey(productName)
        guard key.count >= 3 else { return nil }
        return connectedControllers.first(where: {
            let ck = Self.normalizeProductKey($0.name)
            return ck == key || ck.contains(key) || key.contains(ck)
        })?.id
    }

    private func isControllerWired(_ controller: GCController) -> Bool {
        if controller.isAttachedToDevice { return true }
        let vendorKey = Self.normalizeProductKey(controller.vendorName)
        guard vendorKey.count >= 3 else { return false }
        if let exact = hidWiredByProduct[vendorKey] { return exact }
        if let partial = hidWiredByProduct.first(where: { $0.key.contains(vendorKey) || vendorKey.contains($0.key) }) {
            return partial.value
        }
        return false
    }

    private func batteryStatus(for controller: GCController, isWired: Bool) -> ControllerBatteryStatus? {
        // 1. Fuente nativa de macOS (DualSense, DualShock 4, Xbox Series S/X, Switch Pro)
        if let battery = controller.battery {
            let level = battery.batteryLevel
            let hasValidReading = battery.batteryState != .unknown && level > 0
            if hasValidReading {
                let isCharging = battery.batteryState == .charging
                // Si está por cable y no reporta carga activa ni batería real, omitir lectura fantasma
                if !isWired || isCharging || battery.batteryState == .full {
                    return ControllerBatteryStatus(
                        level: max(0, min(1, level)),
                        isCharging: isCharging,
                        isFull: battery.batteryState == .full
                    )
                }
                return ControllerBatteryStatus(
                    level: max(0, min(1, level)),
                    isCharging: false,
                    isFull: false
                )
            }
        }

        // 2. Respaldo HID pasivo estrictamente emparejado por nombre (nunca asignar la batería de otro mando)
        let vendorKey = Self.normalizeProductKey(controller.vendorName)
        guard vendorKey.count >= 3 else { return nil }
        if let exact = hidBatteriesByProduct[vendorKey] {
            return exact
        }
        if let partial = hidBatteriesByProduct.first(where: { $0.key.contains(vendorKey) || vendorKey.contains($0.key) }) {
            return partial.value
        }
        return nil
    }

    func refreshActiveBattery() {
        let controllers = GCController.controllers()
        guard !controllers.isEmpty else {
            activeControllerBattery = nil
            return
        }

        var batteryByID: [String: ControllerBatteryStatus?] = [:]
        var wiredByID: [String: Bool] = [:]
        for controller in controllers {
            let id = Self.controllerIdentifier(for: controller)
            let wired = isControllerWired(controller)
            wiredByID[id] = wired
            batteryByID[id] = batteryStatus(for: controller, isWired: wired)
        }

        var updated = connectedControllers
        var changed = false
        for idx in updated.indices {
            let id = updated[idx].id
            let newWired = wiredByID[id] ?? updated[idx].isWired
            let newBattery = batteryByID[id] ?? nil
            if updated[idx].isWired != newWired || updated[idx].battery != newBattery {
                updated[idx].isWired = newWired
                updated[idx].battery = newBattery
                changed = true
            }
        }
        if changed {
            connectedControllers = updated
        }

        let targetID = activeControllerID ?? updated.first?.id
        activeControllerBattery = targetID.flatMap { id in updated.first(where: { $0.id == id })?.battery }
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
        let activeIDs = Set(controllers.map { Self.controllerIdentifier(for: $0) })
        lastGCSnapshotByID = lastGCSnapshotByID.filter { activeIDs.contains($0.key) }

        connectedControllers = controllers.map { controller in
            let id = Self.controllerIdentifier(for: controller)
            let extras = Self.inspectExtraInputs(on: controller)
            let profileType = String(describing: type(of: controller.physicalInputProfile))
            let buttonCount = controller.input.buttons.count
            let wired = isControllerWired(controller)
            let battery = batteryStatus(for: controller, isWired: wired)
            return ConnectedGamepadInfo(
                id: id,
                name: Self.resolvedDisplayName(for: controller),
                category: controller.productCategory,
                profileType: profileType,
                detectedExtras: extras,
                totalButtonCount: buttonCount,
                battery: battery,
                isWired: wired
            )
        }

        if let current = connectedControllers.first(where: { $0.id == activeControllerID }) ?? connectedControllers.first {
            let previousName = activeControllerName
            activeControllerID = current.id
            activeControllerName = current.name
            activeControllerBattery = current.battery
            detectedExtraInputs = current.detectedExtras
            activeProfileSummary = "\(current.profileType) · \(current.totalButtonCount) botones reportados por macOS"
            if previousName != current.name {
                onActiveControllerChanged?(current.name)
            }
        } else {
            activeControllerID = nil
            activeControllerName = "Ninguno"
            activeProfileSummary = "Sin mando"
            activeControllerBattery = nil
            detectedExtraInputs = []
            state = GamepadSnapshot()
            previousState = GamepadSnapshot()
            lastGCSnapshotByID.removeAll()
            lastHIDExtras = HIDExtraButtonsState()
            cancelConfirmHold()
            cancelDirectionRepeat()
            cancelGlobalReturnChord()
            cancelBindingRepeat()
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
        let controllerID = Self.controllerIdentifier(for: controller)
        let controllerName = controller.vendorName ?? "Mando genérico"
        let liveInput = controller.input

        controller.extendedGamepad?.valueChangedHandler = nil
        controller.physicalInputProfile.valueDidChangeHandler = nil

        liveInput.elementValueDidChangeHandler = { [weak self] physicalInput, element in
            let snapshot = Self.makeSnapshot(from: physicalInput)
            let description = Self.describe(element: element, in: physicalInput)

            Task { @MainActor [weak self] in
                guard let self else { return }
                let previousForThis = self.lastGCSnapshotByID[controllerID] ?? GamepadSnapshot()
                self.lastGCSnapshotByID[controllerID] = snapshot
                let shouldMergeHID = controllerName.localizedCaseInsensitiveContains("8bitdo") || self.connectedControllers.count <= 1
                let merged = shouldMergeHID ? self.mergedSnapshot(gc: snapshot, hid: self.lastHIDExtras) : snapshot
                self.handleSnapshot(
                    merged,
                    previousOverride: shouldMergeHID ? self.mergedSnapshot(gc: previousForThis, hid: self.lastHIDExtras) : previousForThis,
                    controllerID: controllerID,
                    controllerName: controllerName,
                    description: description
                )
            }
        }
    }

    private func handleSnapshot(
        _ snapshot: GamepadSnapshot,
        previousOverride: GamepadSnapshot? = nil,
        controllerID: String,
        controllerName: String,
        description: String?
    ) {
        let previous = previousOverride ?? previousState
        if activeControllerID != controllerID && hasMeaningfulInput(from: previous, to: snapshot) {
            activeControllerID = controllerID
            activeControllerName = controllerName
            activeControllerBattery = connectedControllers.first(where: { $0.id == controllerID })?.battery
            onActiveControllerChanged?(controllerName)
        } else if activeControllerID == nil {
            activeControllerID = controllerID
            activeControllerName = controllerName
        }
        state = snapshot
        previousState = snapshot

        if let description {
            appendLog("\(controllerName): \(description)")
        }

        // 1. Modo «Grabar macro» (captura combinación simultánea en vivo)
        if NSApplication.shared.isActive, let macroCapture = onCaptureMacroKeys {
            let pressed = Set(MacroTriggerKey.allCases.filter { isMacroKeyPressed($0, in: snapshot, ignoreHomeGate: true) })
            if !pressed.isEmpty {
                macroCapture(pressed)
            }
            return
        }

        // 1b. Modo «Detectar botón» en la pantalla de configuración estilo Yuzu
        if NSApplication.shared.isActive, let captureHandler = onCapturePhysicalButton {
            for button in MappableControllerButton.singlePhysicalButtons {
                let wasPressed = isPhysicalButtonPressed(button, in: previous, ignoreHomeGate: true)
                let isPressed = isPhysicalButtonPressed(button, in: snapshot, ignoreHomeGate: true)
                if !wasPressed && isPressed {
                    captureHandler(button)
                    return
                }
            }
            return
        }

        // 2. Menú Rápido flotante superpuesto sobre cualquier app externa o sobre Slumber.
        // Permite seguir usando atajos físicos de volumen/brillo (p. ej. L4/R4/PL/PR) para ver las barras moverse en vivo.
        if isQuickMenuActive {
            let consumed = processQuickMenuLevelBindings(from: previous, to: snapshot)
            emitButtonEdges(from: previous, to: snapshot, target: .quickMenu, skipping: consumed)
            updateDirectionalNavigation(with: snapshot, target: .quickMenu)
            return
        }

        // 3. Recuperación automática de foco si macOS volvió al Space de Slumber a pantalla completa
        // tras cerrar una app externa pero dejó `isActive == false` (p. ej. foco nominal en Finder/Xcode).
        var isSlumberActive = NSApplication.shared.isActive
        if !isSlumberActive && isSlumberFullscreenVisiblyOnScreen() && hasMeaningfulInput(from: previous, to: snapshot) {
            isSlumberActive = true
            onRequestAutoActivateSlumber?()
        }

        // 4. Acciones globales / por app remapeadas (devuelven qué botones se consumieron para evitar doble disparo).
        let (consumedByCombo, consumedButtons) = processCustomBindings(
            from: previous,
            to: snapshot,
            isSlumberActive: isSlumberActive
        )

        if !isSlumberActive {
            updateGlobalReturnChord(with: snapshot)

            // Atajo global View (-) + Y para forzar/salir de pantalla completa en cualquier app no-Steam
            if isGlobalReturnChordEnabled && snapshot.buttonOptions && !previous.buttonY && snapshot.buttonY {
                onGlobalToggleFullScreen?()
                return
            }

            if isBackgroundForwardingEnabled {
                onBackgroundSnapshot?(snapshot)
                // Evita disparar acciones sueltas mientras se mantiene View (-) para combos globales
                if !snapshot.buttonOptions && !consumedByCombo {
                    emitButtonEdges(from: previous, to: snapshot, target: .background, skipping: consumedButtons)
                    updateDirectionalNavigation(with: snapshot, target: .background)
                } else {
                    cancelDirectionRepeat()
                }
            } else {
                cancelDirectionRepeat()
            }
            return
        }

        cancelGlobalReturnChord()
        emitButtonEdges(from: previous, to: snapshot, target: .foreground, skipping: consumedButtons)
        if !consumedByCombo {
            updateDirectionalNavigation(with: snapshot, target: .foreground)
        } else {
            cancelDirectionRepeat()
        }
    }

    private func isSlumberFullscreenVisiblyOnScreen() -> Bool {
        guard let window = NSApplication.shared.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) }) else {
            return false
        }
        let isEdgeToEdge: Bool = {
            guard let screen = window.screen ?? NSScreen.main else { return false }
            return window.frame.width >= screen.frame.width - 2
                && window.frame.height >= screen.frame.height - 48
        }()
        return window.isVisible
            && (window.styleMask.contains(.fullScreen) || isEdgeToEdge)
            && window.isOnActiveSpace
            && window.occlusionState.contains(.visible)
    }

    private static func resolvedDisplayName(for controller: GCController) -> String {
        let rawVendor = controller.vendorName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let genericNames: Set<String> = [
            "", "controller", "generic controller", "game controller", "wireless controller", "gamepad"
        ]
        if !genericNames.contains(rawVendor.lowercased()) {
            return rawVendor
        }
        if controller.extendedGamepad is GCXboxGamepad {
            return "Xbox"
        }
        if controller.extendedGamepad is GCDualSenseGamepad {
            return "DualSense"
        }
        if controller.extendedGamepad is GCDualShockGamepad {
            return "DualShock 4"
        }
        let category = controller.productCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !genericNames.contains(category.lowercased()) {
            return category
        }
        return "Mando"
    }

    private func hasMeaningfulInput(from previous: GamepadSnapshot, to current: GamepadSnapshot) -> Bool {
        if (!previous.buttonA && current.buttonA)
            || (!previous.buttonB && current.buttonB)
            || (!previous.buttonX && current.buttonX)
            || (!previous.buttonY && current.buttonY)
            || (!previous.leftShoulder && current.leftShoulder)
            || (!previous.rightShoulder && current.rightShoulder)
            || (!previous.buttonMenu && current.buttonMenu)
            || (!previous.buttonOptions && current.buttonOptions)
            || (!previous.buttonHome && current.buttonHome)
            || (!previous.leftStickClick && current.leftStickClick)
            || (!previous.rightStickClick && current.rightStickClick)
            || (!previous.buttonL4 && current.buttonL4)
            || (!previous.buttonR4 && current.buttonR4)
            || (!previous.buttonPL && current.buttonPL)
            || (!previous.buttonPR && current.buttonPR) {
            return true
        }
        return resolveDirection(from: current) != nil
    }

    private func isPhysicalButtonPressed(
        _ button: MappableControllerButton,
        in snapshot: GamepadSnapshot,
        ignoreHomeGate: Bool = false
    ) -> Bool {
        switch button {
        case .lb: snapshot.leftShoulder
        case .lt: snapshot.leftTrigger > 0.55
        case .l4: snapshot.buttonL4
        case .rb: snapshot.rightShoulder
        case .rt: snapshot.rightTrigger > 0.55
        case .r4: snapshot.buttonR4
        case .l3: snapshot.leftStickClick
        case .r3: snapshot.rightStickClick
        case .pl: snapshot.buttonPL
        case .pr: snapshot.buttonPR
        case .view: snapshot.buttonOptions
        case .home: (ignoreHomeGate || captureHomeButton) && snapshot.buttonHome
        case .menu: snapshot.buttonMenu
        case .square: snapshot.buttonShare
        case .y: snapshot.buttonY
        case .x: snapshot.buttonX
        case .b: snapshot.buttonB
        case .a: snapshot.buttonA
        }
    }

    private func isMacroKeyPressed(
        _ key: MacroTriggerKey,
        in snapshot: GamepadSnapshot,
        ignoreHomeGate: Bool = false
    ) -> Bool {
        if let button = key.mappableButton {
            return isPhysicalButtonPressed(button, in: snapshot, ignoreHomeGate: ignoreHomeGate)
        }
        switch key {
        case .dpadUp: return snapshot.dpadUp
        case .dpadDown: return snapshot.dpadDown
        case .dpadLeft: return snapshot.dpadLeft
        case .dpadRight: return snapshot.dpadRight
        default: return false
        }
    }

    private func processQuickMenuLevelBindings(
        from previous: GamepadSnapshot,
        to current: GamepadSnapshot
    ) -> Set<MappableControllerButton> {
        let scopeKey = activeBindingScopeProvider?() ?? ControllerBindingScope.globalKey
        let effectiveBindings = currentProfile.effectiveBindings(forScopeKey: scopeKey)
        var consumed: Set<MappableControllerButton> = []
        let reserved: Set<MappableControllerButton> = [.a, .b, .menu]

        for button in MappableControllerButton.allCases where !reserved.contains(button) {
            guard let action = effectiveBindings[button.rawValue], action.isQuickLevelControl else { continue }
            let wasPressed = isPhysicalButtonPressed(button, in: previous)
            let isPressed = isPhysicalButtonPressed(button, in: current)
            if isPressed {
                consumed.insert(button)
            }
            if !wasPressed && isPressed {
                onSystemAction?(action)
                if action.supportsHoldRepeat {
                    startBindingRepeat(for: button, action: action)
                }
            } else if wasPressed && !isPressed && repeatingBindingButton == button {
                cancelBindingRepeat()
            }
        }
        return consumed
    }

    private func processCustomBindings(
        from previous: GamepadSnapshot,
        to current: GamepadSnapshot,
        isSlumberActive: Bool
    ) -> (consumedDirection: Bool, consumedButtons: Set<MappableControllerButton>) {
        guard isGlobalReturnChordEnabled, !isControllerTesterActive else {
            cancelBindingRepeat()
            return (false, [])
        }

        let scopeKey = activeBindingScopeProvider?() ?? ControllerBindingScope.globalKey
        let effectiveBindings = currentProfile.effectiveBindings(forScopeKey: scopeKey)
        let inSlumberMenus = isSlumberActive && isInSlumberNavigationMenu

        var consumedDirection = false
        var consumedButtons: Set<MappableControllerButton> = []

        // 1. Evaluar primero macros personalizadas (combos de 2–3 botones) para darles prioridad sobre botones sueltos.
        let macros = currentProfile.activeMacros(forScopeKey: scopeKey)
            .sorted { $0.keys.count > $1.keys.count }
        for macro in macros {
            guard !macro.keys.isEmpty, macro.action != .none else { continue }
            if macro.action.isSlumberMenuOnly && !inSlumberMenus { continue }
            if !macro.action.isAvailable(inScopeKey: scopeKey) { continue }

            let wasAllPressed = macro.keys.allSatisfy { isMacroKeyPressed($0, in: previous) }
            let isAllPressed = macro.keys.allSatisfy { isMacroKeyPressed($0, in: current) }

            if isAllPressed {
                for key in macro.keys {
                    if let btn = key.mappableButton {
                        consumedButtons.insert(btn)
                    }
                    if key.isDPad {
                        consumedDirection = true
                    }
                }
            }

            if !wasAllPressed && isAllPressed {
                if macro.requiresHold {
                    startMacroHold(macro)
                } else {
                    onSystemAction?(macro.action)
                    if macro.action.supportsHoldRepeat {
                        startMacroRepeat(macro)
                    }
                }
            } else if wasAllPressed && !isAllPressed {
                if holdingMacroID == macro.id { cancelMacroHold() }
                if repeatingMacroID == macro.id { cancelMacroRepeat() }
            }
        }

        // 2. Evaluar botones individuales remapeados (omitiendo los ya consumidos por una macro activa).
        for button in MappableControllerButton.allCases {
            if consumedButtons.contains(button) {
                continue
            }
            // Protege A y B dentro de los menús propios de Slumber para no quedarse sin poder confirmar/salir.
            if inSlumberMenus && (button == .a || button == .b) {
                continue
            }
            // En la consola nativa de Spotify, reserva navegación y transporte (X, Y, LB, RB, LT, RT, R3) sin chocar con atajos globales.
            if isSpotifyConsoleActive && !isQuickMenuActive && [.a, .b, .x, .y, .lb, .rb, .lt, .rt, .r3].contains(button) {
                continue
            }

            // Si en una app (YouTube TV, Infuse, Plex HTPC…) el usuario desactivó explícitamente un botón
            // (distinto de A/B), lo consumimos para que tampoco dispare el comportamiento por defecto de esa app.
            if scopeKey != ControllerBindingScope.globalKey,
               button != .a && button != .b,
               currentProfile.perAppBindings[scopeKey]?[button.rawValue] == SystemControlAction.none {
                if isPhysicalButtonPressed(button, in: current) {
                    consumedButtons.insert(button)
                }
                continue
            }

            let action = effectiveBindings[button.rawValue] ?? .none
            guard action != .none else { continue }

            // Las acciones propias de una app (YouTube / Infuse / Plex HTPC) solo se disparan en su ámbito.
            if !action.isAvailable(inScopeKey: scopeKey) {
                continue
            }

            // Las acciones exclusivas de menús de Slumber (Abrir Ajustes, Opciones de app, Paleta…)
            // no roban botones cuando el usuario está dentro de YouTube TV, Infuse o Plex HTPC.
            if action.isSlumberMenuOnly && !inSlumberMenus {
                continue
            }

            // En YouTube TV / apps externas, mientras se mantiene View + Menú para volver al Hub, no disparar acciones sueltas.
            if !isSlumberActive && (button == .view || button == .menu) && current.buttonOptions && current.buttonMenu {
                continue
            }

            let wasPressed = isPhysicalButtonPressed(button, in: previous)
            let isPressed = isPhysicalButtonPressed(button, in: current)

            if isPressed {
                consumedButtons.insert(button)
            }

            if !wasPressed && isPressed {
                onSystemAction?(action)
                if action.supportsHoldRepeat {
                    startBindingRepeat(for: button, action: action)
                }
            } else if wasPressed && !isPressed && repeatingBindingButton == button {
                cancelBindingRepeat()
            }
        }

        return (consumedDirection, consumedButtons)
    }

    private func startMacroHold(_ macro: ControllerMacro) {
        cancelMacroHold()
        holdingMacroID = macro.id
        macroHoldTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self,
                  !Task.isCancelled,
                  self.isGlobalReturnChordEnabled,
                  !self.isControllerTesterActive,
                  self.holdingMacroID == macro.id,
                  macro.keys.allSatisfy({ self.isMacroKeyPressed($0, in: self.state) }) else {
                return
            }
            self.macroHoldTask = nil
            self.holdingMacroID = nil
            self.onSystemAction?(macro.action)
        }
    }

    private func startMacroRepeat(_ macro: ControllerMacro) {
        cancelMacroRepeat()
        repeatingMacroID = macro.id
        macroRepeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(320))
            while !Task.isCancelled {
                guard let self,
                      self.isGlobalReturnChordEnabled,
                      !self.isControllerTesterActive,
                      self.repeatingMacroID == macro.id,
                      macro.keys.allSatisfy({ self.isMacroKeyPressed($0, in: self.state) }) else {
                    break
                }
                self.onSystemAction?(macro.action)
                try? await Task.sleep(for: .milliseconds(115))
            }
        }
    }

    private func cancelMacroHold() {
        macroHoldTask?.cancel()
        macroHoldTask = nil
        holdingMacroID = nil
    }

    private func cancelMacroRepeat() {
        macroRepeatTask?.cancel()
        macroRepeatTask = nil
        repeatingMacroID = nil
    }

    private func startBindingRepeat(for button: MappableControllerButton, action: SystemControlAction) {
        cancelBindingRepeat()
        repeatingBindingButton = button
        bindingRepeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(320))
            while !Task.isCancelled {
                guard let self,
                      self.isGlobalReturnChordEnabled,
                      !self.isControllerTesterActive,
                      self.repeatingBindingButton == button,
                      self.isPhysicalButtonPressed(button, in: self.state) else {
                    break
                }
                self.onSystemAction?(action)
                try? await Task.sleep(for: .milliseconds(115))
            }
        }
    }

    private func cancelBindingRepeat() {
        bindingRepeatTask?.cancel()
        bindingRepeatTask = nil
        repeatingBindingButton = nil
        cancelMacroHold()
        cancelMacroRepeat()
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

    private enum EmitTarget {
        case foreground
        case background
        case quickMenu
    }

    private func startConfirmHold() {
        cancelConfirmHold()
        confirmLongPressFired = false
        confirmHoldTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self,
                  !Task.isCancelled,
                  self.isHubConfirmLongPressEnabled,
                  self.state.buttonA else {
                return
            }
            self.confirmHoldTask = nil
            self.confirmLongPressFired = true
            self.onConfirmLongPress?()
        }
    }

    private func cancelConfirmHold() {
        confirmHoldTask?.cancel()
        confirmHoldTask = nil
    }

    private func emitButtonEdges(
        from previous: GamepadSnapshot,
        to current: GamepadSnapshot,
        target: EmitTarget,
        skipping consumed: Set<MappableControllerButton>
    ) {
        if !consumed.contains(.a) {
            if target == .foreground && isHubConfirmLongPressEnabled {
                if !previous.buttonA && current.buttonA {
                    startConfirmHold()
                } else if previous.buttonA && !current.buttonA {
                    let wasLongPress = confirmLongPressFired
                    cancelConfirmHold()
                    confirmLongPressFired = false
                    if !wasLongPress {
                        emit(.confirm, target: target)
                    }
                }
            } else if !previous.buttonA && current.buttonA {
                emit(.confirm, target: target)
            }
        }
        if !consumed.contains(.b) && !previous.buttonB && current.buttonB { emit(.back, target: target) }
        if !consumed.contains(.x) && !previous.buttonX && current.buttonX { emit(.secondary, target: target) }
        if !consumed.contains(.y) && !previous.buttonY && current.buttonY { emit(.tertiary, target: target) }
        if !consumed.contains(.lb) && !previous.leftShoulder && current.leftShoulder { emit(.leftShoulder, target: target) }
        if !consumed.contains(.rb) && !previous.rightShoulder && current.rightShoulder { emit(.rightShoulder, target: target) }
        if !consumed.contains(.lt) && previous.leftTrigger <= 0.55 && current.leftTrigger > 0.55 { emit(.leftTrigger, target: target) }
        if !consumed.contains(.rt) && previous.rightTrigger <= 0.55 && current.rightTrigger > 0.55 { emit(.rightTrigger, target: target) }
        if !consumed.contains(.r3) && !previous.rightStickClick && current.rightStickClick { emit(.rightStickClick, target: target) }
        if !consumed.contains(.menu) && !previous.buttonMenu && current.buttonMenu { emit(.menu, target: target) }
        if !consumed.contains(.view) && !previous.buttonOptions && current.buttonOptions { emit(.options, target: target) }
        if !consumed.contains(.home) && !previous.buttonHome && current.buttonHome { emit(.home, target: target) }
        if !consumed.contains(.square) && !previous.buttonShare && current.buttonShare { emit(.share, target: target) }
        if !previous.buttonProfile && current.buttonProfile { emit(.profile, target: target) }
        if !consumed.contains(.l4) && !previous.buttonL4 && current.buttonL4 { emit(.l4, target: target) }
        if !consumed.contains(.r4) && !previous.buttonR4 && current.buttonR4 { emit(.r4, target: target) }
        if !consumed.contains(.pl) && !previous.buttonPL && current.buttonPL { emit(.pl, target: target) }
        if !consumed.contains(.pr) && !previous.buttonPR && current.buttonPR { emit(.pr, target: target) }
    }

    private func updateDirectionalNavigation(with snapshot: GamepadSnapshot, target: EmitTarget) {
        let nextDirection = resolveDirection(from: snapshot)
        guard nextDirection != activeDirection else { return }

        cancelDirectionRepeat()
        activeDirection = nextDirection

        guard let nextDirection else { return }
        emit(nextDirection.action, target: target)

        directionRepeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(340))
            while !Task.isCancelled {
                guard let self,
                      self.activeDirection == nextDirection else {
                    break
                }
                switch target {
                case .quickMenu:
                    guard self.isQuickMenuActive else { return }
                case .background:
                    guard !NSApplication.shared.isActive, !self.isQuickMenuActive, self.isBackgroundForwardingEnabled else { return }
                case .foreground:
                    guard !self.isQuickMenuActive, (NSApplication.shared.isActive || self.isSlumberFullscreenVisiblyOnScreen()) else { return }
                }
                self.emit(nextDirection.action, target: target)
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

    private func emit(_ action: GamepadAction, target: EmitTarget) {
        switch target {
        case .quickMenu:
            onQuickMenuAction?(action)
        case .background:
            onBackgroundAction?(action)
        case .foreground:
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
