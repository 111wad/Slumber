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
    private static func classify(screen: NSScreen) -> (mode: ActiveDisplayMode, reason: String) {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return (.macbook, tr("Built-in Display", "Pantalla integrada"))
        }

        let displayID = CGDirectDisplayID(screenNumber.uint32Value)
        if CGDisplayIsBuiltin(displayID) != 0 {
            return (.macbook, tr("Built-in MacBook Display", "Pantalla integrada del MacBook"))
        }

        let lowerName = screen.localizedName.lowercased()

        // Exclude phones, iPads, and virtual displays (Sidecar, Duet, DeskPad, etc.)
        let mobileOrVirtualKeywords = [
            "iphone", "ipad", "sidecar", "duet", "spacedesk", "yam", "virtual", "deskpad", "betterdisplay",
        ]
        if mobileOrVirtualKeywords.contains(where: { lowerName.contains($0) }) {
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
}
