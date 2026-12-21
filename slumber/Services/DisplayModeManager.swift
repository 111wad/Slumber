import AppKit
import CoreGraphics
import Foundation
import Observation

enum DisplayModePreference: String, CaseIterable, Identifiable, Sendable {
    case automatic = "automatic"
    case macbook = "macbook"
    case tv = "tv"

    var id: String { rawValue }

    var next: DisplayModePreference {
        switch self {
        case .automatic: .macbook
        case .macbook: .tv
        case .tv: .automatic
        }
    }

    func displayLabel(detectedMode: ActiveDisplayMode) -> String {
        switch self {
        case .automatic:
            tr("Automatic (\(detectedMode.shortName))", "Automático (\(detectedMode.shortName))")
        case .macbook:
            tr("MacBook Mode", "Modo MacBook")
        case .tv:
            tr("TV Mode", "Modo TV")
        }
    }
}

enum ActiveDisplayMode: String, Sendable, Equatable {
    case macbook
    case tv

    var shortName: String {
        switch self {
        case .macbook: "MacBook"
        case .tv: "TV"
        }
    }

    var label: String {
        switch self {
        case .macbook: "MacBook"
        case .tv: "TV · HDMI"
        }
    }

    var systemImage: String {
        switch self {
        case .macbook: "laptopcomputer"
        case .tv: "tv"
        }
    }

    var hubColumnCount: Int { 4 }
}

@MainActor
@Observable
final class DisplayModeManager {
    var detectedMode: ActiveDisplayMode = .macbook
    var activeScreenName: String = tr("Built-in Display", "Pantalla integrada")
    var activeScreenDetail: String = tr("Built-in", "Integrada")
    /// Connected screens, refreshed when displays change (Settings → Slumber Screen).
    var screenOptions: [SlumberScreenOption] = []
    /// One screen, extended desktop or mirrored (Settings → Screens: Extend / Mirror).
    var arrangement: DisplayArrangement = .single

    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        refreshDisplayState()
        setupObservers()
    }

    func resolvedMode(for preference: DisplayModePreference) -> ActiveDisplayMode {
        switch preference {
        case .macbook:
            return .macbook
        case .tv:
            return .tv
        case .automatic:
            return detectedMode
        }
    }

    func refreshDisplayState(for window: NSWindow? = nil) {
        let options = SlumberScreens.connectedOptions()
        if screenOptions != options {
            screenOptions = options
        }
        let currentArrangement = DisplayMirroring.currentArrangement()
        if arrangement != currentArrangement {
            arrangement = currentArrangement
        }
        let targetScreen = window?.screen ?? NSApplication.shared.mainWindow?.screen ?? NSScreen.main
        guard let screen = targetScreen else {
            detectedMode = .macbook
            activeScreenName = tr("Built-in Display", "Pantalla integrada")
            activeScreenDetail = tr("Built-in", "Integrada")
            return
        }

        activeScreenName = screen.localizedName
        let evaluation = Self.classify(screen: screen)
        detectedMode = evaluation.mode
        activeScreenDetail = evaluation.reason
    }

    private func setupObservers() {
        let screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshDisplayState()
            }
        }

        let windowScreenObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let window = notification.object as? NSWindow
            Task { @MainActor [weak self] in
                self?.refreshDisplayState(for: window)
            }
        }

        observers = [screenObserver, windowScreenObserver]
    }

    /// Distinguishes a real HDMI TV from a MacBook screen or an iPhone/iPad/Sidecar auxiliary screen.
    static func classify(screen: NSScreen) -> (mode: ActiveDisplayMode, reason: String) {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return (.macbook, tr("Built-in Display", "Pantalla integrada"))
        }

        let displayID = CGDirectDisplayID(screenNumber.uint32Value)
        if CGDisplayIsBuiltin(displayID) != 0 {
            return (.macbook, tr("Built-in MacBook Display", "Pantalla integrada del MacBook"))
        }

        let lowerName = screen.localizedName.lowercased()

        // Exclude phones, iPads, and virtual displays (Sidecar, Duet, DeskPad, etc.)
        if isMobileOrVirtual(screen) {
            return (.macbook, tr("Mobile / Virtual Auxiliary Display", "Pantalla auxiliar móvil/virtual"))
        }

        let physicalMM = CGDisplayScreenSize(displayID)
        let diagonalInches: Double = (physicalMM.width > 10 && physicalMM.height > 10)
            ? hypot(Double(physicalMM.width), Double(physicalMM.height)) / 25.4
            : 0

        let tvKeywords = [
            "tv", "bravia", "oled", "qled", "lg ", "samsung", "sony", "hisense", "tcl", "philips", "vizio", "roku", "fire tv", "projector", "proyector",
        ]
        let matchesTVName = tvKeywords.contains(where: { lowerName.contains($0) })

        if matchesTVName {
            let sizeSuffix = diagonalInches >= 20 ? String(format: " (%.0f\")", diagonalInches) : ""
            return (.tv, tr("TV Detected\(sizeSuffix)", "Televisor detectado\(sizeSuffix)"))
        }

        if diagonalInches >= 30.0 {
            return (
                .tv,
                String(
                    format: tr("Large %.0f\" Display (TV / Living Room)", "Pantalla grande %.0f\" (TV/salón)"),
                    diagonalInches
                )
            )
        }

        if diagonalInches > 0 {
            return (
                .macbook,
                String(
                    format: tr("Monitor / Compact %.0f\" Display", "Monitor/pantalla pequeña %.0f\""),
                    diagonalInches
                )
            )
        }

        return (.macbook, tr("Secondary Non-TV Display", "Pantalla secundaria no-TV"))
    }

    /// iPhone, iPad, Sidecar and virtual displays (Duet, DeskPad, BetterDisplay…).
    static func isMobileOrVirtual(_ screen: NSScreen) -> Bool {
        let lowerName = screen.localizedName.lowercased()
        let mobileOrVirtualKeywords = [
            "iphone", "ipad", "sidecar", "duet", "spacedesk", "yam", "virtual", "deskpad", "betterdisplay",
        ]
        return mobileOrVirtualKeywords.contains(where: { lowerName.contains($0) })
    }
}

enum DisplayArrangement: Sendable, Equatable {
    case single
    case extended
    case mirrored
}

/// Switches macOS between *Extend* and *Mirror* for every connected display, like System Settings → Displays.
/// The macOS main display stays the source when mirroring, so the main display setting never changes.
@MainActor
enum DisplayMirroring {
    /// Every connected display, mirrored ones included (`NSScreen.screens` only lists one per mirror set).
    static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return [] }
        return Array(displays.prefix(Int(count)))
    }

    static func currentArrangement() -> DisplayArrangement {
        let displays = onlineDisplays()
        guard displays.count > 1 else { return .single }
        return displays.contains { CGDisplayIsInMirrorSet($0) != 0 } ? .mirrored : .extended
    }

    /// Mirrors every display onto the main display, or splits them back into an extended desktop.
    /// Saved like System Settings does (`.permanently`). Returns `false` if macOS refused the change.
    @discardableResult
    static func setMirrored(_ mirrored: Bool) -> Bool {
        let displays = onlineDisplays()
        guard displays.count > 1 else { return false }
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else { return false }
        let source = CGMainDisplayID()
        for display in displays where display != source {
            let result = CGConfigureDisplayMirrorOfDisplay(config, display, mirrored ? source : kCGNullDirectDisplay)
            guard result == .success else {
                CGCancelDisplayConfiguration(config)
                return false
            }
        }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }
}

extension DisplayModeManager {
    /// Extend ↔ Mirror. Returns the toast to show.
    func toggleMirroring() -> String {
        refreshDisplayState()
        switch arrangement {
        case .single:
            return tr("Connect a second screen to extend or mirror", "Conecta otra pantalla para extender o duplicar")
        case .extended, .mirrored:
            let mirror = arrangement == .extended
            guard DisplayMirroring.setMirrored(mirror) else {
                return tr("macOS could not change the screen mode", "macOS no pudo cambiar el modo de pantallas")
            }
            arrangement = mirror ? .mirrored : .extended
            return mirror
                ? tr("Mirroring screens", "Duplicando pantallas")
                : tr("Extending screens", "Extendiendo pantallas")
        }
    }
}

/// A connected screen Slumber can run on, as listed in **Settings → Display & Scaling → Slumber Screen**.
struct SlumberScreenOption: Identifiable, Equatable, Sendable {
    /// Display UUID (`CGDisplayCreateUUIDFromDisplayID`): survives reconnects and reboots, unlike the display ID.
    let id: String
    let name: String
}

/// Decides which screen Slumber runs on. The Hub window, the Quick Menu and every app Slumber opens
/// go to that same screen, even when it is not the macOS main display (e.g. *Extend* mode with the
/// MacBook kept as main display and the TV as the second screen).
@MainActor
enum SlumberScreens {
    /// Display UUID chosen in Settings; missing = Automatic.
    nonisolated static let preferredScreenIDKey = "slumber.preferredScreenID"
    /// Name of the chosen screen, shown while it is disconnected.
    nonisolated static let preferredScreenNameKey = "slumber.preferredScreenName"

    static var preferredScreenID: String? {
        UserDefaults.standard.string(forKey: preferredScreenIDKey)
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return CGDirectDisplayID(number.uint32Value)
    }

    static func uuid(of screen: NSScreen) -> String? {
        guard let displayID = displayID(of: screen),
              let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else {
            return nil
        }
        return CFUUIDCreateString(nil, uuid) as String?
    }

    /// Compares by display ID: macOS can hand out new `NSScreen` objects for the same display after a change.
    static func isSame(_ lhs: NSScreen?, _ rhs: NSScreen) -> Bool {
        guard let lhs, let lhsID = displayID(of: lhs) else { return false }
        return lhsID == displayID(of: rhs)
    }

    static func screen(withUUID uuid: String) -> NSScreen? {
        NSScreen.screens.first { self.uuid(of: $0) == uuid }
    }

    static func connectedOptions() -> [SlumberScreenOption] {
        NSScreen.screens.compactMap { screen in
            uuid(of: screen).map { SlumberScreenOption(id: $0, name: screen.localizedName) }
        }
    }

    /// Screen chosen in Settings when it is connected; otherwise the automatic pick.
    static func targetScreen() -> NSScreen {
        if let preferredScreenID, let chosen = screen(withUUID: preferredScreenID) {
            return chosen
        }
        return automaticScreen()
    }

    /// The screen the Hub is on right now (it follows the user if they drag the window in windowed mode),
    /// falling back to `targetScreen()` before the window exists.
    static func hubScreen() -> NSScreen {
        if let window = NSApplication.shared.windows.first(where: { $0 is SlumberMainWindow }),
           let screen = window.screen {
            return screen
        }
        return targetScreen()
    }

    /// Automatic: a TV first, then the largest physical external screen, then the MacBook screen.
    /// iPhone/iPad/Sidecar and virtual displays are never picked automatically.
    static func automaticScreen() -> NSScreen {
        let screens = NSScreen.screens
        let externals = screens.filter { screen in
            guard let id = displayID(of: screen) else { return false }
            return CGDisplayIsBuiltin(id) == 0 && !DisplayModeManager.isMobileOrVirtual(screen)
        }
        let largestFirst = externals.sorted { area(of: $0) > area(of: $1) }
        if let tv = largestFirst.first(where: { DisplayModeManager.classify(screen: $0).mode == .tv }) {
            return tv
        }
        if let external = largestFirst.first {
            return external
        }
        let builtIn = screens.first { screen in
            displayID(of: screen).map { CGDisplayIsBuiltin($0) != 0 } ?? false
        }
        return builtIn ?? NSScreen.main ?? screens.first ?? NSScreen()
    }

    /// Physical size when macOS reports it, pixel area otherwise.
    private static func area(of screen: NSScreen) -> Double {
        if let id = displayID(of: screen) {
            let mm = CGDisplayScreenSize(id)
            if mm.width > 10, mm.height > 10 {
                return Double(mm.width * mm.height)
            }
        }
        let scale = screen.backingScaleFactor
        return Double(screen.frame.width * scale * screen.frame.height * scale) / 1_000
    }

    /// Moves the (hidden) pointer to the center of the screen if it is elsewhere, so macOS treats that screen
    /// as the active one and newly opened windows land there. Needs no permission.
    static func moveCursorIfNeeded(to screen: NSScreen) {
        let location = NSEvent.mouseLocation
        guard !NSMouseInRect(location, screen.frame, false) else { return }
        let center = CGPoint(x: screen.frame.midX, y: screen.frame.midY)
        CGWarpMouseCursorPosition(toGlobalTopLeft(center))
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    /// Converts an AppKit point (bottom-left origin) to the global top-left space used by CoreGraphics and Accessibility.
    static func toGlobalTopLeft(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x, y: primaryScreenHeight - point.y)
    }

    /// Converts an AppKit rect (bottom-left origin) to the global top-left space used by CoreGraphics and Accessibility.
    static func toGlobalTopLeft(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryScreenHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    private static var primaryScreenHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }
}

extension AppSettingsStore {
    /// Automatic → each connected screen → Automatic (`forward: false` goes the other way).
    /// A saved screen that is disconnected counts as Automatic.
    func cyclePreferredScreen(forward: Bool = true) {
        let options: [SlumberScreenOption?] = [nil] + SlumberScreens.connectedOptions()
        let index = options.firstIndex { $0?.id == preferredScreenID } ?? 0
        let next = (index + (forward ? 1 : options.count - 1)) % options.count
        setPreferredScreen(options[next])
    }
}
