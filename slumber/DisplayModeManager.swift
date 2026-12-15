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
            "Automático (\(detectedMode.shortName))"
        case .macbook:
            "Modo MacBook"
        case .tv:
            "Modo TV"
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
    var activeScreenName: String = "Pantalla integrada"
    var activeScreenDetail: String = "Integrada"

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
            activeScreenName = "Pantalla integrada"
            activeScreenDetail = "Integrada"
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

    /// Distingue una TV real por HDMI de la pantalla del MacBook o de un móvil/iPad/Sidecar usado como segunda pantalla.
    private static func classify(screen: NSScreen) -> (mode: ActiveDisplayMode, reason: String) {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return (.macbook, "Pantalla integrada")
        }

        let displayID = CGDirectDisplayID(screenNumber.uint32Value)
        if CGDisplayIsBuiltin(displayID) != 0 {
            return (.macbook, "Pantalla integrada del MacBook")
        }

        let lowerName = screen.localizedName.lowercased()

        // Descarta móviles, iPads y pantallas virtuales (Sidecar, Duet, DeskPad, etc.)
        let mobileOrVirtualKeywords = [
            "iphone", "ipad", "sidecar", "duet", "spacedesk", "yam", "virtual", "deskpad", "betterdisplay",
        ]
        if mobileOrVirtualKeywords.contains(where: { lowerName.contains($0) }) {
            return (.macbook, "Pantalla auxiliar móvil/virtual")
        }

        // Lee tamaño físico real desde EDID (en milímetros) -> diagonal en pulgadas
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
            return (.tv, "Televisor detectado\(sizeSuffix)")
        }

        if diagonalInches >= 30.0 {
            return (.tv, String(format: "Pantalla grande %.0f\" (TV/salón)", diagonalInches))
        }

        if diagonalInches > 0 {
            return (.macbook, String(format: "Monitor/pantalla pequeña %.0f\"", diagonalInches))
        }

        // Si el EDID no reporta tamaño físico ni marca de TV, asumimos MacBook para evitar falsos positivos con móviles
        return (.macbook, "Pantalla secundaria no-TV")
    }
}
