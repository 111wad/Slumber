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

// Additional buttons (8BitDo Ultimate 2 and advanced controllers)
    var buttonShare = false // Square
var buttonProfile = false // Profile (usually hardware on 8BitDo; captured if exposed by the firmware)
    var buttonL4 = false
    var buttonR4 = false
    var buttonPL = false
    var buttonPR = false
    /// DualSense and DualShock 4. Only the 3D viewer uses it.
    var buttonTouchpad = false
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
    /// This connection. The controller itself is `identity`.
    let id: String
    /// The name the user gave it, or its model's.
    let name: String
    let identity: ControllerIdentity
    /// Its settings in `ControllerProfileStore`.
    let profileID: String
    var battery: ControllerBatteryStatus? = nil
    var isWired: Bool = false
    /// Button labels for this controller (Xbox for anything that is not a PlayStation controller).
    var glyphStyle: ControllerGlyphStyle = .xbox

    /// Compact name intended to show 2 or 3 controllers side by side without overcrowding the top bar.
    var shortName: String { compactName + numberSuffix }

    /// Ultra-compact name when there are 3 or more controllers (or the top bar lacks space).
    var ultraShortName: String {
        let base = compactName
        if base.count <= 10 { return base + numberSuffix }
        if let firstWord = base.split(separator: " ").first, firstWord.count >= 3 {
            let word = String(firstWord)
            return (word.count > 10 ? "\(word.prefix(9))…" : word) + numberSuffix
        }
        return "\(base.prefix(9))…" + numberSuffix
    }

    /// The " (2)" of the second controller with the same name. It is never cut, or both would look the same.
    private var numberSuffix: String {
        name.range(of: #" \(\d+\)$"#, options: .regularExpression).map { String(name[$0]) } ?? ""
    }

    private var compactName: String {
        let base = String(name.dropLast(numberSuffix.count))
        var cleaned = base
            .replacingOccurrences(of: " Wireless Controller", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " Controller", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " Wireless", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { cleaned = base }
        return cleaned.count > 18 ? "\(cleaned.prefix(16))…" : cleaned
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

/// What the controller's Home button does while Steam owns the controller (Big Picture or a game Steam launched).
nonisolated enum SteamHomeButtonBehavior: String, CaseIterable, Codable, Sendable {
    /// Every Home press returns to Slumber's Hub, also with Steam in front.
    case returnToSlumber
    /// A short press stays in Steam (its Guide menu). Holding Home, or pressing it while Steam is minimized or
    /// hidden, returns to Slumber.
    case steamFirst

    var label: String {
        switch self {
        case .returnToSlumber: "Slumber"
        case .steamFirst: tr("Steam (hold to return)", "Steam (mantén para volver)")
        }
    }

    var next: SteamHomeButtonBehavior {
        self == .returnToSlumber ? .steamFirst : .returnToSlumber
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
    /// What the controller in use is doing.
    var state = GamepadSnapshot()
    var eventLog: [String] = []

    /// The controller in use: the last one that pressed something.
    var activeController: ConnectedGamepadInfo? {
        connectedControllers.first { $0.id == activeControllerID }
    }

    /// Callback for discrete navigation actions (only fires when the app is in the foreground).
    @ObservationIgnored var onAction: ((GamepadAction) -> Void)?

    /// When `true` (in the unoccupied Hub), holding `A` for ~0.45 s enters app organization mode (mobile-style),
    /// while a short press opens the app on release.
    var isHubConfirmLongPressEnabled: Bool = false {
        didSet {
            if !isHubConfirmLongPressEnabled {
                sessions.forEach { $0.cancelConfirmHold() }
            }
        }
    }

    /// While an app is being moved on the Hub, `Y` pins it instead of running its assigned shortcut.
    @ObservationIgnored var isHubReordering = false
    /// Y quits the app in its Options, instead of running its shortcut.
    @ObservationIgnored var isShowingAppOptions = false
    /// In the 3D models panel, X deletes instead of doing what it has assigned.
    @ObservationIgnored var isShowingControllerModels = false

    /// Callback when holding `A` in the Hub to enter organization mode (as on mobile devices/Apple TV).
    @ObservationIgnored var onConfirmLongPress: (() -> Void)?

    /// Callback for translating buttons/D-pad input in the background when a controlled app (Infuse) is in front.
    @ObservationIgnored var onBackgroundAction: ((GamepadAction) -> Void)?

    /// Continuous background snapshot callback (used by Infuse's rescue pointer). All the controllers count as one.
    @ObservationIgnored var onBackgroundSnapshot: ((GamepadSnapshot) -> Void)?

    /// Raw gyro callback, used for the optional Infuse pointer on the 8BitDo Ultimate 2.
    @ObservationIgnored var onGyroMotion: ((HIDGyroMotionSample?) -> Void)?

    @ObservationIgnored var infuseGyroMouseEnabled = false {
        didSet {
            hidBatteryMonitor?.setGyroReportingEnabled(infuseGyroMouseEnabled)
        }
    }



    /// Global callback when the user presses a remapped button or combo (volume, brightness, media controls, etc.).
    @ObservationIgnored var onSystemAction: ((SystemControlAction) -> Void)?

    /// Active while the floating Quick Menu (`NSPanel`) is overlaid (including over external apps).
    var isQuickMenuActive: Bool = false {
        didSet {
            for session in sessions {
                session.cancelBindingRepeat()
                session.cancelDirectionRepeat()
            }
        }
    }

    /// Dedicated callback for navigating the floating Quick Menu (also works in the background over external apps).
    @ObservationIgnored var onQuickMenuAction: ((GamepadAction) -> Void)?

    /// Called when Slumber's full-screen window already fills the visible display
    /// after closing an external app, but macOS left focus on Finder/Xcode.
    @ObservationIgnored var onRequestAutoActivateSlumber: (() -> Void)?

    /// Returns the active scope key (`global`, `app.youtube`, `com.firecore.infuse`, etc.) to resolve per-app overrides.
    @ObservationIgnored var activeBindingScopeProvider: (() -> String)?

    /// If `true`, Slumber is in one of its menus (Hub/Settings/Packages/Quick Menu) and `A`/`B` are protected to avoid blocking navigation.
    var isInSlumberNavigationMenu: Bool = true


    /// If set (Yuzu-style "Detect Button" mode), the next physical press returns the button without navigating.
    @ObservationIgnored var onCapturePhysicalButton: ((MappableControllerButton) -> Void)?

    /// If set ("Record Macro" mode), provides the set of buttons currently held on the controller in real time.
    @ObservationIgnored var onCaptureMacroKeys: ((Set<MacroTriggerKey>) -> Void)?

    /// Automatically disabled during strict passthrough (Steam Big Picture) to avoid interfering with games.
    var areShortcutsEnabled: Bool = true {
        didSet {
            if !areShortcutsEnabled {
                sessions.forEach { $0.cancelBindingRepeat() }
            }
        }
    }

    /// Active while the user is in the 3D Viewer so L4/R4/PL/PR can be tested without triggering volume/brightness.
    var isControllerTesterActive: Bool = false {
        didSet {
            if isControllerTesterActive {
                sessions.forEach { $0.cancelBindingRepeat() }
            }
        }
    }

    /// Only active when Infuse is in the foreground to translate controller input into keyboard shortcuts and rescue-mouse input.
    var isBackgroundForwardingEnabled: Bool = false

    /// Asks macOS to disable the Home button system gesture (Apple Games) so it can be used in Slumber.
    var captureHomeButton: Bool = false {
        didSet {
            reapplySystemGesturePreferences()
            refreshSteamHomeWatcher()
        }
    }

    /// What Home does during a Steam session (see `SteamHomeButtonBehavior`).
    var steamHomeButtonBehavior: SteamHomeButtonBehavior = .returnToSlumber {
        didSet {
            cancelSteamHomeHold()
        }
    }

    /// Whether Steam (or a game it launched) is in front with a window on screen.
    /// `false` when Steam is minimized or hidden and the desktop is in front.
    @ObservationIgnored var isSteamVisibleInFront: (() -> Bool)?

    /// Called when Home is used to leave a Steam session and go back to Slumber's Hub.
    @ObservationIgnored var onSteamHomeReturn: (() -> Void)?

    /// Gives the settings of each connected controller, in the same order.
    @ObservationIgnored var profilesProvider: (([ControllerIdentity]) -> [ControllerProfile])?

    /// Called with the settings of the controller in use when it may have changed. `nil`: none is connected.
    @ObservationIgnored var onActiveProfileChanged: ((String?) -> Void)?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// The connected controllers, in GameController's order.
    @ObservationIgnored private var sessions: [ControllerSession] = []
    private(set) var activeControllerID: String? {
        didSet {
            if oldValue != activeControllerID {
                syncControllerLayout()
                // The gyro of the previous one could be moving the pointer.
                onGyroMotion?(nil)
            }
        }
    }
    @ObservationIgnored private var hardware: [ControllerHardware] = []
    /// Which HID device is each session, for the ones that are certain.
    @ObservationIgnored private var knownDevices: [String: UInt64] = [:]
    /// Addresses read from the controllers themselves (`ControllerHardware.addressReportID`), and which ones already answered.
    @ObservationIgnored private var deviceAddresses: [UInt64: String] = [:]
    @ObservationIgnored private var answeredDevices: Set<UInt64> = []
    @ObservationIgnored private var addressTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var batteryPollingTask: Task<Void, Never>?
    @ObservationIgnored private var wirelessDiscoveryStopTask: Task<Void, Never>?
    @ObservationIgnored private var hidBatteryMonitor: HIDBatteryMonitor?
    @ObservationIgnored private var hidBatteries: [UInt64: ControllerBatteryStatus] = [:]
    @ObservationIgnored private var isSteamPassthroughActive = false
    @ObservationIgnored private var isControllerInputSuspended = false
    @ObservationIgnored private let backgroundMonitoringPreferenceBeforeSlumber = GCController.shouldMonitorBackgroundEvents
    @ObservationIgnored private var gesturePreferenceSnapshots: [String: [SystemGesturePreferenceSnapshot]] = [:]
    @ObservationIgnored private var terminationObserver: NSObjectProtocol?
    @ObservationIgnored private var isSteamHomeWatcherInstalled = false
    /// Passive HID reader for controllers whose Home only shows up in raw reports (8BitDo), during Steam sessions.
    @ObservationIgnored private var steamHomeHIDMonitor: HIDBatteryMonitor?
    /// Home gesture state to put back when the Steam watcher is removed.
    @ObservationIgnored private var steamHomeGestureRestore: [(button: GCControllerButtonInput, state: GCControllerElement.SystemGestureState)] = []
    @ObservationIgnored private var steamHomeHoldTask: Task<Void, Never>?
    @ObservationIgnored private var steamHomePressedControllerIDs: Set<String> = []
    @ObservationIgnored private var lastSteamHomeReturn: ContinuousClock.Instant?

    /// How long Home has to be held to leave Steam when `steamHomeButtonBehavior` is `.steamFirst`.
    private static let steamHomeHoldDuration: Duration = .milliseconds(700)

    private var isControllerInputUnavailable: Bool {
        isSteamPassthroughActive || isControllerInputSuspended
    }

    private struct SystemGesturePreferenceSnapshot {
        let element: GCControllerElement
        let state: GCControllerElement.SystemGestureState
    }

    /// The settings of a controller were edited.
    func applyProfile(_ profile: ControllerProfile) {
        for session in sessions where session.profile.id == profile.id { session.profile = profile }
    }

    init() {
        // If Slumber starts with Steam in front, do not touch the controller or install callbacks
        // (only the Home watcher, once `captureHomeButton` is applied).
        isSteamPassthroughActive = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.valvesoftware.steam"
        areShortcutsEnabled = !isSteamPassthroughActive
        // Slumber reads input in the background for controlled apps; Steam gets everything but the Home watcher.
        GCController.shouldMonitorBackgroundEvents = !isSteamPassthroughActive
        setupNotifications()
        if isSteamPassthroughActive {
            setControllerInputSuspended(true)
        }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restoreSystemInputStateForTermination()
            }
        }
        refreshControllers()
    }

    private func startHIDBatteryMonitor() {
        if let hidBatteryMonitor {
            hidBatteryMonitor.setGyroReportingEnabled(infuseGyroMouseEnabled)
            hidBatteryMonitor.start()
            return
        }

        let monitor = HIDBatteryMonitor(
            onBatteryUpdate: { [weak self] registryID, status in
                Task { @MainActor [weak self] in
                    guard let self, !self.isControllerInputUnavailable else { return }
                    self.hidBatteries[registryID] = status
                    self.refreshActiveBattery()
                }
            },
            onExtraButtonsUpdate: { [weak self] registryID, extras in
                Task { @MainActor [weak self] in
                    guard let self, !self.isControllerInputUnavailable, let session = self.session(forDevice: registryID) else { return }
                    let previous = session.snapshot
                    let label = Self.describeExtraButtonChange(from: session.extras, to: extras)
                    session.extras = extras
                    self.handleInput(of: session, from: previous, description: label)
                }
            },
            onGyroUpdate: { [weak self] registryID, sample in
                Task { @MainActor [weak self] in
                    guard let self,
                          !self.isControllerInputUnavailable,
                          self.infuseGyroMouseEnabled,
                          self.session(forDevice: registryID)?.id == self.activeControllerID,
                          NSWorkspace.shared.frontmostApplication?.bundleIdentifier == AccessibilityControlService.infuseBundleID else {
                        return
                    }
                    self.onGyroMotion?(sample)
                }
            },
            onAddressRead: { [weak self] registryID, address in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.deviceAddresses[registryID] = address
                    self.answeredDevices.insert(registryID)
                    self.refreshControllers()
                }
            },
            onDevicesChanged: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, ControllerHardware.connected(addresses: self.deviceAddresses) != self.hardware else { return }
                    self.refreshControllers()
                }
            }
        )
        monitor.setGyroReportingEnabled(infuseGyroMouseEnabled)
        monitor.start()
        hidBatteryMonitor = monitor
    }

    private func session(forDevice registryID: UInt64) -> ControllerSession? {
        sessions.first { $0.hardware?.registryID == registryID }
            ?? (sessions.count == 1 ? sessions.first { $0.hardware == nil } : nil)
    }

    private static func describeExtraButtonChange(
        from previous: HIDExtraButtonsState,
        to current: HIDExtraButtonsState
    ) -> String? {
        if !previous.l4 && current.l4 { return tr("L4 button pressed (HID)", "Botón L4 pulsado (HID)") }
        if !previous.r4 && current.r4 { return tr("R4 button pressed (HID)", "Botón R4 pulsado (HID)") }
        if !previous.pl && current.pl { return tr("PL paddle pressed (HID)", "Palanca PL pulsada (HID)") }
        if !previous.pr && current.pr { return tr("PR paddle pressed (HID)", "Palanca PR pulsada (HID)") }
        if !previous.share && current.share { return tr("Square button pressed (HID)", "Botón Square pulsado (HID)") }
        if !previous.home && current.home { return tr("Home button pressed (HID)", "Botón Home pulsado (HID)") }
        return nil
    }

    private func startBatteryPolling() {
        guard batteryPollingTask == nil,
              !connectedControllers.isEmpty,
              !isControllerInputUnavailable else { return }
        batteryPollingTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(25))
                guard !Task.isCancelled, let self else { return }
                guard !self.connectedControllers.isEmpty, !self.isControllerInputUnavailable else {
                    self.stopBatteryPolling()
                    return
                }
                self.refreshActiveBattery()
            }
        }
    }

    private func stopBatteryPolling() {
        batteryPollingTask?.cancel()
        batteryPollingTask = nil
    }

    private static func controllerIdentifier(for controller: GCController) -> String {
        let ptr = Unmanaged.passUnretained(controller).toOpaque()
        return "\(ptr)-\(controller.vendorName ?? "unknown")"
    }

    private func batteryStatus(for controller: GCController, hardware: ControllerHardware?, isWired: Bool) -> ControllerBatteryStatus? {
        // 1. Native macOS source (DualSense, DualShock 4, Xbox Series S/X, Switch Pro)
        if let battery = controller.battery {
            let level = battery.batteryLevel
            let hasValidReading = battery.batteryState != .unknown && level > 0
            if hasValidReading {
                let isCharging = battery.batteryState == .charging
                // If connected by cable and reporting neither active charging nor a real battery, skip the phantom reading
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

        // 2. Passive HID fallback
        return hardware.flatMap { hidBatteries[$0.registryID] }
    }

    func refreshActiveBattery() {
        var updated = connectedControllers
        for controller in GCController.controllers() {
            let id = Self.controllerIdentifier(for: controller)
            guard let index = updated.firstIndex(where: { $0.id == id }) else { continue }
            updated[index].battery = batteryStatus(
                for: controller,
                hardware: sessions.first { $0.id == id }?.hardware,
                isWired: updated[index].isWired
            )
        }
        if connectedControllers != updated { connectedControllers = updated }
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
                self?.sessions.forEach { $0.cancelDirectionRepeat() }
            }
        }

        let becomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reapplySystemGesturePreferences()
                self?.refreshActiveBattery()
            }
        }

        observers = [connectObserver, disconnectObserver, resignActiveObserver, becomeActiveObserver]
    }

    func refreshControllers() {
        let controllers = GCController.controllers()
        let activeIDs = Set(controllers.map { Self.controllerIdentifier(for: $0) })
        let removedIDs = Set(gesturePreferenceSnapshots.keys).subtracting(activeIDs)
        for id in removedIDs {
            restoreSystemGesturePreferences(forControllerID: id)
            gesturePreferenceSnapshots.removeValue(forKey: id)
        }

        for session in sessions where !activeIDs.contains(session.id) { session.reset() }
        sessions = controllers.map { controller in
            let id = Self.controllerIdentifier(for: controller)
            return sessions.first { $0.id == id } ?? ControllerSession(id: id)
        }

        let identities = identify(controllers)
        let profiles = profilesProvider?(identities) ?? identities.map { _ in .fallbackProfile }
        connectedControllers = controllers.indices.map { index in
            let session = sessions[index]
            session.profile = profiles[index]
            session.name = profiles[index].device == nil ? identities[index].names[0] : profiles[index].displayName
            let isWired = controllers[index].isAttachedToDevice || session.hardware?.isUSB == true
            return ConnectedGamepadInfo(
                id: session.id,
                name: session.name,
                identity: identities[index],
                profileID: session.profile.id,
                battery: batteryStatus(for: controllers[index], hardware: session.hardware, isWired: isWired),
                isWired: isWired,
                glyphStyle: Self.glyphStyle(for: controllers[index])
            )
        }

        activeControllerID = activeController?.id ?? sessions.first?.id
        syncControllerLayout()
        state = activeSession?.snapshot ?? GamepadSnapshot()
        onActiveProfileChanged?(activeSession?.profile.id)

        if !isControllerInputUnavailable {
            for controller in controllers {
                configure(controller)
            }

            if controllers.isEmpty {
                hidBatteryMonitor?.stop()
                stopBatteryPolling()
            } else {
                startHIDBatteryMonitor()
                startBatteryPolling()
            }
        } else if isSteamPassthroughActive {
            // A controller connected during a Steam session also gets the Home-only watcher.
            refreshSteamHomeWatcher()
        }
    }

    // MARK: - Which controller is each one

    private var activeSession: ControllerSession? {
        sessions.first { $0.id == activeControllerID }
    }

    /// Pairs each connected controller with its HID device, which has its address or serial number.
    private func identify(_ controllers: [GCController]) -> [ControllerIdentity] {
        hardware = ControllerHardware.connected(addresses: deviceAddresses)
        let matches = ControllerMatcher.match(
            controllers.indices.map { index in
                ControllerMatcher.Session(
                    id: sessions[index].id,
                    name: controllers[index].vendorName ?? "",
                    family: Self.family(of: controllers[index]),
                    registryID: Self.deviceID(of: controllers[index])
                )
            },
            with: hardware,
            known: knownDevices
        )
        knownDevices = matches.filter(\.value.isCertain).mapValues(\.hardware.registryID)

        var usedIDs: Set<String> = []
        let identities = controllers.indices.map { index in
            let controller = controllers[index]
            let match = matches[sessions[index].id]
            sessions[index].hardware = match?.hardware

            let name = Self.resolvedDisplayName(for: controller)
            var id = match?.hardware.permanentID ?? match?.hardware.modelID ?? "model-\(ControllerProfile.normalizeID(name))"
            let recognition: ControllerRecognition = if let match, isWaitingForAddress(of: match.hardware) {
                .pending
            } else if match?.isCertain == false {
                .ambiguous
            } else {
                ControllerIdentity.isPermanent(id) ? .permanent : .model
            }
            if !ControllerIdentity.isPermanent(id) {
                while !usedIDs.insert(id).inserted { id += "-2" }
            }
            let (brand, model) = ControllerHardware.describe(name: name, family: Self.family(of: controller), hardware: match?.hardware)
            return ControllerIdentity(
                id: id,
                recognition: recognition,
                names: [name, controller.vendorName ?? tr("Generic Controller", "Mando genérico")],
                brand: brand,
                model: model,
                buttons: Self.buttons(of: controller, hardware: match?.hardware)
            )
        }
        if identities.contains(where: { $0.recognition == .pending }) { startAddressTimeout() }
        return identities
    }

    private func isWaitingForAddress(of hardware: ControllerHardware) -> Bool {
        hardware.addressReportID != nil && !answeredDevices.contains(hardware.registryID)
    }

    /// If a controller never tells its address, it goes by its model and USB port.
    private func startAddressTimeout() {
        guard addressTimeoutTask == nil, !isControllerInputUnavailable else { return }
        addressTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            self.addressTimeoutTask = nil
            guard !self.isControllerInputUnavailable else { return }
            self.answeredDevices.formUnion(self.hardware.map(\.registryID))
            self.refreshControllers()
        }
    }

    /// With identical controllers that macOS does not tell apart, the user says that `id` is really the one taken for `otherID`.
    func correctDevice(of id: String, asTheOneOf otherID: String) {
        guard let device = sessions.first(where: { $0.id == id })?.hardware,
              let otherDevice = sessions.first(where: { $0.id == otherID })?.hardware else { return }
        knownDevices[otherID] = device.registryID
        knownDevices[id] = otherDevice.registryID
        refreshControllers()
    }

    /// The HID device behind a controller. GameController only tells it in an undocumented property, so it may be missing: then
    /// `ControllerMatcher` finds it out.
    private static func deviceID(of controller: GCController) -> UInt64? {
        guard controller.responds(to: NSSelectorFromString("hidServices")),
              let services = controller.value(forKey: "hidServices") as? [NSObject] else { return nil }
        return services.lazy
            .filter { $0.responds(to: NSSelectorFromString("registryID")) }
            .compactMap { ($0.value(forKey: "registryID") as? NSNumber)?.uint64Value }
            .compactMap(ControllerHardware.deviceID(above:))
            .first
    }

    private static func family(of controller: GCController) -> ControllerFamily {
        switch controller.extendedGamepad {
        case is GCDualSenseGamepad: .dualSense
        case is GCDualShockGamepad: .dualShock4
        case is GCXboxGamepad: .xbox
        default: .other
        }
    }

    private static func buttons(of controller: GCController, hardware: ControllerHardware?) -> [MappableControllerButton] {
        let input = controller.input
        return MappableControllerButton.allCases.filter { button in
            hardware?.rawReportButtons.contains(button) == true
                || elementNames[button, default: []].contains { input.buttons[$0] != nil }
        }
    }

    private func reapplySystemGesturePreferences() {
        guard !isControllerInputUnavailable else { return }
        for controller in GCController.controllers() {
            configureSystemGestures(for: controller)
        }
    }

    func setSteamPassthroughActive(_ active: Bool) {
        guard isSteamPassthroughActive != active else { return }
        isSteamPassthroughActive = active
        areShortcutsEnabled = !active

        if !active {
            removeSteamHomeWatcher()
        }
        setControllerInputSuspended(active)
        if active {
            refreshSteamHomeWatcher()
        }
    }

    // MARK: - Steam Home Watcher

    /// While Steam owns the controller, Slumber still listens to the Home button and nothing else: it captures only
    /// Home's system gesture and reads HID passively (never seizing the device), so Steam Input keeps the controller.
    /// Home is what brings the user back to the Hub, also when Steam is minimized or hidden.
    private func refreshSteamHomeWatcher() {
        guard isSteamPassthroughActive, captureHomeButton else {
            removeSteamHomeWatcher()
            return
        }

        GCController.shouldMonitorBackgroundEvents = true
        for controller in GCController.controllers() {
            guard let homeButton = Self.homeButton(of: controller) else { continue }
            let controllerID = Self.controllerIdentifier(for: controller)
            // Otherwise macOS keeps Home for its own gesture and the press never reaches Slumber.
            if !steamHomeGestureRestore.contains(where: { $0.button === homeButton }) {
                steamHomeGestureRestore.append((homeButton, homeButton.preferredSystemGestureState))
            }
            homeButton.preferredSystemGestureState = .disabled
            homeButton.pressedChangedHandler = { [weak self] _, _, pressed in
                Task { @MainActor [weak self] in
                    self?.handleSteamHomeButton(pressed: pressed, controllerID: controllerID)
                }
            }
        }
        isSteamHomeWatcherInstalled = true
        startSteamHomeHIDMonitor()
    }

    private func startSteamHomeHIDMonitor() {
        guard steamHomeHIDMonitor == nil else { return }
        let monitor = HIDBatteryMonitor(
            onExtraButtonsUpdate: { [weak self] registryID, extras in
                Task { @MainActor [weak self] in
                    self?.handleSteamHomeButton(pressed: extras.home, controllerID: "hid:\(registryID)")
                }
            }
        )
        steamHomeHIDMonitor = monitor
        monitor.start()
    }

    private func removeSteamHomeWatcher() {
        cancelSteamHomeHold()
        steamHomePressedControllerIDs.removeAll()
        steamHomeHIDMonitor?.stop()
        steamHomeHIDMonitor = nil
        for entry in steamHomeGestureRestore {
            entry.button.preferredSystemGestureState = entry.state
        }
        steamHomeGestureRestore.removeAll()
        guard isSteamHomeWatcherInstalled else { return }
        isSteamHomeWatcherInstalled = false
        for controller in GCController.controllers() {
            Self.homeButton(of: controller)?.pressedChangedHandler = nil
        }
        if isSteamPassthroughActive {
            GCController.shouldMonitorBackgroundEvents = false
        }
    }

    private static func homeButton(of controller: GCController) -> GCControllerButtonInput? {
        controller.physicalInputProfile.buttons[GCInputButtonHome] ?? controller.extendedGamepad?.buttonHome
    }

    private func handleSteamHomeButton(pressed: Bool, controllerID: String) {
        guard isSteamPassthroughActive, isSteamHomeWatcherInstalled else { return }

        guard pressed else {
            steamHomePressedControllerIDs.remove(controllerID)
            if steamHomePressedControllerIDs.isEmpty {
                cancelSteamHomeHold()
            }
            return
        }
        guard steamHomePressedControllerIDs.insert(controllerID).inserted, steamHomeHoldTask == nil else { return }

        // Steam minimized or hidden: there is nothing of Steam's to use Home in, so go straight back.
        let isSteamInFront = isSteamVisibleInFront?() ?? true
        guard steamHomeButtonBehavior == .steamFirst, isSteamInFront else {
            returnFromSteamWithHome()
            return
        }

        // A short press belongs to Steam (Guide menu); holding it returns to Slumber.
        steamHomeHoldTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.steamHomeHoldDuration)
            guard let self, !Task.isCancelled else { return }
            self.steamHomeHoldTask = nil
            guard self.isSteamPassthroughActive, !self.steamHomePressedControllerIDs.isEmpty else { return }
            self.returnFromSteamWithHome()
        }
    }

    private func returnFromSteamWithHome() {
        let now = ContinuousClock.now
        if let last = lastSteamHomeReturn, now - last < .seconds(1) { return }
        lastSteamHomeReturn = now
        appendLog(tr("Home: back to Slumber from Steam", "Home: vuelta a Slumber desde Steam"))
        onSteamHomeReturn?()
    }

    private func cancelSteamHomeHold() {
        steamHomeHoldTask?.cancel()
        steamHomeHoldTask = nil
    }

    /// Yields GameController and HID before handing focus to another app.
    /// In controlled apps, it reactivates when launch finishes; Steam keeps control until it closes.
    func setControllerInputSuspended(_ suspended: Bool) {
        guard isControllerInputSuspended != suspended else { return }
        isControllerInputSuspended = suspended

        if suspended {
            wirelessDiscoveryStopTask?.cancel()
            wirelessDiscoveryStopTask = nil
            isQuickMenuActive = false
            GCController.shouldMonitorBackgroundEvents = false
            GCController.stopWirelessControllerDiscovery()

            releaseControllerCallbacks()
            restoreSystemGesturePreferences()
            // Snapshots retain GCControllerElement; releasing them prevents live HID references from being kept.
            gesturePreferenceSnapshots.removeAll(keepingCapacity: false)
            hidBatteryMonitor?.stop()
            stopBatteryPolling()
            sessions.forEach { $0.reset() }
            state = GamepadSnapshot()
            // `releaseControllerCallbacks()` also dropped the Home watcher; put it back if Steam owns the controller.
            isSteamHomeWatcherInstalled = false
            refreshSteamHomeWatcher()
        } else {
            GCController.shouldMonitorBackgroundEvents = !isSteamPassthroughActive
            reapplySystemGesturePreferences()
            refreshControllers()
        }
    }

    /// Reinitializes Slumber's listener and wireless discovery at the user's explicit request.
    func restartControllerDetection() async -> Bool {
        guard !isControllerInputUnavailable else { return false }

        setControllerInputSuspended(true)
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else {
            setControllerInputSuspended(false)
            return false
        }

        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        setControllerInputSuspended(false)
        refreshControllers()
        wirelessDiscoveryStopTask?.cancel()
        wirelessDiscoveryStopTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            GCController.stopWirelessControllerDiscovery()
            self.wirelessDiscoveryStopTask = nil
        }
        return true
    }

    private func releaseControllerCallbacks() {
        for controller in GCController.controllers() {
            controller.input.elementValueDidChangeHandler = nil
            var profiles = [controller.physicalInputProfile]
            if let extendedGamepad = controller.extendedGamepad { profiles.append(extendedGamepad) }
            if let microGamepad = controller.microGamepad { profiles.append(microGamepad) }

            for profile in profiles {
                profile.valueDidChangeHandler = nil
                for button in profile.buttons.values {
                    button.valueChangedHandler = nil
                    button.pressedChangedHandler = nil
                    button.touchedChangedHandler = nil
                }
                for axis in profile.axes.values {
                    axis.valueChangedHandler = nil
                }
                for dpad in profile.dpads.values {
                    dpad.valueChangedHandler = nil
                }
            }
        }
    }

    private func captureSystemGesturePreferences(for controller: GCController) {
        let controllerID = Self.controllerIdentifier(for: controller)
        guard gesturePreferenceSnapshots[controllerID] == nil else { return }

        let elements = [
            controller.extendedGamepad?.buttonOptions,
            controller.physicalInputProfile.buttons[GCInputButtonOptions],
            controller.physicalInputProfile.buttons[GCInputButtonShare],
            (controller.extendedGamepad as? GCXboxGamepad)?.buttonShare,
            controller.extendedGamepad?.buttonHome,
            controller.physicalInputProfile.buttons[GCInputButtonHome],
        ].compactMap { $0 }

        var seen = Set<ObjectIdentifier>()
        gesturePreferenceSnapshots[controllerID] = elements.compactMap { element in
            guard seen.insert(ObjectIdentifier(element)).inserted else { return nil }
            return SystemGesturePreferenceSnapshot(
                element: element,
                state: element.preferredSystemGestureState
            )
        }
    }

    private func restoreSystemGesturePreferences(forControllerID controllerID: String) {
        guard let snapshots = gesturePreferenceSnapshots[controllerID] else { return }
        for snapshot in snapshots {
            snapshot.element.preferredSystemGestureState = snapshot.state
        }
    }

    private func restoreSystemGesturePreferences() {
        for controllerID in gesturePreferenceSnapshots.keys {
            restoreSystemGesturePreferences(forControllerID: controllerID)
        }
    }

    private func restoreSystemInputStateForTermination() {
        sessions.forEach { $0.reset() }
        wirelessDiscoveryStopTask?.cancel()
        wirelessDiscoveryStopTask = nil
        GCController.stopWirelessControllerDiscovery()
        releaseControllerCallbacks()
        restoreSystemGesturePreferences()
        gesturePreferenceSnapshots.removeAll(keepingCapacity: false)
        GCController.shouldMonitorBackgroundEvents = backgroundMonitoringPreferenceBeforeSlumber
        hidBatteryMonitor?.stop()
        stopBatteryPolling()
    }

    private func configureSystemGestures(for controller: GCController) {
        captureSystemGesturePreferences(for: controller)
        // Removes the ~300 ms delay on the View (Options) button and avoids captures on Square (Share).
        controller.extendedGamepad?.buttonOptions?.preferredSystemGestureState = .disabled
        controller.physicalInputProfile.buttons[GCInputButtonOptions]?.preferredSystemGestureState = .disabled
        controller.physicalInputProfile.buttons[GCInputButtonShare]?.preferredSystemGestureState = .disabled
        (controller.extendedGamepad as? GCXboxGamepad)?.buttonShare?.preferredSystemGestureState = .disabled

        // The Home button follows the user's setting: capture it in Slumber (.disabled) or leave it to Apple Games (.enabled).
        let homeGestureState: GCControllerElement.SystemGestureState = captureHomeButton ? .disabled : .enabled
        controller.extendedGamepad?.buttonHome?.preferredSystemGestureState = homeGestureState
        controller.physicalInputProfile.buttons[GCInputButtonHome]?.preferredSystemGestureState = homeGestureState
    }

    private func configure(_ controller: GCController) {
        guard !isControllerInputUnavailable else { return }
        configureSystemGestures(for: controller)
        let controllerID = Self.controllerIdentifier(for: controller)
        let liveInput = controller.input

        controller.extendedGamepad?.valueChangedHandler = nil
        controller.physicalInputProfile.valueDidChangeHandler = nil

        liveInput.elementValueDidChangeHandler = { [weak self] physicalInput, element in
            let snapshot = Self.makeSnapshot(from: physicalInput)
            let description = Self.describe(element: element, in: physicalInput)

            Task { @MainActor [weak self] in
                guard let self, !self.isControllerInputUnavailable,
                      let session = self.sessions.first(where: { $0.id == controllerID }) else { return }
                let previous = session.snapshot
                session.input = snapshot
                self.handleInput(of: session, from: previous, description: description)
            }
        }
    }

    private func handleInput(of session: ControllerSession, from previous: GamepadSnapshot, description: String?) {
        let snapshot = session.snapshot
        if activeControllerID != session.id && startsUsing(session, from: previous, to: snapshot) {
            activeControllerID = session.id
            onActiveProfileChanged?(session.profile.id)
        }
        if activeControllerID == session.id { state = snapshot }

        if let description {
            appendLog("\(session.name): \(description)")
        }

        // 1. "Record Macro" mode (captures a simultaneous combination in real time)
        if NSApplication.shared.isActive, let macroCapture = onCaptureMacroKeys {
            let pressed = Set(MacroTriggerKey.allCases.filter { isMacroKeyPressed($0, in: snapshot, ignoreHomeGate: true) })
            if !pressed.isEmpty {
                macroCapture(pressed)
            }
            return
        }

        // 1b. "Detect Button" mode in the Yuzu-style settings screen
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

        // 2. Floating Quick Menu overlay over any external app or Slumber.
        // Keeps physical volume/brightness shortcuts (e.g. L4/R4/PL/PR) usable so the bars move in real time.
        if isQuickMenuActive {
            let consumed = processQuickMenuLevelBindings(of: session, from: previous, to: snapshot)
            emitButtonEdges(of: session, from: previous, to: snapshot, target: .quickMenu, skipping: consumed)
            updateDirectionalNavigation(of: session, with: snapshot, target: .quickMenu)
            return
        }

        // 3. Automatically recover focus if macOS returned to Slumber's full-screen Space
        // after closing an external app but left `isActive == false` (e.g. nominal focus on Finder/Xcode).
        var isSlumberActive = NSApplication.shared.isActive
        if !isSlumberActive && isSlumberFullscreenVisiblyOnScreen() && hasMeaningfulInput(of: session, from: previous, to: snapshot)
            && !isOwnControllerAppFrontmost && !isPointerAppFrontmost {
            isSlumberActive = true
            onRequestAutoActivateSlumber?()
        }

        // Spontrol, Kodi, Moonlight and most emulators read the controller themselves. While one is in front, Slumber only
        // listens to Home (and to the Quick Menu button in Kodi, see `KodiKeymap`), so nothing else fires on top of their own controls.
        if !isSlumberActive && isOwnControllerAppFrontmost {
            session.cancelBindingRepeat()
            session.cancelDirectionRepeat()
            if captureHomeButton && !previous.buttonHome && snapshot.buttonHome {
                onRequestAutoActivateSlumber?()
            } else if isKodiFrontmost && wasQuickMenuButtonPressed(of: session, from: previous, to: snapshot) {
                onSystemAction?(.openQuickMenu)
            }
            return
        }

        // In melonDS every button belongs to the game, so shortcuts stay off: only Home.
        if !isSlumberActive && isPointerAppFrontmost {
            session.cancelBindingRepeat()
            if captureHomeButton && !previous.buttonHome && snapshot.buttonHome {
                session.cancelDirectionRepeat()
                onRequestAutoActivateSlumber?()
                return
            }
            onBackgroundSnapshot?(combinedSnapshot)
            emitButtonEdges(of: session, from: previous, to: snapshot, target: .background, skipping: [])
            updateDirectionalNavigation(of: session, with: snapshot, target: .background)
            return
        }

        // 4. Remapped global / per-app actions (return which buttons were consumed to prevent double triggering).
        let (consumedByCombo, consumedButtons) = processCustomBindings(
            of: session,
            from: previous,
            to: snapshot,
            isSlumberActive: isSlumberActive
        )

        if !isSlumberActive {
            if isBackgroundForwardingEnabled {
                onBackgroundSnapshot?(combinedSnapshot)
                if !consumedByCombo {
                    emitButtonEdges(of: session, from: previous, to: snapshot, target: .background, skipping: consumedButtons)
                    updateDirectionalNavigation(of: session, with: snapshot, target: .background)
                } else {
                    session.cancelDirectionRepeat()
                }
            } else {
                session.cancelDirectionRepeat()
            }
            return
        }

        emitButtonEdges(of: session, from: previous, to: snapshot, target: .foreground, skipping: consumedButtons)
        if !consumedByCombo {
            updateDirectionalNavigation(of: session, with: snapshot, target: .foreground)
        } else {
            session.cancelDirectionRepeat()
        }
    }

    /// The pointer and the keys of an emulator are the same for everyone, so all the controllers count as one there.
    private var combinedSnapshot: GamepadSnapshot {
        sessions.reduce(GamepadSnapshot()) { $0.combined(with: $1.snapshot) }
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

    /// PlayStation labels for DualSense / DualShock 4 (also when macOS only reports their product name);
    /// Xbox labels for Xbox, 8BitDo and generic controllers.
    private static func glyphStyle(for controller: GCController) -> ControllerGlyphStyle {
        if controller.extendedGamepad is GCDualSenseGamepad {
            return .dualSense
        }
        if controller.extendedGamepad is GCDualShockGamepad {
            return .dualShock4
        }
        let names = [controller.productCategory, controller.vendorName ?? ""].joined(separator: " ").lowercased()
        if names.contains("dualsense") || names.contains("ps5") {
            return .dualSense
        }
        if names.contains("dualshock") || names.contains("ps4") {
            return .dualShock4
        }
        return .xbox
    }

    /// Tells `ControllerLayoutStore` which labels the controller in use has (Automatic layout follows it live).
    private func syncControllerLayout() {
        let style = activeController?.glyphStyle
            ?? connectedControllers.first?.glyphStyle
            ?? .xbox
        ControllerLayoutStore.shared.setDetectedStyle(style)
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

    /// Something that was at rest is now pressed or pushed, so this is the controller in use. Holding it does not count: with a stick
    /// held on each controller, they would take turns.
    private func startsUsing(_ session: ControllerSession, from previous: GamepadSnapshot, to current: GamepadSnapshot) -> Bool {
        MappableControllerButton.allCases.contains {
            !isPhysicalButtonPressed($0, in: previous, ignoreHomeGate: true) && isPhysicalButtonPressed($0, in: current, ignoreHomeGate: true)
        }
            || (resolveDirection(of: session, from: previous) == nil && resolveDirection(of: session, from: current) != nil)
            || (hypot(previous.rightX, previous.rightY) < 0.5 && hypot(current.rightX, current.rightY) >= 0.5)
    }

    private func hasMeaningfulInput(of session: ControllerSession, from previous: GamepadSnapshot, to current: GamepadSnapshot) -> Bool {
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
        return resolveDirection(of: session, from: current) != nil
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
        of session: ControllerSession,
        from previous: GamepadSnapshot,
        to current: GamepadSnapshot
    ) -> Set<MappableControllerButton> {
        let scopeKey = activeBindingScopeProvider?() ?? ControllerBindingScope.globalKey
        let effectiveBindings = session.profile.effectiveBindings(forScopeKey: scopeKey)
        var consumed: Set<MappableControllerButton> = []
        let reserved: Set<MappableControllerButton> = [.a, .b, .view, .menu]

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
                    startBindingRepeat(of: session, for: button, action: action)
                }
            } else if wasPressed && !isPressed && session.repeatingButton == button {
                session.cancelBindingRepeat()
            }
        }
        return consumed
    }

    private func processCustomBindings(
        of session: ControllerSession,
        from previous: GamepadSnapshot,
        to current: GamepadSnapshot,
        isSlumberActive: Bool
    ) -> (consumedDirection: Bool, consumedButtons: Set<MappableControllerButton>) {
        guard areShortcutsEnabled, !isControllerTesterActive else {
            session.cancelBindingRepeat()
            return (false, [])
        }

        let scopeKey = activeBindingScopeProvider?() ?? ControllerBindingScope.globalKey
        let effectiveBindings = session.profile.effectiveBindings(forScopeKey: scopeKey)
        let inSlumberMenus = isSlumberActive && isInSlumberNavigationMenu

        var consumedDirection = false
        var consumedButtons: Set<MappableControllerButton> = []

        // 1. Evaluate custom macros first (2–3 button combos) so they take priority over individual buttons.
        let macros = session.profile.activeMacros(forScopeKey: scopeKey)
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
                    startMacroHold(macro, of: session)
                } else {
                    onSystemAction?(macro.action)
                    if macro.action.supportsHoldRepeat {
                        startMacroRepeat(macro, of: session)
                    }
                }
            } else if wasAllPressed && !isAllPressed {
                if session.holdingMacroID == macro.id { session.cancelMacroHold() }
                if session.repeatingMacroID == macro.id { session.cancelMacroRepeat() }
            }
        }

        // 2. Evaluate remapped individual buttons (skipping those already consumed by an active macro).
        for button in MappableControllerButton.allCases {
            if consumedButtons.contains(button) {
                continue
            }
            // Protect A and B inside Slumber's own menus so the user can still confirm/exit.
            if inSlumberMenus && (button == .a || button == .b) {
                continue
            }
            // If the user explicitly disabled a button in an app (YouTube TV, Infuse, Plex HTPC…)
            // (other than A/B), consume it so it does not trigger that app's default behavior either.
            if scopeKey != ControllerBindingScope.globalKey,
               button != .a && button != .b,
               session.profile.perAppBindings[scopeKey]?[button.rawValue] == SystemControlAction.none {
                if isPhysicalButtonPressed(button, in: current) {
                    consumedButtons.insert(button)
                }
                continue
            }

            let action = effectiveBindings[button.rawValue] ?? .none
            guard action != .none else { continue }

            // App-specific actions (YouTube / Infuse / Plex HTPC) only fire in their own scope.
            if !action.isAvailable(inScopeKey: scopeKey) {
                continue
            }

            // Actions exclusive to Slumber menus (Open Settings, App Options, Palette…)
            // do not take buttons from the user while they are inside YouTube TV, Infuse, or Plex HTPC.
            if action.isSlumberMenuOnly && !inSlumberMenus {
                continue
            }

            if (isHubReordering || isShowingAppOptions) && button == .y && NSApplication.shared.isActive { continue }
            if isShowingControllerModels && button == .x && inSlumberMenus { continue }

            let wasPressed = isPhysicalButtonPressed(button, in: previous)
            let isPressed = isPhysicalButtonPressed(button, in: current)

            if isPressed {
                consumedButtons.insert(button)
            }

            if !wasPressed && isPressed {
                onSystemAction?(action)
                if action.supportsHoldRepeat {
                    startBindingRepeat(of: session, for: button, action: action)
                }
            } else if wasPressed && !isPressed && session.repeatingButton == button {
                session.cancelBindingRepeat()
            }
        }

        return (consumedDirection, consumedButtons)
    }

    private func startMacroHold(_ macro: ControllerMacro, of session: ControllerSession) {
        session.cancelMacroHold()
        session.holdingMacroID = macro.id
        session.macroHoldTask = Task { @MainActor [weak self, weak session] in
            try? await Task.sleep(for: .milliseconds(500))
            guard let self, let session,
                  !Task.isCancelled,
                  self.areShortcutsEnabled,
                  !self.isControllerTesterActive,
                  session.holdingMacroID == macro.id,
                  macro.keys.allSatisfy({ self.isMacroKeyPressed($0, in: session.snapshot) }) else {
                return
            }
            session.macroHoldTask = nil
            session.holdingMacroID = nil
            self.onSystemAction?(macro.action)
        }
    }

    private func startMacroRepeat(_ macro: ControllerMacro, of session: ControllerSession) {
        session.cancelMacroRepeat()
        session.repeatingMacroID = macro.id
        session.macroRepeatTask = Task { @MainActor [weak self, weak session] in
            try? await Task.sleep(for: .milliseconds(320))
            while !Task.isCancelled {
                guard let self, let session,
                      self.areShortcutsEnabled,
                      !self.isControllerTesterActive,
                      session.repeatingMacroID == macro.id,
                      macro.keys.allSatisfy({ self.isMacroKeyPressed($0, in: session.snapshot) }) else {
                    break
                }
                self.onSystemAction?(macro.action)
                try? await Task.sleep(for: .milliseconds(115))
            }
        }
    }

    private func startBindingRepeat(of session: ControllerSession, for button: MappableControllerButton, action: SystemControlAction) {
        session.cancelBindingRepeat()
        session.repeatingButton = button
        session.bindingRepeatTask = Task { @MainActor [weak self, weak session] in
            try? await Task.sleep(for: .milliseconds(320))
            while !Task.isCancelled {
                guard let self, let session,
                      self.areShortcutsEnabled,
                      !self.isControllerTesterActive,
                      session.repeatingButton == button,
                      self.isPhysicalButtonPressed(button, in: session.snapshot) else {
                    break
                }
                self.onSystemAction?(action)
                try? await Task.sleep(for: .milliseconds(115))
            }
        }
    }

    private enum EmitTarget {
        case foreground
        case background
        case quickMenu
    }

    private func startConfirmHold(of session: ControllerSession) {
        session.cancelConfirmHold()
        session.confirmLongPressFired = false
        session.isConfirmHoldArmed = true
        session.confirmHoldTask = Task { @MainActor [weak self, weak session] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, let session,
                  !Task.isCancelled,
                  self.isHubConfirmLongPressEnabled,
                  session.snapshot.buttonA else {
                return
            }
            session.confirmHoldTask = nil
            session.confirmLongPressFired = true
            self.onConfirmLongPress?()
        }
    }

    private var isKodiFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == HubAppItem.kodiBundleID
    }

    private func wasQuickMenuButtonPressed(
        of session: ControllerSession,
        from previous: GamepadSnapshot,
        to current: GamepadSnapshot
    ) -> Bool {
        guard areShortcutsEnabled else { return false }
        let bindings = session.profile.effectiveBindings(forScopeKey: ControllerBindingScope.globalKey)
        return MappableControllerButton.allCases.contains { button in
            bindings[button.rawValue] == .openQuickMenu
                && !isPhysicalButtonPressed(button, in: previous)
                && isPhysicalButtonPressed(button, in: current)
        }
    }

    private var isOwnControllerAppFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(AppLauncherService.ownControllerBundleIDs.contains) ?? false
    }

    private var isPointerAppFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(AppLauncherService.pointerBundleIDs.contains) ?? false
    }

    private func emitButtonEdges(
        of session: ControllerSession,
        from previous: GamepadSnapshot,
        to current: GamepadSnapshot,
        target: EmitTarget,
        skipping consumed: Set<MappableControllerButton>
    ) {
        if !consumed.contains(.a) {
            if target == .foreground && isHubConfirmLongPressEnabled {
                if !previous.buttonA && current.buttonA {
                    startConfirmHold(of: session)
                } else if previous.buttonA && !current.buttonA {
                    let wasArmed = session.isConfirmHoldArmed
                    let wasLongPress = session.confirmLongPressFired
                    session.cancelConfirmHold()
                    session.confirmLongPressFired = false
                    if wasArmed && !wasLongPress {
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

    private func updateDirectionalNavigation(of session: ControllerSession, with snapshot: GamepadSnapshot, target: EmitTarget) {
        let nextDirection = resolveDirection(of: session, from: snapshot)
        guard nextDirection != session.direction else { return }

        session.cancelDirectionRepeat()
        session.direction = nextDirection

        guard let nextDirection else { return }
        emit(nextDirection.action, target: target)

        session.directionRepeatTask = Task { @MainActor [weak self, weak session] in
            try? await Task.sleep(for: .milliseconds(340))
            while !Task.isCancelled {
                guard let self, let session, session.direction == nextDirection else {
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
                try? await Task.sleep(for: .milliseconds(session.profile.repeatIntervalMs))
            }
        }
    }

    private func resolveDirection(of session: ControllerSession, from snapshot: GamepadSnapshot) -> GamepadDirection? {
        if snapshot.dpadUp { return .up }
        if snapshot.dpadDown { return .down }
        if snapshot.dpadLeft { return .left }
        if snapshot.dpadRight { return .right }

        let deadzone = session.profile.deadzone
        let threshold = session.direction == nil ? deadzone.engageThreshold : deadzone.releaseThreshold
        let absX = abs(snapshot.leftX)
        let absY = abs(snapshot.leftY)

        guard max(absX, absY) >= threshold else { return nil }

        if absX >= absY {
            return snapshot.leftX > 0 ? .right : .left
        } else {
            return snapshot.leftY > 0 ? .up : .down
        }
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

    /// The names GameController gives each button, depending on the controller.
    nonisolated private static let elementNames: [MappableControllerButton: [GCButtonElementName]] = [
        .a: [.a], .b: [.b], .x: [.x], .y: [.y],
        .lb: [.leftShoulder], .rb: [.rightShoulder], .lt: [.leftTrigger], .rt: [.rightTrigger],
        .l3: [.leftThumbstickButton], .r3: [.rightThumbstickButton],
        .view: [.options], .menu: [.menu], .home: [.home], .square: [.share],
        .l4: [.leftBumper, .backLeftButton(position: 1), GCButtonElementName(rawValue: GCInputXboxPaddleThree)],
        .r4: [.rightBumper, .backRightButton(position: 1), GCButtonElementName(rawValue: GCInputXboxPaddleOne)],
        .pl: [.backLeftButton(position: 0), .leftPaddle, GCButtonElementName(rawValue: GCInputXboxPaddleFour)],
        .pr: [.backRightButton(position: 0), .rightPaddle, GCButtonElementName(rawValue: GCInputXboxPaddleTwo)],
    ]

    nonisolated private static func isPressed(_ button: MappableControllerButton, in input: any GCDevicePhysicalInputState) -> Bool {
        elementNames[button, default: []].contains { input.buttons[$0]?.pressedInput.isPressed == true }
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
            buttonA: isPressed(.a, in: input),
            buttonB: isPressed(.b, in: input),
            buttonX: isPressed(.x, in: input),
            buttonY: isPressed(.y, in: input),
            leftShoulder: isPressed(.lb, in: input),
            rightShoulder: isPressed(.rb, in: input),
            leftTrigger: input.buttons[.leftTrigger]?.pressedInput.value ?? 0,
            rightTrigger: input.buttons[.rightTrigger]?.pressedInput.value ?? 0,
            leftStickClick: isPressed(.l3, in: input),
            rightStickClick: isPressed(.r3, in: input),
            buttonMenu: isPressed(.menu, in: input),
            buttonOptions: isPressed(.view, in: input),
            buttonHome: isPressed(.home, in: input),
            buttonShare: isPressed(.square, in: input),
            buttonProfile: false,
            buttonL4: isPressed(.l4, in: input),
            buttonR4: isPressed(.r4, in: input),
            buttonPL: isPressed(.pl, in: input),
            buttonPR: isPressed(.pr, in: input),
            buttonTouchpad: input.buttons[GCButtonElementName(rawValue: GCInputDualShockTouchpadButton)]?.pressedInput.isPressed == true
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
            return value > 0.5 ? String(format: tr("\(buttonName(.lt)) Trigger (%.0f%%)", "Gatillo \(buttonName(.lt)) (%.0f%%)"), value * 100) : nil
        }
        if aliases.contains(GCInputRightTrigger) {
            let value = button.pressedInput.value
            return value > 0.5 ? String(format: tr("\(buttonName(.rt)) Trigger (%.0f%%)", "Gatillo \(buttonName(.rt)) (%.0f%%)"), value * 100) : nil
        }

        guard button.pressedInput.isPressed else { return nil }

        if aliases.contains(GCInputButtonA) { return tr("A button pressed", "Botón A pulsado") }
        if aliases.contains(GCInputButtonB) { return tr("B button pressed", "Botón B pulsado") }
        if aliases.contains(GCInputButtonX) { return tr("X button pressed", "Botón X pulsado") }
        if aliases.contains(GCInputButtonY) { return tr("Y button pressed", "Botón Y pulsado") }
        if aliases.contains(GCInputLeftShoulder) { return tr("\(buttonName(.lb)) pressed", "\(buttonName(.lb)) pulsado") }
        if aliases.contains(GCInputRightShoulder) { return tr("\(buttonName(.rb)) pressed", "\(buttonName(.rb)) pulsado") }
        if aliases.contains(GCInputButtonMenu) { return tr("\(buttonName(.menu)) button pressed", "Botón \(buttonName(.menu)) pulsado") }
        if aliases.contains(GCInputButtonOptions) { return tr("\(buttonName(.view)) button pressed", "Botón \(buttonName(.view)) pulsado") }
        if aliases.contains(GCInputButtonHome) { return tr("Home button pressed", "Botón Home pulsado") }
        if aliases.contains(GCInputButtonShare) { return tr("Square (Share) button pressed", "Botón Square (Share) pulsado") }
        if aliases.contains(GCInputLeftThumbstickButton) { return tr("Left Stick Click (LSB)", "Clic Stick Izq (LSB)") }
        if aliases.contains(GCInputRightThumbstickButton) { return tr("Right Stick Click (RSB)", "Clic Stick Der (RSB)") }

        if aliases.contains(GCButtonElementName.leftBumper.rawValue)
            || aliases.contains(GCButtonElementName.backLeftButton(position: 1).rawValue)
            || aliases.contains(GCInputXboxPaddleThree) {
            return tr("L4 button pressed", "Botón L4 pulsado")
        }
        if aliases.contains(GCButtonElementName.rightBumper.rawValue)
            || aliases.contains(GCButtonElementName.backRightButton(position: 1).rawValue)
            || aliases.contains(GCInputXboxPaddleOne) {
            return tr("R4 button pressed", "Botón R4 pulsado")
        }
        if aliases.contains(GCButtonElementName.backLeftButton(position: 0).rawValue)
            || aliases.contains(GCInputLeftPaddle)
            || aliases.contains(GCInputXboxPaddleFour) {
            return tr("PL paddle pressed", "Palanca PL pulsada")
        }
        if aliases.contains(GCButtonElementName.backRightButton(position: 0).rawValue)
            || aliases.contains(GCInputRightPaddle)
            || aliases.contains(GCInputXboxPaddleTwo) {
            return tr("PR paddle pressed", "Palanca PR pulsada")
        }

        let fallbackName = element.localizedName ?? aliases.sorted().first ?? tr("Extra button", "Botón extra")
        return tr("\(fallbackName) [\(aliases.sorted().joined(separator: ", "))] pressed", "\(fallbackName) [\(aliases.sorted().joined(separator: ", "))] pulsado")
    }
}
