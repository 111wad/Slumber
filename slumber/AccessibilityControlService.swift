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
    @ObservationIgnored private var previousRightStickClicked: Bool = false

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

        // Si Slumber se ejecuta desde Xcode (DerivedData), no está en /Applications:
        // revelamos el bundle exacto en Finder para poder arrastrarlo directamente a la lista de Accesibilidad.
        let appURL = Bundle.main.bundleURL
        if !appURL.path.hasPrefix("/Applications/") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                NSWorkspace.shared.activateFileViewerSelecting([appURL])
            }
        }
        refreshPermissionStatus()
    }

    // MARK: - Auto Fullscreen on External Apps

    /// Intenta pasar a pantalla completa nativa la ventana principal de la app recién lanzada (Infuse, Plex HTPC, apps propias).
    func forceFullScreen(bundleIdentifier: String) {
        refreshPermissionStatus()
        guard isAccessibilityGranted else { return }

        fullScreenTask?.cancel()
        fullScreenTask = Task { @MainActor [weak self] in
            // Esperamos hasta ~6 s a que la app cree su ventana principal
            for attempt in 0..<18 {
                if Task.isCancelled { return }
                try? await Task.sleep(for: .milliseconds(attempt == 0 ? 550 : 320))
                guard self != nil, !Task.isCancelled else { return }

                guard let runningApp = NSRunningApplication
                    .runningApplications(withBundleIdentifier: bundleIdentifier)
                    .first else {
                    continue
                }

                // Aseguramos que la app siga al frente antes de manipular su ventana
                if NSWorkspace.shared.frontmostApplication?.bundleIdentifier != bundleIdentifier {
                    continue
                }

                if let window = Self.primaryAXWindow(for: runningApp.processIdentifier) {
                    if Self.isWindowFullScreen(window) {
                        return
                    }

                    // 1) Intento directo vía atributo AXFullScreen
                    let axResult = AXUIElementSetAttributeValue(
                        window,
                        "AXFullScreen" as CFString,
                        kCFBooleanTrue
                    )
                    if axResult == .success {
                        try? await Task.sleep(for: .milliseconds(380))
                        if Self.isWindowFullScreen(window) {
                            return
                        }
                    }

                    // 2) Botón verde nativo (muy fiable en apps Mac Catalyst como Infuse)
                    if Self.pressFullScreenButton(on: window) {
                        try? await Task.sleep(for: .milliseconds(420))
                        if Self.isWindowFullScreen(window) {
                            return
                        }
                    }

                    // 3) Respaldo estándar de macOS: Ctrl + Cmd + F
                    Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_F), flags: [.maskControl, .maskCommand])
                    return
                }
            }
        }
    }

    /// Alterna pantalla completa en la app que esté actualmente en primer plano (atajo de mando o botón remapeado).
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

    /// Cierra limpiamente la aplicación externa que esté al frente (nunca cierra Slumber ni procesos críticos de macOS).
    /// Devuelve el nombre de la app cerrada si se envió la orden de cierre.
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

        let appName = front.localizedName ?? "la aplicación"
        front.terminate()
        return appName
    }

    // MARK: - Parte 4: Control con mando para Infuse y Plex HTPC + puntero de rescate

    static let infuseBundleID = "com.firecore.infuse"

    static let gamepadControlledExternalBundleIDs: Set<String> = [
        infuseBundleID,
        AppLauncherService.plexHTPCBundleID,
    ]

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

    /// Mapeo limpio para VacuumTube cuando `controller_support` está desactivado en su `config.json`:
    /// evita que `Menú`, `View` o `L3` alteren el volumen interno de VacuumTube y deja esos botones 100 % para Slumber.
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
            // Atajo de pulsación larga en VacuumTube (`keybinds.js`): abre menú contextual del vídeo (Ver más tarde, cola, canal…).
            Self.postKeyPress(keyCode: CGKeyCode(kVK_Return), flags: .maskShift)
        case .share:
            // Atajo nativo de VacuumTube para alternar subtítulos (CC).
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_C))
        case .leftTrigger, .rightTrigger, .menu, .options, .home, .profile, .l4, .r4, .pl, .pr:
            break
        }
    }

    /// Ejecuta acciones específicas de YouTube / VacuumTube asignadas en el perfil de YouTube TV.
    func performYouTubeAction(_ action: SystemControlAction) {
        guard isAccessibilityGranted,
              let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              frontBundle == AppLauncherService.vacuumTubeBundleID || frontBundle == AppLauncherService.braveBundleID else {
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

    /// Ejecuta acciones propias de Infuse enviando sus atajos de teclado oficiales para macOS (Firecore).
    /// Solo actúa si Infuse está al frente y Slumber tiene permiso de Accesibilidad.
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
            // Nota: en teclado Español ISO, `kVK_ANSI_RightBracket` con Shift envía `*` en lugar de `]`.
            // Si no responde en tu distribución, personaliza este atajo en Infuse > Ajustes > Atajos.
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_RightBracket), flags: .maskShift)
        case .infuseSpeedDown:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_LeftBracket), flags: .maskShift)
        case .infuseNormalSpeed:
            Self.postKeyPress(keyCode: CGKeyCode(kVK_ANSI_LeftBracket), flags: [.maskShift, .maskCommand])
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

    /// Ejecuta acciones propias de Plex HTPC enviando los atajos de su mapa de teclado nativo (`keyboard.json`).
    /// Solo actúa si Plex HTPC está al frente y Slumber tiene permiso de Accesibilidad.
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
        previousRightStickClicked = false
    }

    func updateRescueCursor(from snapshot: GamepadSnapshot, isControlledAppFrontmost: Bool) {
        guard isAccessibilityGranted, isControlledAppFrontmost else {
            stopRescueCursorLoop()
            gyroCursorRate = .zero
            previousRightTriggerPressed = false
            previousRightStickClicked = false
            return
        }

        // Plex conserva el clic directo con R3/RT. En Infuse, R3 es una acción remapeable y R2
        // se reserva como modificador para los combos de audio y subtítulos.
        let triggerPressed = snapshot.rightTrigger > 0.65
        let stickClicked = snapshot.rightStickClick
        let isInfuseFrontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.infuseBundleID
        if !isInfuseFrontmost,
           (!previousRightTriggerPressed && triggerPressed || !previousRightStickClicked && stickClicked) {
            Self.postLeftMouseClickAtCurrentLocation()
        }
        previousRightTriggerPressed = triggerPressed
        previousRightStickClicked = stickClicked

        let rx = Double(snapshot.rightX)
        let ry = Double(snapshot.rightY)
        let magnitude = hypot(rx, ry)

        if magnitude >= 0.20 {
            rightStickVector = CGPoint(x: rx, y: -ry) // Y invertida para coordenadas de pantalla macOS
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

        // El giro Y mueve el puntero a izquierda/derecha; giro X arriba/abajo.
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
                    // Convierte grados/segundo a puntos por tick a 60 Hz.
                    let tickSeconds = 1.0 / 60.0
                    dx = vec.x * self.gyroMouseSensitivity * tickSeconds
                    dy = vec.y * self.gyroMouseSensitivity * tickSeconds
                } else {
                    // Curva suave del stick: precisión en inclinaciones cortas, velocidad al límite.
                    let speed = self.rescueCursorSpeed * pow(min(mag, 1.0), 1.65)
                    dx = (vec.x / mag) * speed
                    dy = (vec.y / mag) * speed
                }
                Self.moveCursor(dx: dx, dy: dy)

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

    private static func primaryAXWindow(for pid: pid_t) -> AXUIElement? {
        let appElement = AXUIElementCreateApplication(pid)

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

    private static func postKeyPress(keyCode: CGKeyCode, flags: CGEventFlags = []) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        if !flags.isEmpty {
            keyDown.flags = flags
            keyUp.flags = flags
        }
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    private static func moveCursor(dx: Double, dy: Double) {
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
            mouseType: .mouseMoved,
            mouseCursorPosition: nextPoint,
            mouseButton: .left
        ) {
            moveEvent.post(tap: .cghidEventTap)
        }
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
