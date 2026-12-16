import AppKit
import Observation
import SwiftUI

/// Ventana principal que permite ocupar `screen.frame` de borde a borde (incluyendo
/// los laterales del notch en MacBook Air/Pro) sin la banda negra del modo fullscreen nativo.
final class SlumberMainWindow: NSWindow {
    var allowsEdgeToEdgeFullScreen = false
    var onToggleFullScreen: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        allowsEdgeToEdgeFullScreen ? frameRect : super.constrainFrameRect(frameRect, to: screen)
    }

    override func toggleFullScreen(_ sender: Any?) {
        if let onToggleFullScreen {
            onToggleFullScreen()
        } else {
            super.toggleFullScreen(sender)
        }
    }

    func performNativeToggleFullScreen() {
        super.toggleFullScreen(nil)
    }
}

@MainActor
final class SlumberAppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindow: SlumberMainWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        let window = SlumberMainWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1360, height: 840),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Slumber"
        window.minSize = NSSize(width: 1000, height: 640)
        window.appearance = NSAppearance(named: .darkAqua)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.isRestorable = false
        window.backgroundColor = .black

        let hosting = NSHostingView(rootView: ContentView())
        hosting.safeAreaRegions = []
        window.contentView = hosting
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
        self.mainWindow = window
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
            sender.activate()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@MainActor
@Observable
final class WindowController {
    var isFullScreen: Bool = false
    var topSafeInset: CGFloat = 0

    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var wantsInitialFullScreen = false
    @ObservationIgnored private var didEnterInitialFullScreen = false
    @ObservationIgnored private var isTransitioningFullScreen = false
    @ObservationIgnored private var isBorderlessFullScreen = false
    @ObservationIgnored private var savedWindowedFrame: NSRect?
    @ObservationIgnored private var initialFullScreenTask: Task<Void, Never>?
    @ObservationIgnored private var cursorIdleTask: Task<Void, Never>?
    @ObservationIgnored private var mouseEventMonitor: Any?

    init() {
        setupCursorAutoHide()
    }

    /// Oculta el cursor al instante al usar el mando; reaparece automáticamente al mover el ratón/trackpad.
    func hideCursorForGamepad() {
        guard NSApplication.shared.isActive else { return }
        cursorIdleTask?.cancel()
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    func hideCursorNow() {
        cursorIdleTask?.cancel()
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    private func setupCursorAutoHide() {
        mouseEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .scrollWheel]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.scheduleCursorIdleHide()
            }
            return event
        }
        scheduleCursorIdleHide()
    }

    private func scheduleCursorIdleHide() {
        cursorIdleTask?.cancel()
        cursorIdleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(2500))
            guard !Task.isCancelled, NSApplication.shared.isActive else { return }
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    func attach(to window: NSWindow, launchInFullScreen: Bool) {
        if self.window !== window {
            removeObservers()
            self.window = window
            if let mainWin = window as? SlumberMainWindow {
                mainWin.onToggleFullScreen = { [weak self] in
                    self?.toggleFullScreen()
                }
            }
            configure(window)
            observe(window)
        }

        let currentlyFull = isBorderlessFullScreen || window.styleMask.contains(.fullScreen)
        if isFullScreen != currentlyFull {
            isFullScreen = currentlyFull
        }
        if currentlyFull {
            didEnterInitialFullScreen = true
        }

        if launchInFullScreen && !didEnterInitialFullScreen && !wantsInitialFullScreen {
            wantsInitialFullScreen = true
            scheduleInitialFullScreen(for: window)
        }
    }

    func toggleFullScreen() {
        let fallback = NSApplication.shared.windows.first(where: { $0.canBecomeMain && !($0 is NSPanel) })
        guard let target = window ?? fallback else {
            return
        }
        guard !isTransitioningFullScreen else { return }
        if let mainWin = target as? SlumberMainWindow, !mainWin.styleMask.contains(.fullScreen) {
            if isBorderlessFullScreen {
                exitEdgeToEdgeFullScreen(mainWin)
            } else {
                enterEdgeToEdgeFullScreen(mainWin)
            }
            return
        }
        configure(target)
        NSApplication.shared.setActivationPolicy(.regular)
        NSRunningApplication.current.activate(options: .activateAllWindows)
        NSApplication.shared.activate()
        target.makeKeyAndOrderFront(nil)
        if let mainWin = target as? SlumberMainWindow {
            mainWin.performNativeToggleFullScreen()
        } else {
            target.toggleFullScreen(nil)
        }
    }

    private func enterEdgeToEdgeFullScreen(_ window: SlumberMainWindow) {
        guard let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        if !isBorderlessFullScreen {
            savedWindowedFrame = window.frame
        }
        isBorderlessFullScreen = true
        didEnterInitialFullScreen = true
        initialFullScreenTask?.cancel()

        window.allowsEdgeToEdgeFullScreen = true
        window.styleMask = [.borderless, .fullSizeContentView]
        window.hasShadow = false
        window.isMovableByWindowBackground = false
        window.level = .normal
        window.collectionBehavior = [.managed]
        window.backgroundColor = .black

        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.presentationOptions = [.autoHideDock, .autoHideMenuBar]
        window.setFrame(screen.frame, display: true)
        window.makeKeyAndOrderFront(nil)
        NSRunningApplication.current.activate(options: .activateAllWindows)
        NSApplication.shared.activate()

        let newInset = screen.safeAreaInsets.top
        if topSafeInset != newInset {
            topSafeInset = newInset
        }
        if !isFullScreen {
            isFullScreen = true
        }
    }

    private func exitEdgeToEdgeFullScreen(_ window: SlumberMainWindow) {
        isBorderlessFullScreen = false
        window.allowsEdgeToEdgeFullScreen = false
        NSApplication.shared.presentationOptions = []

        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "Slumber"
        window.hasShadow = true
        configure(window)

        if let saved = savedWindowedFrame {
            window.setFrame(saved, display: true)
        } else {
            window.setContentSize(NSSize(width: 1360, height: 840))
            window.center()
        }
        window.makeKeyAndOrderFront(nil)

        if topSafeInset != 0 {
            topSafeInset = 0
        }
        if isFullScreen {
            isFullScreen = false
        }
    }

    private func syncEdgeToEdgeFrameIfNeeded() {
        guard isBorderlessFullScreen,
              let mainWin = window as? SlumberMainWindow,
              !mainWin.styleMask.contains(.fullScreen),
              let screen = mainWin.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        if NSApplication.shared.isActive {
            let desired: NSApplication.PresentationOptions = [.autoHideDock, .autoHideMenuBar]
            if NSApplication.shared.presentationOptions != desired {
                NSApplication.shared.presentationOptions = desired
            }
        }
        if mainWin.frame != screen.frame {
            mainWin.setFrame(screen.frame, display: true)
        }
        let newInset = screen.safeAreaInsets.top
        if topSafeInset != newInset {
            topSafeInset = newInset
        }
    }

    /// Espera a que la ventana esté visible y activa en macOS para aplicar pantalla completa al arrancar.
    private func scheduleInitialFullScreen(for window: NSWindow) {
        initialFullScreenTask?.cancel()
        initialFullScreenTask = Task { @MainActor [weak self, weak window] in
            if let mainWin = window as? SlumberMainWindow {
                for _ in 0..<25 {
                    guard let self, !Task.isCancelled else { return }
                    if self.isBorderlessFullScreen || mainWin.styleMask.contains(.fullScreen) {
                        self.didEnterInitialFullScreen = true
                        return
                    }
                    if mainWin.isVisible {
                        try? await Task.sleep(for: .milliseconds(60))
                        guard !Task.isCancelled, !self.isBorderlessFullScreen else { return }
                        self.enterEdgeToEdgeFullScreen(mainWin)
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(60))
                }
                return
            }

            var toggleAttempts = 0
            for _ in 0..<40 {
                guard let self, let window, !Task.isCancelled else { return }
                if window.styleMask.contains(.fullScreen) || self.isFullScreen {
                    self.didEnterInitialFullScreen = true
                    return
                }
                if self.isTransitioningFullScreen {
                    try? await Task.sleep(for: .milliseconds(200))
                    continue
                }

                if window.isVisible {
                    self.configure(window)
                    NSApplication.shared.setActivationPolicy(.regular)
                    NSRunningApplication.current.activate(options: .activateAllWindows)
                    NSApplication.shared.activate()
                    window.makeKeyAndOrderFront(nil)
                    window.orderFrontRegardless()

                    try? await Task.sleep(for: .milliseconds(toggleAttempts == 0 ? 220 : 380))
                    guard !Task.isCancelled, !window.styleMask.contains(.fullScreen), !self.isTransitioningFullScreen else {
                        continue
                    }

                    if toggleAttempts < 6 {
                        toggleAttempts += 1
                        window.toggleFullScreen(nil)
                    } else {
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(450))
                } else {
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }
    }

    private func configure(_ window: NSWindow) {
        window.appearance = NSAppearance(named: .darkAqua)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isRestorable = false
        window.styleMask.insert(.fullSizeContentView)
        if !isBorderlessFullScreen {
            window.isMovableByWindowBackground = true
            window.styleMask.insert(.resizable)
            window.collectionBehavior.remove(.fullScreenAuxiliary)
            window.collectionBehavior.remove(.fullScreenNone)
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.collectionBehavior.insert(.managed)
        }
        window.backgroundColor = .black
    }

    private func observe(_ window: NSWindow) {
        let willEnter = NotificationCenter.default.addObserver(
            forName: NSWindow.willEnterFullScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isTransitioningFullScreen = true
                // Respaldo de seguridad si macOS cancela la transición sin emitir didEnterFullScreen
                try? await Task.sleep(for: .seconds(2))
                if self.isTransitioningFullScreen && !self.isFullScreen {
                    self.isTransitioningFullScreen = false
                }
            }
        }

        let didEnter = NotificationCenter.default.addObserver(
            forName: NSWindow.didEnterFullScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isTransitioningFullScreen = false
                self?.isFullScreen = true
                self?.didEnterInitialFullScreen = true
                self?.initialFullScreenTask?.cancel()
            }
        }

        let willExit = NotificationCenter.default.addObserver(
            forName: NSWindow.willExitFullScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isTransitioningFullScreen = true
            }
        }

        let didExit = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isTransitioningFullScreen = false
                self?.isFullScreen = false
            }
        }

        let didBecomeKey = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self, weak window] _ in
            Task { @MainActor [weak self, weak window] in
                guard let self, let window,
                      self.wantsInitialFullScreen,
                      !self.didEnterInitialFullScreen,
                      !self.isTransitioningFullScreen,
                      !self.isBorderlessFullScreen,
                      !window.styleMask.contains(.fullScreen) else { return }
                self.scheduleInitialFullScreen(for: window)
            }
        }

        let didChangeScreen = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncEdgeToEdgeFrameIfNeeded()
            }
        }

        let didChangeScreenParams = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncEdgeToEdgeFrameIfNeeded()
            }
        }

        let didBecomeActive = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.syncEdgeToEdgeFrameIfNeeded()
            }
        }

        observers = [
            willEnter,
            didEnter,
            willExit,
            didExit,
            didBecomeKey,
            didChangeScreen,
            didChangeScreenParams,
            didBecomeActive,
        ]
    }

    private func removeObservers() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
    }
}

struct WindowConfiguratorView: NSViewRepresentable {
    let controller: WindowController
    let launchInFullScreen: Bool

    func makeNSView(context: Context) -> WindowAccessorNSView {
        let view = WindowAccessorNSView()
        view.onWindowChange = { window in
            controller.attach(to: window, launchInFullScreen: launchInFullScreen)
        }
        return view
    }

    func updateNSView(_ nsView: WindowAccessorNSView, context: Context) {
        nsView.onWindowChange = { window in
            controller.attach(to: window, launchInFullScreen: launchInFullScreen)
        }
        if let window = nsView.window {
            controller.attach(to: window, launchInFullScreen: launchInFullScreen)
        }
    }
}

final class WindowAccessorNSView: NSView {
    var onWindowChange: ((NSWindow) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            onWindowChange?(window)
        }
    }
}
