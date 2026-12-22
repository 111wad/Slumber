import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class AccessibilityControlService {
    var isAccessibilityGranted: Bool = false
    var rescueCursorSpeed: Double = 17.5

    @ObservationIgnored private var activeObserver: NSObjectProtocol?
    @ObservationIgnored private var fullScreenTask: Task<Void, Never>?
    @ObservationIgnored private var rescueCursorTask: Task<Void, Never>?
    @ObservationIgnored private var rightStickVector: CGPoint = .zero
    @ObservationIgnored private var gyroCursorRate: CGPoint = .zero
    @ObservationIgnored private var previousRightTriggerPressed: Bool = false
    /// The click is being held, to drag (the stylus in melonDS).
    @ObservationIgnored private var isPointerPressed = false
    /// melonDS keys by DS button. Read again every time melonDS comes to the front.
    @ObservationIgnored private var melonDSKeys: [MelonDSConfig.Button: CGKeyCode]?
    @ObservationIgnored private var melonDSButtons: Set<MelonDSConfig.Button> = []
    /// The key sent for each held button, kept until it is released.
    @ObservationIgnored private var heldMelonDSKeys: [MelonDSConfig.Button: CGKeyCode] = [:]

    var isInfuseGyroMouseEnabled: Bool = false {
        didSet {
            if !isInfuseGyroMouseEnabled {
                gyroCursorRate = .zero
                if hypot(rightStickVector.x, rightStickVector.y) < 0.20 {
                    stopRescueCursorLoop()
                }
            }
        }
    }

    var gyroMouseSensitivity: Double = 8.0

    init() {
        refreshPermissionStatus()
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshPermissionStatus()
            }
        }
    }

    func refreshPermissionStatus() {
        isAccessibilityGranted = AXIsProcessTrusted()
    }

    func requestAccessibilityPermission() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }

        // If Slumber is running from Xcode (DerivedData), it is not in /Applications:
        // reveal the exact bundle in Finder so it can be dragged directly into the Accessibility list.
        let appURL = Bundle.main.bundleURL
        if !appURL.path.hasPrefix("/Applications/") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                NSWorkspace.shared.activateFileViewerSelecting([appURL])
            }
        }
        refreshPermissionStatus()
    }

    // MARK: - External Apps: Slumber's Screen + Auto Fullscreen

    /// Sends the main window of an app Slumber just opened (Infuse, Plex HTPC, YouTube, Steam, custom apps)
    /// to the Hub's screen, then puts it in native full screen there when `fullScreen` is set
    /// (or when it already was full screen on another screen).
    func prepareExternalWindow(bundleIdentifier: String, fullScreen: Bool) {
        refreshPermissionStatus()
        guard isAccessibilityGranted else {
            SlumberLog.write("[Window] \(bundleIdentifier): no Accessibility permission, window left where macOS put it")
            return
        }

        fullScreenTask?.cancel()
        if bundleIdentifier == "com.valvesoftware.steam" {
            prepareSteamWindow()
            return
        }
        let isChromiumBased = bundleIdentifier == AppLauncherService.vacuumTubeBundleID
        fullScreenTask = Task { @MainActor [weak self] in
                // Wait up to ~6 s for the app to create its main window (allowing extra time for a clean Electron/Chromium startup).
            for attempt in 0..<18 {
                if Task.isCancelled { return }
                let initialDelay = isChromiumBased ? 900 : 550
                try? await Task.sleep(for: .milliseconds(attempt == 0 ? initialDelay : 320))
                guard self != nil, !Task.isCancelled else { return }

                guard let runningApp = NSRunningApplication
                    .runningApplications(withBundleIdentifier: bundleIdentifier)
                    .first else {
                    continue
                }

                // Ensure the app is still in front before manipulating its window
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != bundleIdentifier {
                    continue
                }

                if let window = Self.primaryAXWindow(for: runningApp.processIdentifier) {
                    let targetScreen = SlumberScreens.hubScreen()
                    let wasFullScreen = Self.isWindowFullScreen(window)
                    SlumberLog.write(
                        "[Window] \(bundleIdentifier): \(Self.describe(window)) · hub screen \(targetScreen.localizedName)"
                    )

                    if !Self.isWindow(window, on: targetScreen) {
                        if wasFullScreen {
                            // A full-screen window stays on its screen: leave full screen, move it, and enter again.
                            guard await Self.exitFullScreen(window), !Task.isCancelled else { return }
                        }
                        Self.move(window, to: targetScreen)
                        try? await Task.sleep(for: .milliseconds(250))
                        if !Self.isWindow(window, on: targetScreen) {
                            Self.move(window, to: targetScreen)
                            try? await Task.sleep(for: .milliseconds(250))
                        }
                        guard !Task.isCancelled else { return }
                        SlumberLog.write("[Window] \(bundleIdentifier): moved → \(Self.describe(window))")
                    }

                    guard fullScreen || wasFullScreen else { return }
                    if !wasFullScreen {
                        // Apps that restore their own full screen (Plex HTPC, VacuumTube) may still be animating into
                        // it: forcing it now (green button, Ctrl+Cmd+F) would fight that animation.
                        for _ in 0..<10 {
                            if Self.isWindowFullScreen(window) { return }
                            try? await Task.sleep(for: .milliseconds(150))
                            guard !Task.isCancelled else { return }
                        }
                    }
                    await Self.enterFullScreen(window)
                    SlumberLog.write("[Window] \(bundleIdentifier): full screen forced → \(Self.describe(window))")
                    return
                }
            }
        }
    }

    /// Steam Big Picture (SDL3) is created as a 1280×800 window centered on display 0, the macOS main display
    /// (`webhelper.txt`: `SP BPM_uid0: Created window … pos: 805240832` = `SDL_WINDOWPOS_CENTERED`), then goes
    /// full screen there. Watching every Steam process quickly from the start catches that window before it goes
    /// full screen, so moving it makes Steam go full screen on the Hub's screen. If it is already full screen
    /// elsewhere, it leaves full screen, moves and enters again; if Steam moves it back, it is corrected again.
    /// Every Steam window is handled, not only the largest: on a cold start the desktop window (1429×885) shows up
    /// before Big Picture (1280×800). Watches the full 45 s, since Big Picture can appear late (sign-in, updates).
    /// Every step goes to `~/Library/Logs/Slumber/slumber.log`.
    private func prepareSteamWindow() {
        fullScreenTask = Task { @MainActor [weak self] in
            let start = Date()
            var corrections = 0
            var lastState = ""
            SlumberLog.write("[Steam] watching for Big Picture · hub screen \(SlumberScreens.hubScreen().localizedName)")
            while Date().timeIntervalSince(start) < 45 {
                let elapsed = Date().timeIntervalSince(start)
                try? await Task.sleep(for: .milliseconds(elapsed < 25 ? 100 : 400))
                guard self != nil, !Task.isCancelled else { return }

                let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
                let windows = Self.steamWindows()
                let targetScreen = SlumberScreens.hubScreen()
                let state = windows.isEmpty
                    ? "no Steam window via Accessibility · on screen: \(Self.steamWindowsOnScreen())"
                    : windows.map { "\($0.owner): \(Self.describe($0.window))" }.joined(separator: " | ")
                if "\(front) \(state)" != lastState {
                    lastState = "\(front) \(state)"
                    SlumberLog.write("[Steam] +\(String(format: "%.1f", elapsed))s front \(front) · \(state)")
                }
                // Largest window that is not on the Hub's screen yet (Big Picture once it exists).
                guard front.hasPrefix("com.valvesoftware"),
                      let window = windows.first(where: { !Self.isWindow($0.window, on: targetScreen) })?.window else {
                    continue
                }

                guard corrections < 8 else {
                    SlumberLog.write("[Steam] gave up after \(corrections) corrections")
                    return
                }
                corrections += 1
                let wasFullScreen = Self.isWindowFullScreen(window)
                if wasFullScreen {
                    let exited = await Self.exitFullScreen(window)
                    SlumberLog.write("[Steam] leave full screen: \(exited ? "ok" : "refused") → \(Self.describe(window))")
                    guard exited, !Task.isCancelled else { continue }
                }
                let result = Self.move(window, to: targetScreen)
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                SlumberLog.write("[Steam] move (\(result)) → \(Self.describe(window))")
                if wasFullScreen, Self.isWindow(window, on: targetScreen) {
                    await Self.enterFullScreen(window, allowKeyboardFallback: false)
                    SlumberLog.write("[Steam] enter full screen → \(Self.describe(window))")
                }
            }
            SlumberLog.write("[Steam] stopped watching after 45 s")
        }
    }

    /// Visible windows of any Steam process (its UI can live in helpers), at least 640×360, largest first.
    private static func steamWindows() -> [(window: AXUIElement, owner: String)] {
        var found: [(window: AXUIElement, owner: String, area: CGFloat)] = []
        for app in NSWorkspace.shared.runningApplications
        where app.bundleIdentifier?.hasPrefix("com.valvesoftware") == true {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            var windowsRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
                  let windows = windowsRef as? [AXUIElement] else { continue }
            for window in windows {
                var minimizedRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
                   (minimizedRef as? Bool) == true {
                    continue
                }
                guard let frame = frame(of: window), frame.width >= 640, frame.height >= 360 else { continue }
                found.append((window, app.bundleIdentifier ?? "?", frame.width * frame.height))
            }
        }
        return found.sorted { $0.area > $1.area }.map { ($0.window, $0.owner) }
    }

    /// Steam windows macOS reports on screen (owner and bounds only, no Screen Recording permission needed),
    /// to tell an Accessibility problem from a missing window in the log.
    private static func steamWindowsOnScreen() -> String {
        let steamPIDs = Set(NSWorkspace.shared.runningApplications
            .filter { $0.bundleIdentifier?.hasPrefix("com.valvesoftware") == true }
            .map(\.processIdentifier))
        guard !steamPIDs.isEmpty else { return "Steam not running" }
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return "unknown" }
        let found = windows.compactMap { info -> String? in
            guard let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, steamPIDs.contains(pid),
                  let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary),
                  bounds.width >= 200 else { return nil }
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            return "\(Int(bounds.minX)),\(Int(bounds.minY)) \(Int(bounds.width))×\(Int(bounds.height)) layer \(layer)"
        }
        return found.isEmpty ? "none" : found.joined(separator: " | ")
    }

    /// "1710,0 1280×800 · full screen · on Built-in Retina Display" for the log.
    private static func describe(_ window: AXUIElement) -> String {
        guard let frame = frame(of: window) else { return "no geometry" }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let screenName = NSScreen.screens
            .first { SlumberScreens.toGlobalTopLeft($0.frame).contains(center) }?.localizedName ?? "no screen"
        let fullScreen = isWindowFullScreen(window) ? "full screen" : "windowed"
        return "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))×\(Int(frame.height)) · \(fullScreen) · on \(screenName)"
    }

    /// Native full screen: AXFullScreen, then the green button, then (if allowed) Ctrl + Cmd + F.
    private static func enterFullScreen(_ window: AXUIElement, allowKeyboardFallback: Bool = true) async {
        if isWindowFullScreen(window) {
            return
        }

        // 1) Direct attempt via the AXFullScreen attribute
        let axResult = AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanTrue)
        if axResult == .success {
            try? await Task.sleep(for: .milliseconds(380))
            if isWindowFullScreen(window) {
                return
            }
        }

        // 2) Native green button (very reliable in Mac Catalyst apps such as Infuse)
        if pressFullScreenButton(on: window) {
            try? await Task.sleep(for: .milliseconds(420))
            if isWindowFullScreen(window) {
                return
            }
        }

        // 3) Standard macOS fallback: Ctrl + Cmd + F
        if allowKeyboardFallback {
            postKeyPress(keyCode: CGKeyCode(kVK_ANSI_F), flags: [.maskControl, .maskCommand])
        }
    }

    /// Toggles full screen in the app currently in the foreground (controller shortcut or remapped button).
    func toggleFrontmostAppFullScreen() {
        refreshPermissionStatus()
        guard isAccessibilityGranted else { return }

        Task { @MainActor in
            if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
               let window = Self.primaryAXWindow(for: pid) {
                let currentlyFull = Self.isWindowFullScreen(window)
                let result = AXUIElementSetAttributeValue(
                    window,
                    "AXFullScreen" as CFString,
                    currentlyFull ? kCFBooleanFalse : kCFBooleanTrue
                )
                if result == .success {
                    try? await Task.sleep(for: .milliseconds(320))
                    if Self.isWindowFullScreen(window) != currentlyFull {
                        return
                    }
                }
                if Self.pressFullScreenButton(on: window) {
                    return
                }
            }

            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_F), flags: [.maskControl, .maskCommand])
        }
    }

    /// Cleanly closes the external app in front (never closes Slumber or critical macOS processes).
    /// Returns the name of the closed app if a close command was sent.
    func quitFrontmostExternalApp() -> String? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bundleID = front.bundleIdentifier else {
            return nil
        }

        let protected: Set<String> = [
            Bundle.main.bundleIdentifier ?? "com.alvarowadpersonalteam.slumber",
            "com.apple.finder",
            "com.apple.dock",
            "com.apple.WindowManager",
            "com.apple.loginwindow",
            "com.apple.SystemUIServer",
            "com.apple.controlcenter",
        ]
        guard !protected.contains(bundleID) else { return nil }

        let appName = front.localizedName ?? tr("the application", "la aplicación")
        AppLauncherService.requestQuit(front)
        return appName
    }

    // MARK: - Part 4: Infuse and Plex HTPC Controller Support + Rescue Pointer

    static let infuseBundleID = "com.firecore.infuse"

    static let gamepadControlledExternalBundleIDs: Set<String> = AppLauncherService.pointerBundleIDs.union([
        infuseBundleID,
        AppLauncherService.plexHTPCBundleID,
    ])

    func handleExternalMediaAppAction(_ action: GamepadAction, isVacuumTubeManaged: Bool = false) {
        guard isAccessibilityGranted,
              let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else {
            return
        }

        if frontBundle == AppLauncherService.vacuumTubeBundleID {
            guard isVacuumTubeManaged else { return }
            handleVacuumTubeAction(action)
            return
        }

        guard Self.gamepadControlledExternalBundleIDs.contains(frontBundle) else {
            return
        }

        if frontBundle == HubPackageApp.melonDSBundleID {
            handleMelonDSAction(action)
            return
        }

        switch action {
        case .up:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_UpArrow))
        case .down:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_DownArrow))
        case .left:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_LeftArrow))
        case .right:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_RightArrow))
        case .confirm:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Return))
        case .back:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Escape))
        case .secondary:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Space))
        case .leftShoulder, .l4:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_LeftArrow))
        case .rightShoulder, .r4:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_RightArrow))
        case .tertiary:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_I))
        case .leftTrigger, .rightTrigger, .menu, .options, .home, .share, .profile, .pl, .pr, .rightStickClick:
            break
        }
    }

    private enum MelonDSWindow {
        case emulator, inputSettings, dialog
    }

    /// Menu keys, only for melonDS's dialogs: in the emulator window the buttons belong to the game, and in its input
    /// settings it is waiting for the button to assign.
    private func handleMelonDSAction(_ action: GamepadAction) {
        switch action {
        case .up, .down, .left, .right, .confirm, .back: break
        default: return
        }
        guard Self.frontMelonDSWindow() == .dialog else { return }
        switch action {
        case .up: Self.postKeyPress(keyCode: CGKeyCode(kVK_UpArrow))
        case .down: Self.postKeyPress(keyCode: CGKeyCode(kVK_DownArrow))
        case .left: Self.postKeyPress(keyCode: CGKeyCode(kVK_LeftArrow))
        case .right: Self.postKeyPress(keyCode: CGKeyCode(kVK_RightArrow))
        case .confirm: Self.postKeyPress(keyCode: CGKeyCode(kVK_Return))
        case .back: Self.postKeyPress(keyCode: CGKeyCode(kVK_Escape))
        default: break
        }
    }

    /// Holds melonDS's own keys while the controller's buttons are held, so games work without assigning anything.
    /// Buttons go by position, like on a DS: the right one is A and the bottom one is B.
    private func updateMelonDSButtons(from snapshot: GamepadSnapshot) {
        let keys = melonDSKeys ?? MelonDSConfig.keysForController()
        melonDSKeys = keys
        let state: [(MelonDSConfig.Button, Bool)] = [
            (.a, snapshot.buttonB), (.b, snapshot.buttonA), (.x, snapshot.buttonY), (.y, snapshot.buttonX),
            (.l, snapshot.leftShoulder), (.r, snapshot.rightShoulder),
            (.start, snapshot.buttonMenu), (.select, snapshot.buttonOptions),
            (.up, snapshot.dpadUp || snapshot.leftY > 0.5), (.down, snapshot.dpadDown || snapshot.leftY < -0.5),
            (.left, snapshot.dpadLeft || snapshot.leftX < -0.5), (.right, snapshot.dpadRight || snapshot.leftX > 0.5),
        ]
        let pressed = Set(state.filter(\.1).map(\.0))
        let started = pressed.subtracting(melonDSButtons)
        melonDSButtons = pressed

        releaseMelonDSButtons(Set(heldMelonDSKeys.keys).subtracting(pressed))
        guard !started.isEmpty else { return }
        guard Self.frontMelonDSWindow() == .emulator else {
            // The user may be changing the keys right now.
            melonDSKeys = nil
            return
        }
        for button in started {
            guard let key = keys[button] else { continue }
            Self.postKey(key, down: true)
            heldMelonDSKeys[button] = key
        }
    }

    private func releaseMelonDSButtons(_ buttons: Set<MelonDSConfig.Button>) {
        for button in buttons {
            if let key = heldMelonDSKeys.removeValue(forKey: button) { Self.postKey(key, down: false) }
        }
    }

    private func stopMelonDSInput() {
        releaseMelonDSButtons(Set(heldMelonDSKeys.keys))
        melonDSButtons = []
        melonDSKeys = nil
    }

    /// Titles: "melonDS 1.1" or "[60/60] melonDS 1.1" for the emulator, "Emu settings - melonDS" for its dialogs.
    /// Anything unclear counts as the emulator, so a game never gets stray keys.
    private static func frontMelonDSWindow() -> MelonDSWindow {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return .emulator }
        guard let window = primaryAXWindow(for: pid, timeout: 0.25) else { return .emulator }
        AXUIElementSetMessagingTimeout(window, 0.25)
        func string(_ attribute: String) -> String {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(window, attribute as CFString, &value)
            return value as? String ?? ""
        }
        let title = string(kAXTitleAttribute)
        if title.hasPrefix("Input and hotkeys") { return .inputSettings }
        if title.hasPrefix("melonDS") || title.hasPrefix("[") { return .emulator }
        return title.isEmpty && string(kAXSubroleAttribute) != kAXDialogSubrole ? .emulator : .dialog
    }

    /// Clean mapping for VacuumTube when `controller_support` is disabled in its `config.json`:
    /// prevents `Menu`, `View`, or `L3` from changing VacuumTube's internal volume and leaves those buttons fully available to Slumber.
    private func handleVacuumTubeAction(_ action: GamepadAction) {
        switch action {
        case .up:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_UpArrow))
        case .down:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_DownArrow))
        case .left:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_LeftArrow))
        case .right:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_RightArrow))
        case .confirm:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Return))
        case .back:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Escape))
        case .secondary:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Space))
        case .tertiary:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_S))
        case .leftShoulder:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_LeftArrow))
        case .rightShoulder:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_RightArrow))
        case .rightStickClick:
            // VacuumTube long-press shortcut (`keybinds.js`): opens the video's context menu (Watch Later, queue, channel…).
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Return), flags: .maskShift)
        case .share:
            // Native VacuumTube shortcut for toggling subtitles (CC).
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_C))
        case .leftTrigger, .rightTrigger, .menu, .options, .home, .profile, .l4, .r4, .pl, .pr:
            break
        }
    }

    /// Executes YouTube / VacuumTube-specific actions assigned in the YouTube TV profile.
    func performYouTubeAction(_ action: SystemControlAction) {
        guard isAccessibilityGranted,
              let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              frontBundle == AppLauncherService.vacuumTubeBundleID else {
            return
        }

        switch action {
        case .youtubePlayPause:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Space))
        case .youtubeToggleCaptions:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_C))
        case .youtubeOpenSearch:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_S))
        case .youtubeSpeedDown:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_A))
        case .youtubeSpeedUp:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_D))
        case .vacuumTubeOpenSettings:
            guard frontBundle == AppLauncherService.vacuumTubeBundleID else { return }
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_O), flags: .maskControl)
        case .youtubeCopyVideoURL:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_C), flags: [.maskControl, .maskShift])
        default:
            break
        }
    }

    /// Executes Infuse-specific actions by sending its official macOS keyboard shortcuts (Firecore).
    /// Acts only when Infuse is in front and Slumber has Accessibility permission.
    func performInfuseAction(_ action: SystemControlAction) {
        guard isAccessibilityGranted,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.infuseBundleID else {
            return
        }

        let controlCommand: CGEventFlags = [.maskControl, .maskCommand]
        switch action {
        case .infusePlayPause:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Space))
        case .infuseBack:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Escape))
        case .infuseMouseClick:
            Self.postLeftMouseClickAtCurrentLocation()
        case .infuseToggleSubtitles:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_G), flags: controlCommand)
        case .infuseCycleSubtitles:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_S), flags: controlCommand)
        case .infuseCycleAudio:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_A), flags: controlCommand)
        case .infuseAdvancedOptions:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_S), flags: .maskCommand)
        case .infuseNextVideo:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_RightArrow), flags: .maskShift)
        case .infusePreviousVideo:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_LeftArrow), flags: .maskShift)
        case .infuseNextChapter:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_RightArrow), flags: .maskCommand)
        case .infusePreviousChapter:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_LeftArrow), flags: .maskCommand)
        case .infusePictureInPicture:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_P), flags: controlCommand)
        case .infuseFloatOnTop:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_T), flags: controlCommand)
        case .infuseToggleMultiSelect:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_E), flags: .maskCommand)
        case .infuseSeekForward:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_RightArrow))
        case .infuseSeekBackward:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_LeftArrow))
        case .infuseSpeedUp:
            Self.performInfuseSpeedShortcut(.increase)
        case .infuseSpeedDown:
            Self.performInfuseSpeedShortcut(.decrease)
        case .infuseNormalSpeed:
            Self.performInfuseSpeedShortcut(.normal)
        case .infuseVolumeUp:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_UpArrow))
        case .infuseVolumeDown:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_DownArrow))
        case .infuseMute:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_DownArrow), flags: [.maskShift, .maskCommand])
        case .infuseToggleFullScreen:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_F), flags: controlCommand)
        default:
            break
        }
    }

    /// Executes Plex HTPC-specific actions by sending shortcuts from its native keymap (`keyboard.json`).
    /// Acts only when Plex HTPC is in front and Slumber has Accessibility permission.
    func performPlexHTPCAction(_ action: SystemControlAction) {
        guard isAccessibilityGranted,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == AppLauncherService.plexHTPCBundleID else {
            return
        }

        switch action {
        case .plexPlayPause:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Space))
        case .plexSearch:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_F), flags: .maskCommand)
        case .plexInfo:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_I))
        case .plexToggleSubtitles:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_S))
        case .plexCycleSubtitles:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_L))
        case .plexCycleAudio:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_A))
        case .plexStop:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_X))
        case .plexHome:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_H))
        case .plexContextMenu:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_M))
        case .plexPreviousChapter:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Home))
        case .plexNextChapter:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_End))
        case .plexAspectRatio:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_Z))
        case .plexMarkWatched:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_W))
        default:
            break
        }
    }

    func stopRescueCursor() {
        stopRescueCursorLoop()
        gyroCursorRate = .zero
        previousRightTriggerPressed = false
        setPointerPressed(false)
        stopMelonDSInput()
    }

    func updateRescueCursor(from snapshot: GamepadSnapshot, isControlledAppFrontmost: Bool) {
        guard isAccessibilityGranted, isControlledAppFrontmost else {
            stopRescueCursorLoop()
            gyroCursorRate = .zero
            previousRightTriggerPressed = false
            setPointerPressed(false)
            stopMelonDSInput()
            return
        }

        // Plex keeps direct click on RT (R3 toggles full screen). In Infuse, clicking is an R3 binding and R2
        // is reserved as a modifier for audio and subtitle combos.
        let triggerPressed = snapshot.rightTrigger > 0.65
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        if AppLauncherService.pointerBundleIDs.contains(frontBundle) {
            // Held as long as the trigger, to drag the stylus.
            setPointerPressed(triggerPressed)
            updateMelonDSButtons(from: snapshot)
        } else if frontBundle != Self.infuseBundleID,
           !previousRightTriggerPressed && triggerPressed {
            Self.postLeftMouseClickAtCurrentLocation()
        }
        previousRightTriggerPressed = triggerPressed

        let rx = Double(snapshot.rightX)
        let ry = Double(snapshot.rightY)
        let magnitude = hypot(rx, ry)

        if magnitude >= 0.20 {
        rightStickVector = CGPoint(x: rx, y: -ry) // Y inverted for macOS screen coordinates
        } else {
            rightStickVector = .zero
        }

        guard magnitude >= 0.20 || hypot(gyroCursorRate.x, gyroCursorRate.y) > 0.5 else {
            stopRescueCursorLoop()
            return
        }

        startRescueCursorLoopIfNeeded()
    }

    func updateInfuseGyroMouse(from sample: HIDGyroMotionSample?) {
        guard isInfuseGyroMouseEnabled,
              isAccessibilityGranted,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.infuseBundleID,
              let sample else {
            gyroCursorRate = .zero
            if hypot(rightStickVector.x, rightStickVector.y) < 0.20 {
                stopRescueCursorLoop()
            }
            return
        }

        func removeDeadZone(_ rate: Double) -> Double {
            let threshold = 1.8
            let magnitude = abs(rate)
            guard magnitude > threshold else { return 0 }
            return copysign(min(magnitude - threshold, 75), rate)
        }

        // Y rotation moves the pointer left/right; X rotation moves it up/down.
        gyroCursorRate = CGPoint(
            x: removeDeadZone(sample.gyroYDegreesPerSecond),
            y: -removeDeadZone(sample.gyroXDegreesPerSecond)
        )

        if hypot(gyroCursorRate.x, gyroCursorRate.y) > 0.5 {
            startRescueCursorLoopIfNeeded()
        } else if hypot(rightStickVector.x, rightStickVector.y) < 0.20 {
            stopRescueCursorLoop()
        }
    }

    private func startRescueCursorLoopIfNeeded() {
        guard rescueCursorTask == nil else { return }
        rescueCursorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
                let gyroMagnitude = hypot(self.gyroCursorRate.x, self.gyroCursorRate.y)
                let usesGyro = self.isInfuseGyroMouseEnabled
                    && frontID == Self.infuseBundleID
                    && gyroMagnitude > 0.5
                let vec = usesGyro ? self.gyroCursorRate : self.rightStickVector
                let mag = hypot(vec.x, vec.y)
                if mag < 0.20 || !Self.gamepadControlledExternalBundleIDs.contains(frontID) {
                    break
                }

                let dx: Double
                let dy: Double
                if usesGyro {
        // Converts degrees/second to points per tick at 60 Hz.
                    let tickSeconds = 1.0 / 60.0
                    dx = vec.x * self.gyroMouseSensitivity * tickSeconds
                    dy = vec.y * self.gyroMouseSensitivity * tickSeconds
                } else {
                    // Smooth stick curve: precision for small tilts, speed near the limit.
                    let speed = self.rescueCursorSpeed * pow(min(mag, 1.0), 1.65)
                    dx = (vec.x / mag) * speed
                    dy = (vec.y / mag) * speed
                }
                Self.moveCursor(dx: dx, dy: dy, dragging: self.isPointerPressed)

                try? await Task.sleep(for: .milliseconds(16))
            }
            self?.rescueCursorTask = nil
        }
    }

    private func stopRescueCursorLoop() {
        rescueCursorTask?.cancel()
        rescueCursorTask = nil
        rightStickVector = .zero
    }

    // MARK: - Low-Level AX & CGEvent Helpers

    /// `timeout`: seconds to wait for a busy app. 0 is the system's default.
    private static func primaryAXWindow(for pid: pid_t, timeout: Float = 0) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, timeout)

        var focusedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedRef) == .success,
           let focusedRef {
            return (focusedRef as! AXUIElement)
        }

        var mainRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &mainRef) == .success,
           let mainRef {
            return (mainRef as! AXUIElement)
        }

        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let windows = windowsRef as? [AXUIElement],
           let first = windows.first {
            return first
        }

        return nil
    }

    /// Window frame in the global top-left space Accessibility uses.
    private static func frame(of window: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionRef, let sizeRef,
              CFGetTypeID(positionRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionRef as! AXValue, .cgPoint, &origin),
              AXValueGetValue(sizeRef as! AXValue, .cgSize, &size) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    /// Whether the window's center is on `screen`. Unknown geometry counts as yes so the window is left alone.
    private static func isWindow(_ window: AXUIElement, on screen: NSScreen) -> Bool {
        guard let frame = frame(of: window) else { return true }
        return SlumberScreens.toGlobalTopLeft(screen.frame).contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    /// Centers the window on `screen` keeping its size (shrunk to fit). A borderless window that covers its whole
    /// screen (e.g. Steam Big Picture) is stretched over the whole target screen instead.
    @discardableResult
    private static func move(_ window: AXUIElement, to screen: NSScreen) -> String {
        guard let current = frame(of: window) else { return "no geometry" }
        let center = CGPoint(x: current.midX, y: current.midY)
        let currentScreen = NSScreen.screens.first { SlumberScreens.toGlobalTopLeft($0.frame).contains(center) }
        let coversWholeScreen = currentScreen.map {
            abs(current.width - $0.frame.width) < 2 && abs(current.height - $0.frame.height) < 2
        } ?? false

        let destination: CGRect
        if coversWholeScreen {
            destination = SlumberScreens.toGlobalTopLeft(screen.frame)
        } else {
            let visible = SlumberScreens.toGlobalTopLeft(screen.visibleFrame)
            let width = min(current.width, visible.width)
            let height = min(current.height, visible.height)
            destination = CGRect(
                x: (visible.midX - width / 2).rounded(),
                y: (visible.midY - height / 2).rounded(),
                width: width,
                height: height
            )
        }

        var origin = destination.origin
        var size = destination.size
        guard let positionValue = AXValueCreate(.cgPoint, &origin),
              let sizeValue = AXValueCreate(.cgSize, &size) else { return "no AXValue" }
        // Position → size → position: the window first lands on the new screen, then gets a size that fits it,
        // then is re-centered in case the app clamped the size.
        let first = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        let resize = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        let second = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        return "position \(first.rawValue)/\(second.rawValue) size \(resize.rawValue)"
    }

    /// Leaves native full screen and waits for the Space animation to end. `false` if the window stayed full screen.
    private static func exitFullScreen(_ window: AXUIElement) async -> Bool {
        AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanFalse)
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(100))
            if !isWindowFullScreen(window) {
                // AX reports the change before the animation ends; moving the window during it does nothing.
                try? await Task.sleep(for: .milliseconds(450))
                return true
            }
        }
        if pressFullScreenButton(on: window) {
            try? await Task.sleep(for: .milliseconds(900))
        }
        return !isWindowFullScreen(window)
    }

    private static func isWindowFullScreen(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &value)
        if status == .success, let boolVal = value as? Bool {
            return boolVal
        }
        return false
    }

    private static func pressFullScreenButton(on window: AXUIElement) -> Bool {
        var buttonRef: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(window, kAXFullScreenButtonAttribute as CFString, &buttonRef)
        guard status == .success, let buttonRef else { return false }
        let button = buttonRef as! AXUIElement
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }

    private enum InfuseSpeedShortcut {
        case increase // ⇧]
        case decrease // ⇧[
        case normal   // ⇧⌘[
    }

    /// Triggers Infuse's speed shortcuts in a way that works with Spanish ISO and ANSI US keyboards:
    /// 1) First tries to press the actual Infuse menu item through `AXMenuBar` (independent of keyboard layout).
    /// 2) If it is not in `AXMenuBar`, translates the `[` or `]` character with `UCKeyTranslate` using the active layout
    ///    to avoid hitting the `` ` `` / `^` dead key on a Spanish ISO keyboard.
    private static func performInfuseSpeedShortcut(_ shortcut: InfuseSpeedShortcut) {
        let targetChar: String = (shortcut == .increase) ? "]" : "["
        let wantsCommand: Bool = (shortcut == .normal)

        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           triggerMenuItemByShortcut(pid: pid, cmdChar: targetChar, requiresShift: true, requiresCommand: wantsCommand) {
            return
        }

        var requiredFlags: CGEventFlags = [.maskShift]
        if wantsCommand {
            requiredFlags.insert(.maskCommand)
        }

        if let resolved = resolveKeyCodeForCharacter(Character(targetChar)) {
            postKeyPress(keyCode: resolved.keyCode, flags: requiredFlags.union(resolved.modifiers))
        } else {
            let fallbackKey = (shortcut == .increase) ? CGKeyCode(kVK_ANSI_RightBracket) : CGKeyCode(kVK_ANSI_LeftBracket)
            postKeyPress(keyCode: fallbackKey, flags: requiredFlags)
        }
    }

    private static func triggerMenuItemByShortcut(
        pid: pid_t,
        cmdChar: String,
        requiresShift: Bool,
        requiresCommand: Bool
    ) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBarRef else {
            return false
        }
        let menuBar = menuBarRef as! AXUIElement
        return searchAndPressMenuItem(
            in: menuBar,
            cmdChar: cmdChar,
            requiresShift: requiresShift,
            requiresCommand: requiresCommand,
            depth: 0
        )
    }

    private static func searchAndPressMenuItem(
        in element: AXUIElement,
        cmdChar: String,
        requiresShift: Bool,
        requiresCommand: Bool,
        depth: Int
    ) -> Bool {
        guard depth <= 5 else { return false }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else {
            return false
        }

        for child in children {
            var charRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(child, kAXMenuItemCmdCharAttribute as CFString, &charRef) == .success,
               let itemChar = charRef as? String,
               itemChar == cmdChar {
                var modRef: CFTypeRef?
                let mods: Int = if AXUIElementCopyAttributeValue(child, kAXMenuItemCmdModifiersAttribute as CFString, &modRef) == .success,
                                   let num = modRef as? NSNumber {
                    num.intValue
                } else {
                    0
                }
                // AXMenuItemModifiers: bit 0 is Shift; bit 3 means no Command key.
                let hasShift = (mods & 0x01) != 0
                let noCommand = (mods & 0x08) != 0
                let hasCommand = !noCommand
                if hasShift == requiresShift && hasCommand == requiresCommand {
                    if AXUIElementPerformAction(child, kAXPressAction as CFString) == .success {
                        return true
                    }
                }
            }

            if searchAndPressMenuItem(
                in: child,
                cmdChar: cmdChar,
                requiresShift: requiresShift,
                requiresCommand: requiresCommand,
                depth: depth + 1
            ) {
                return true
            }
        }
        return false
    }

    private static func resolveKeyCodeForCharacter(_ target: Character) -> (keyCode: CGKeyCode, modifiers: CGEventFlags)? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let rawLayoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let layoutData = unsafeBitCast(rawLayoutData, to: CFData.self)
        guard let bytePtr = CFDataGetBytePtr(layoutData) else { return nil }
        let keyboardLayout = UnsafeRawPointer(bytePtr).assumingMemoryBound(to: UCKeyboardLayout.self)
        let kbdType = UInt32(LMGetKbdType())

        let candidateModifiers: [(carbonMod: UInt32, cgFlags: CGEventFlags)] = [
            (0, []),
            (UInt32(optionKey >> 8), .maskAlternate),
            (UInt32(shiftKey >> 8), .maskShift),
            (UInt32((optionKey | shiftKey) >> 8), [.maskAlternate, .maskShift]),
        ]

        for candidate in candidateModifiers {
            for code in UInt16(0)..<UInt16(128) {
                var deadKeyState: UInt32 = 0
                var chars = [UniChar](repeating: 0, count: 4)
                var actualLength: Int = 0
                let status = UCKeyTranslate(
                    keyboardLayout,
                    code,
                    UInt16(kUCKeyActionDisplay),
                    candidate.carbonMod,
                    kbdType,
                    OptionBits(kUCKeyTranslateNoDeadKeysBit),
                    &deadKeyState,
                    chars.count,
                    &actualLength,
                    &chars
                )
                guard status == noErr, actualLength > 0, deadKeyState == 0 else { continue }
                let produced = String(utf16CodeUnits: chars, count: actualLength)
                if produced.count == 1, produced.first == target {
                    return (CGKeyCode(code), candidate.cgFlags)
                }
            }
        }
        return nil
    }

    /// Modifier keys pressed around a shortcut, outermost first.
    private static let shortcutModifierKeys: [(flag: CGEventFlags, keyCode: Int)] = [
        (.maskCommand, kVK_Command),
        (.maskControl, kVK_Control),
        (.maskAlternate, kVK_Option),
        (.maskShift, kVK_Shift),
    ]

    /// Sends a key press. A shortcut presses and releases its modifier keys like a real keyboard, and every event
    /// carries exactly the modifiers it needs: an event built from the HID state otherwise inherits any modifier the
    /// system still believes is held. After a Ctrl+Cmd+F, Plex HTPC received every arrow as Ctrl+arrow and ignored it.
    private static func postKeyPress(keyCode: CGKeyCode, flags: CGEventFlags = []) {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        let modifiers = shortcutModifierKeys.filter { flags.contains($0.flag) }
        var held: CGEventFlags = []
        for modifier in modifiers {
            held.insert(modifier.flag)
            postKey(source: source, keyCode: CGKeyCode(modifier.keyCode), down: true, modifiers: held)
        }
        postKey(source: source, keyCode: keyCode, down: true, modifiers: flags)
        postKey(source: source, keyCode: keyCode, down: false, modifiers: flags)
        for modifier in modifiers.reversed() {
            held.remove(modifier.flag)
            postKey(source: source, keyCode: CGKeyCode(modifier.keyCode), down: false, modifiers: held)
        }
    }

    private static func postKey(_ keyCode: CGKeyCode, down: Bool) {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        postKey(source: source, keyCode: keyCode, down: down, modifiers: [])
    }

    private static func postKey(source: CGEventSource, keyCode: CGKeyCode, down: Bool, modifiers: CGEventFlags) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down) else { return }
        // Keep the key's own bits (numeric pad and fn on arrows) and set the modifiers to exactly `modifiers`.
        let ownBits = event.flags.intersection([.maskNumericPad, .maskSecondaryFn, .maskNonCoalesced])
        event.flags = ownBits.union(modifiers)
        event.post(tap: .cghidEventTap)
    }

    private static func moveCursor(dx: Double, dy: Double, dragging: Bool = false) {
        guard let currentEvent = CGEvent(source: nil) else { return }
        let current = currentEvent.location

        let displayBounds = NSScreen.screens
            .map { $0.frame }
            .reduce(CGRect.null) { $0.union($1) }
        let maxX = max(1, displayBounds.maxX - 1)
        let maxY = max(1, displayBounds.maxY - 1)

        let nextPoint = CGPoint(
            x: min(max(0, current.x + dx), maxX),
            y: min(max(0, current.y + dy), maxY)
        )

        if let moveEvent = CGEvent(
            mouseEventSource: nil,
            mouseType: dragging ? .leftMouseDragged : .mouseMoved,
            mouseCursorPosition: nextPoint,
            mouseButton: .left
        ) {
            moveEvent.post(tap: .cghidEventTap)
        }
    }

    private func setPointerPressed(_ pressed: Bool) {
        guard pressed != isPointerPressed, let location = CGEvent(source: nil)?.location else { return }
        isPointerPressed = pressed
        CGEvent(
            mouseEventSource: nil,
            mouseType: pressed ? .leftMouseDown : .leftMouseUp,
            mouseCursorPosition: location,
            mouseButton: .left
        )?.post(tap: .cghidEventTap)
    }

    private static func postLeftMouseClickAtCurrentLocation() {
        guard let currentEvent = CGEvent(source: nil) else { return }
        let point = currentEvent.location

        guard let down = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseDown,
            mouseCursorPosition: point,
            mouseButton: .left
        ),
        let up = CGEvent(
            mouseEventSource: nil,
            mouseType: .leftMouseUp,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            return
        }

        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
