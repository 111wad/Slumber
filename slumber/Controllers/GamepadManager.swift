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
    /// Button labels for this controller (Xbox for anything that is not a PlayStation controller).
    var glyphStyle: ControllerGlyphStyle = .xbox

    /// Compact name intended to show 2 or 3 controllers side by side without overcrowding the top bar.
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

    /// Ultra-compact name when there are 3 or more controllers (or the top bar lacks space).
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
    var state = GamepadSnapshot()
    var eventLog: [String] = []
    var activeControllerName: String = tr("No controller", "Ninguno")
    var activeProfileSummary: String = tr("No controller", "Sin mando")
    var activeControllerBattery: ControllerBatteryStatus?
    var detectedExtraInputs: [String] = []

    /// Callback for discrete navigation actions (only fires when the app is in the foreground).
    @ObservationIgnored var onAction: ((GamepadAction) -> Void)?

    /// When `true` (in the unoccupied Hub), holding `A` for ~0.45 s enters app organization mode (mobile-style),
    /// while a short press opens the app on release.
    var isHubConfirmLongPressEnabled: Bool = false {
        didSet {
            if !isHubConfirmLongPressEnabled {
                cancelConfirmHold()
            }
        }
    }

    /// While an app is being moved on the Hub, `Y` pins it instead of running its assigned shortcut.
    @ObservationIgnored var isHubReordering = false
    /// Y quits the app in its Options, instead of running its shortcut.
    @ObservationIgnored var isShowingAppOptions = false

    /// Callback when holding `A` in the Hub to enter organization mode (as on mobile devices/Apple TV).
    @ObservationIgnored var onConfirmLongPress: (() -> Void)?

    /// Callback for translating buttons/D-pad input in the background when a controlled app (Infuse) is in front.
    @ObservationIgnored var onBackgroundAction: ((GamepadAction) -> Void)?

    /// Continuous background snapshot callback (used by Infuse's rescue pointer).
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
            cancelBindingRepeat()
            cancelDirectionRepeat()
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
                cancelBindingRepeat()
            }
        }
    }

    /// Active while the user is in the 3D Viewer so L4/R4/PL/PR can be tested without triggering volume/brightness.
    var isControllerTesterActive: Bool = false {
        didSet {
            if isControllerTesterActive {
                cancelBindingRepeat()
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

    /// Callback when the active connected controller changes (to load its profile automatically).
    @ObservationIgnored var onActiveControllerChanged: ((String) -> Void)?

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var previousState = GamepadSnapshot()
    @ObservationIgnored private var lastGCSnapshotByID: [String: GamepadSnapshot] = [:]
    @ObservationIgnored private var lastHIDExtras = HIDExtraButtonsState()
    private(set) var activeControllerID: String? {
        didSet {
            if oldValue != activeControllerID {
                syncControllerLayout()
            }
        }
    }
    @ObservationIgnored private var confirmHoldTask: Task<Void, Never>?
    @ObservationIgnored private var confirmLongPressFired: Bool = false
    /// `true` only while an `A` press that started in the Hub is held. A release confirms only if its press was armed,
    /// so a press handled elsewhere (guide, modal, App Options) cannot confirm a second time on release.
    @ObservationIgnored private var isConfirmHoldArmed: Bool = false
    @ObservationIgnored private var currentProfile: ControllerProfile = .fallbackProfile
    @ObservationIgnored private var activeDirection: GamepadDirection?
    @ObservationIgnored private var directionRepeatTask: Task<Void, Never>?
    @ObservationIgnored private var bindingRepeatTask: Task<Void, Never>?
    @ObservationIgnored private var repeatingBindingButton: MappableControllerButton?
    @ObservationIgnored private var macroHoldTask: Task<Void, Never>?
    @ObservationIgnored private var holdingMacroID: UUID?
    @ObservationIgnored private var macroRepeatTask: Task<Void, Never>?
    @ObservationIgnored private var repeatingMacroID: UUID?
    @ObservationIgnored private var batteryPollingTask: Task<Void, Never>?
    @ObservationIgnored private var wirelessDiscoveryStopTask: Task<Void, Never>?
    @ObservationIgnored private var hidBatteryMonitor: HIDBatteryMonitor?
    @ObservationIgnored private var hidBatteriesByProduct: [String: ControllerBatteryStatus] = [:]
    @ObservationIgnored private var hidWiredByProduct: [String: Bool] = [:]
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
            onBatteryUpdate: { [weak self] productName, status in
                Task { @MainActor [weak self] in
                    guard let self, !self.isControllerInputUnavailable else { return }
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
                    guard let self, !self.isControllerInputUnavailable else { return }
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
                    guard let self, !self.isControllerInputUnavailable else { return }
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
                          !self.isControllerInputUnavailable,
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

        // 2. Passive HID fallback strictly matched by name (never assign another controller's battery)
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
                self?.refreshActiveBattery()
            }
        }

        observers = [connectObserver, disconnectObserver, resignActiveObserver, becomeActiveObserver]
    }

    func refreshControllers() {
        let controllers = GCController.controllers()
        let activeIDs = Set(controllers.map { Self.controllerIdentifier(for: $0) })
        if controllers.isEmpty {
            hidBatteriesByProduct.removeAll()
            hidWiredByProduct.removeAll()
        }
        let removedIDs = Set(gesturePreferenceSnapshots.keys).subtracting(activeIDs)
        for id in removedIDs {
            restoreSystemGesturePreferences(forControllerID: id)
            gesturePreferenceSnapshots.removeValue(forKey: id)
        }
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
                isWired: wired,
                glyphStyle: Self.glyphStyle(for: controller)
            )
        }
        syncControllerLayout()

        if let current = connectedControllers.first(where: { $0.id == activeControllerID }) ?? connectedControllers.first {
            let previousName = activeControllerName
            activeControllerID = current.id
            activeControllerName = current.name
            activeControllerBattery = current.battery
            detectedExtraInputs = current.detectedExtras
            activeProfileSummary = tr("\(current.profileType) · \(current.totalButtonCount) buttons reported by macOS", "\(current.profileType) · \(current.totalButtonCount) botones reportados por macOS")
            if previousName != current.name {
                onActiveControllerChanged?(current.name)
            }
        } else {
            activeControllerID = nil
            activeControllerName = tr("No controller", "Ninguno")
            activeProfileSummary = tr("No controller", "Sin mando")
            activeControllerBattery = nil
            detectedExtraInputs = []
            state = GamepadSnapshot()
            previousState = GamepadSnapshot()
            lastGCSnapshotByID.removeAll()
            lastHIDExtras = HIDExtraButtonsState()
            cancelConfirmHold()
            cancelDirectionRepeat()
            cancelBindingRepeat()
            onActiveControllerChanged?("Ninguno")
        }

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
            onBatteryUpdate: { _, _ in },
            onExtraButtonsUpdate: { [weak self] productName, extras in
                Task { @MainActor [weak self] in
                    self?.handleSteamHomeButton(pressed: extras.home, controllerID: "hid:\(productName)")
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
            cancelConfirmHold()
            cancelDirectionRepeat()
            cancelBindingRepeat()
            GCController.shouldMonitorBackgroundEvents = false
            GCController.stopWirelessControllerDiscovery()

            releaseControllerCallbacks()
            restoreSystemGesturePreferences()
            // Snapshots retain GCControllerElement; releasing them prevents live HID references from being kept.
            gesturePreferenceSnapshots.removeAll(keepingCapacity: false)
            hidBatteryMonitor?.stop()
            stopBatteryPolling()
            state = GamepadSnapshot()
            previousState = GamepadSnapshot()
            lastGCSnapshotByID.removeAll()
            lastHIDExtras = HIDExtraButtonsState()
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
        cancelConfirmHold()
        cancelDirectionRepeat()
        cancelBindingRepeat()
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
        let controllerName = controller.vendorName ?? tr("Generic Controller", "Mando genérico")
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
        guard !isControllerInputUnavailable else { return }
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
            let consumed = processQuickMenuLevelBindings(from: previous, to: snapshot)
            emitButtonEdges(from: previous, to: snapshot, target: .quickMenu, skipping: consumed)
            updateDirectionalNavigation(with: snapshot, target: .quickMenu)
            return
        }

        // 3. Automatically recover focus if macOS returned to Slumber's full-screen Space
        // after closing an external app but left `isActive == false` (e.g. nominal focus on Finder/Xcode).
        var isSlumberActive = NSApplication.shared.isActive
        if !isSlumberActive && isSlumberFullscreenVisiblyOnScreen() && hasMeaningfulInput(from: previous, to: snapshot)
            && !isOwnControllerAppFrontmost && !isPointerAppFrontmost {
            isSlumberActive = true
            onRequestAutoActivateSlumber?()
        }

        // Spontrol, Kodi, Moonlight and most emulators read the controller themselves. While one is in front, Slumber only
        // listens to Home (and to the Quick Menu button in Kodi, see `KodiKeymap`), so nothing else fires on top of their own controls.
        if !isSlumberActive && isOwnControllerAppFrontmost {
            cancelBindingRepeat()
            cancelDirectionRepeat()
            if captureHomeButton && !previous.buttonHome && snapshot.buttonHome {
                onRequestAutoActivateSlumber?()
            } else if isKodiFrontmost && wasQuickMenuButtonPressed(from: previous, to: snapshot) {
                onSystemAction?(.openQuickMenu)
            }
            return
        }

        // In melonDS every button belongs to the game, so shortcuts stay off: only Home.
        if !isSlumberActive && isPointerAppFrontmost {
            cancelBindingRepeat()
            if captureHomeButton && !previous.buttonHome && snapshot.buttonHome {
                cancelDirectionRepeat()
                onRequestAutoActivateSlumber?()
                return
            }
            onBackgroundSnapshot?(snapshot)
            emitButtonEdges(from: previous, to: snapshot, target: .background, skipping: [])
            updateDirectionalNavigation(with: snapshot, target: .background)
            return
        }

        // 4. Remapped global / per-app actions (return which buttons were consumed to prevent double triggering).
        let (consumedByCombo, consumedButtons) = processCustomBindings(
            from: previous,
            to: snapshot,
            isSlumberActive: isSlumberActive
        )

        if !isSlumberActive {
            if isBackgroundForwardingEnabled {
                onBackgroundSnapshot?(snapshot)
                if !consumedByCombo {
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
        let style = connectedControllers.first(where: { $0.id == activeControllerID })?.glyphStyle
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
        guard areShortcutsEnabled, !isControllerTesterActive else {
            cancelBindingRepeat()
            return (false, [])
        }

        let scopeKey = activeBindingScopeProvider?() ?? ControllerBindingScope.globalKey
        let effectiveBindings = currentProfile.effectiveBindings(forScopeKey: scopeKey)
        let inSlumberMenus = isSlumberActive && isInSlumberNavigationMenu

        var consumedDirection = false
        var consumedButtons: Set<MappableControllerButton> = []

        // 1. Evaluate custom macros first (2–3 button combos) so they take priority over individual buttons.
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
               currentProfile.perAppBindings[scopeKey]?[button.rawValue] == SystemControlAction.none {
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
                  self.areShortcutsEnabled,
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
                      self.areShortcutsEnabled,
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
                      self.areShortcutsEnabled,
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

    private enum EmitTarget {
        case foreground
        case background
        case quickMenu
    }

    private func startConfirmHold() {
        cancelConfirmHold()
        confirmLongPressFired = false
        isConfirmHoldArmed = true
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
        isConfirmHoldArmed = false
    }

    private var isKodiFrontmost: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == HubAppItem.kodiBundleID
    }

    private func wasQuickMenuButtonPressed(from previous: GamepadSnapshot, to current: GamepadSnapshot) -> Bool {
        guard areShortcutsEnabled else { return false }
        let bindings = currentProfile.effectiveBindings(forScopeKey: ControllerBindingScope.globalKey)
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
                    let wasArmed = isConfirmHoldArmed
                    let wasLongPress = confirmLongPressFired
                    cancelConfirmHold()
                    confirmLongPressFired = false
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
                let label = button.localizedName ?? button.aliases.sorted().first ?? tr("Extra button", "Botón extra")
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
