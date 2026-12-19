import AppKit
import Carbon.HIToolbox
import CoreGraphics
import SwiftUI

private final class QuickMenuPanel: NSPanel {
    var onKeyAction: ((GamepadAction) -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case kVK_UpArrow:
            onKeyAction?(.up)
        case kVK_DownArrow:
            onKeyAction?(.down)
        case kVK_LeftArrow:
            onKeyAction?(.left)
        case kVK_RightArrow:
            onKeyAction?(.right)
        case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
            onKeyAction?(.confirm)
        case kVK_Escape:
            onKeyAction?(.back)
        default:
            super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) {
        onKeyAction?(.back)
    }
}

/// Transparent floating window that does not activate the app (`NSPanel` with `.nonactivatingPanel` and
/// `.fullScreenAuxiliary`) and overlays Slumber's Quick Menu directly over
/// the active app —including full-screen apps such as Infuse, Plex HTPC, VacuumTube, or Brave—
/// without changing Spaces. It closes automatically when the user switches apps or Spaces.
@MainActor
final class QuickMenuPanelController {
    private var panel: QuickMenuPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appObservers: [NSObjectProtocol] = []
    private var anchorBundleID: String?
    private var openedAt: Date = .distantPast
    private var onExternalDeactivate: (() -> Void)?

    private static let switchGraceInterval: TimeInterval = 0.15

    @discardableResult
    func show<Content: View>(
        anchorBundleID: String?,
        onExternalDeactivate: @escaping () -> Void,
        onKeyAction: @escaping (GamepadAction) -> Void,
        @ViewBuilder content: () -> Content
    ) -> CGDirectDisplayID? {
        removeDismissObservers()

        let screen = targetScreen()
        let rootView = AnyView(content().frame(maxWidth: .infinity, maxHeight: .infinity))

        self.anchorBundleID = anchorBundleID
        self.onExternalDeactivate = onExternalDeactivate
        self.openedAt = Date()

        let targetPanel: QuickMenuPanel
        if let existingPanel = panel, let existingHost = hostingView {
            existingPanel.onKeyAction = onKeyAction
            existingHost.rootView = rootView
            existingPanel.setFrame(screen.frame, display: true)
            targetPanel = existingPanel
        } else {
            let newPanel = QuickMenuPanel(
                contentRect: screen.frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newPanel.level = .screenSaver
            newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = false
            newPanel.hidesOnDeactivate = false
            newPanel.isFloatingPanel = true
            newPanel.worksWhenModal = true
            newPanel.ignoresMouseEvents = false
            newPanel.isMovable = false
            newPanel.isReleasedWhenClosed = false
            newPanel.onKeyAction = onKeyAction

            let host = NSHostingView(rootView: rootView)
            host.frame = NSRect(origin: .zero, size: screen.frame.size)
            host.autoresizingMask = [.width, .height]
            newPanel.contentView = host

            self.panel = newPanel
            self.hostingView = host
            targetPanel = newPanel
        }

        // `orderFrontRegardless()` + `makeKey()` on `.nonactivatingPanel` captures keyboard input
        // inside the panel without activating Slumber globally or causing a Space switch.
        targetPanel.orderFrontRegardless()
        targetPanel.makeKey()
        installDismissObservers()

        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return CGDirectDisplayID(number.uint32Value)
        }
        return nil
    }

    func hide() {
        removeDismissObservers()
        anchorBundleID = nil
        onExternalDeactivate = nil
        panel?.onKeyAction = nil
        panel?.orderOut(nil)
    }

    private func installDismissObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter

        let activateObs = wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let newBundleID = (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                .bundleIdentifier
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard Date().timeIntervalSince(self.openedAt) >= Self.switchGraceInterval else { return }
                if let anchor = self.anchorBundleID, newBundleID == anchor {
                    return
                }
                self.triggerExternalDeactivate()
            }
        }

        let spaceObs = wsCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard Date().timeIntervalSince(self.openedAt) >= Self.switchGraceInterval else { return }
                self.triggerExternalDeactivate()
            }
        }

        let sleepObs = wsCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.triggerExternalDeactivate()
            }
        }

        let sessionObs = wsCenter.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.triggerExternalDeactivate()
            }
        }

        workspaceObservers = [activateObs, spaceObs, sleepObs, sessionObs]

        if anchorBundleID == Bundle.main.bundleIdentifier {
            let resignObs = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    guard Date().timeIntervalSince(self.openedAt) >= Self.switchGraceInterval else { return }
                    self.triggerExternalDeactivate()
                }
            }
            appObservers = [resignObs]
        }
    }

    private func triggerExternalDeactivate() {
        guard panel?.isVisible == true else { return }
        let callback = onExternalDeactivate
        hide()
        callback?()
    }

    private func removeDismissObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            wsCenter.removeObserver(obs)
        }
        workspaceObservers = []

        for obs in appObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        appObservers = []
    }

    private func targetScreen() -> NSScreen {
        let mouseLocation = NSEvent.mouseLocation
        if let underMouse = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) {
            return underMouse
        }
        return NSScreen.main ?? NSScreen.screens.first ?? NSScreen()
    }
}
