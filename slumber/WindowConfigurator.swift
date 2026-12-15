import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class WindowController {
    var isFullScreen: Bool = false

    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var wantsInitialFullScreen = false
    @ObservationIgnored private var didEnterInitialFullScreen = false
    @ObservationIgnored private var isTransitioningFullScreen = false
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
            configure(window)
            observe(window)
        }

        isFullScreen = window.styleMask.contains(.fullScreen)
        if isFullScreen {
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
        configure(target)
        NSApplication.shared.setActivationPolicy(.regular)
        NSRunningApplication.current.activate(options: .activateAllWindows)
        NSApplication.shared.activate()
        target.makeKeyAndOrderFront(nil)
        target.toggleFullScreen(nil)
    }

    /// Espera a que la ventana esté visible y activa en macOS, y reintenta si el primer
    /// `toggleFullScreen` se pierde durante la transición inicial de arranque desde Xcode.
    private func scheduleInitialFullScreen(for window: NSWindow) {
        initialFullScreenTask?.cancel()
        initialFullScreenTask = Task { @MainActor [weak self, weak window] in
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
        window.isMovableByWindowBackground = true
        window.isRestorable = false
        window.styleMask.insert(.resizable)
        window.collectionBehavior.remove(.fullScreenAuxiliary)
        window.collectionBehavior.remove(.fullScreenNone)
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.collectionBehavior.insert(.managed)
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
                      !window.styleMask.contains(.fullScreen) else { return }
                self.scheduleInitialFullScreen(for: window)
            }
        }

        observers = [willEnter, didEnter, willExit, didExit, didBecomeKey]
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
