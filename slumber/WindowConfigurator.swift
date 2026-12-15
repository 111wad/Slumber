import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class WindowController {
    var isFullScreen: Bool = false

    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var didApplyInitialFullScreen = false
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

        if launchInFullScreen && !didApplyInitialFullScreen {
            didApplyInitialFullScreen = true
            scheduleInitialFullScreen(for: window)
        }
    }

    func toggleFullScreen() {
        window?.toggleFullScreen(nil)
    }

    /// Espera a que la ventana esté realmente visible y activa en macOS antes de invocar toggleFullScreen.
    private func scheduleInitialFullScreen(for window: NSWindow) {
        initialFullScreenTask?.cancel()
        initialFullScreenTask = Task { @MainActor [weak window] in
            for _ in 0..<25 {
                if Task.isCancelled { return }
                guard let window else { return }
                if window.styleMask.contains(.fullScreen) {
                    return
                }
                if window.isVisible {
                    NSApplication.shared.activate()
                    window.makeKeyAndOrderFront(nil)
                    try? await Task.sleep(for: .milliseconds(160))
                    guard !Task.isCancelled, !window.styleMask.contains(.fullScreen) else { return }
                    window.toggleFullScreen(nil)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func configure(_ window: NSWindow) {
        window.appearance = NSAppearance(named: .darkAqua)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.backgroundColor = .black
    }

    private func observe(_ window: NSWindow) {
        let enterObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didEnterFullScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isFullScreen = true
            }
        }

        let exitObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didExitFullScreenNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isFullScreen = false
            }
        }

        observers = [enterObserver, exitObserver]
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
