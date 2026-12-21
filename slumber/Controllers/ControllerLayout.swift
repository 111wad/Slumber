import Foundation
import Observation
import os

// Controller layout: which button names and glyphs Slumber shows (Xbox or PlayStation).
//
// Apple's GameController framework maps buttons by position (the south button is always `buttonA`, which is Cross on
// a DualSense), so navigation never changes: only the labels do. Everything Slumber draws (the Hub, Settings, the
// Quick Menu, and native modules such as Spotify Console) names buttons through `buttonName(_:)` or
// `ConsoleKeycapHint`, so a new native module gets the right labels by using them too.

/// Labels of the controller in use.
nonisolated enum ControllerGlyphStyle: String, Codable, Sendable {
    /// Xbox, 8BitDo and any other controller (A/B/X/Y, LB/RB, LT/RT, View, Menu).
    case xbox
    /// DualSense (PS5): ✕ ○ □ △, L1/R1, L2/R2, Create, Options.
    case dualSense
    /// DualShock 4 (PS4): like DualSense, but its left center button is Share.
    case dualShock4

    var isPlayStation: Bool { self != .xbox }

    /// "Xbox" / "PlayStation", for Settings.
    var familyName: String {
        isPlayStation ? "PlayStation" : "Xbox"
    }
}

/// The Settings choice. Automatic follows the controller in use and updates live when another one takes over.
nonisolated enum ControllerLayoutPreference: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic
    case xbox
    case playStation

    var id: String { rawValue }

    var label: String {
        switch self {
        case .automatic: tr("Automatic", "Automático")
        case .xbox: "Xbox"
        case .playStation: "PlayStation"
        }
    }

    var next: ControllerLayoutPreference {
        switch self {
        case .automatic: .xbox
        case .xbox: .playStation
        case .playStation: .automatic
        }
    }
}

/// A controller button as Slumber names it. Cases follow the Xbox names used in code; `name(for:)` gives the label
/// of the active layout.
nonisolated enum ControllerButton: String, CaseIterable, Sendable {
    case a, b, x, y
    case lb, rb, lt, rt
    case l3, r3
    case view, menu, home

    /// Full label for sentences and hints: "A", "✕", "LB", "L1", "View (-)", "Create"…
    func name(for style: ControllerGlyphStyle) -> String {
        switch style {
        case .xbox:
            switch self {
            case .a: "A"
            case .b: "B"
            case .x: "X"
            case .y: "Y"
            case .lb: "LB"
            case .rb: "RB"
            case .lt: "LT"
            case .rt: "RT"
            case .l3: "L3"
            case .r3: "R3"
            case .view: "View (-)"
            case .menu: tr("Menu (+)", "Menú (+)")
            case .home: "Home"
            }
        case .dualSense, .dualShock4:
            switch self {
            case .a: "✕"
            case .b: "○"
            case .x: "□"
            case .y: "△"
            case .lb: "L1"
            case .rb: "R1"
            case .lt: "L2"
            case .rt: "R2"
            case .l3: "L3"
            case .r3: "R3"
            case .view: style == .dualShock4 ? "Share" : tr("Create", "Crear")
            case .menu: "Options"
            case .home: "PS"
            }
        }
    }

    /// Shorter label for combos drawn in one keycap ("View + Menu", "Create + Options").
    func compactName(for style: ControllerGlyphStyle) -> String {
        switch (style, self) {
        case (.xbox, .view): "View"
        case (.xbox, .menu): tr("Menu", "Menú")
        default: name(for: style)
        }
    }

    /// Face button title for the remapping screen: "A Button" / "✕ Cross Button".
    func buttonTitle(for style: ControllerGlyphStyle) -> String {
        let glyph = name(for: style)
        guard style.isPlayStation else {
            return tr("\(glyph) Button", "Botón \(glyph)")
        }
        let spoken: (en: String, es: String)? = switch self {
        case .a: ("Cross", "Equis")
        case .b: ("Circle", "Círculo")
        case .x: ("Square", "Cuadrado")
        case .y: ("Triangle", "Triángulo")
        default: nil
        }
        guard let spoken else { return tr("\(glyph) Button", "Botón \(glyph)") }
        return tr("\(glyph) \(spoken.en) Button", "Botón \(glyph) \(spoken.es)")
    }

    /// SF Symbol for the PlayStation face buttons (crisper than the text glyphs inside keycaps).
    func symbolName(for style: ControllerGlyphStyle) -> String? {
        guard style.isPlayStation else { return nil }
        return switch self {
        case .a: "xmark"
        case .b: "circle"
        case .x: "square"
        case .y: "triangle"
        default: nil
        }
    }
}

private nonisolated enum ControllerLayoutAtomicState {
    static let storageKey = "slumber.controllerLayout"
    static let preference: ControllerLayoutPreference = {
        UserDefaults.standard.string(forKey: storageKey).flatMap(ControllerLayoutPreference.init(rawValue:)) ?? .automatic
    }()
    static let style = OSAllocatedUnfairLock<ControllerGlyphStyle>(
        initialState: resolve(preference: preference, detected: .xbox)
    )

    static func resolve(preference: ControllerLayoutPreference, detected: ControllerGlyphStyle) -> ControllerGlyphStyle {
        switch preference {
        case .automatic: detected
        case .xbox: .xbox
        case .playStation: detected.isPlayStation ? detected : .dualSense
        }
    }
}

/// Active controller layout, shared by the whole app like `LocalizationStore`. SwiftUI views that read `style`
/// (directly, through `buttonName(_:)`, or through `ConsoleKeycapHint`) update when it changes.
@MainActor
@Observable
final class ControllerLayoutStore {
    static let shared = ControllerLayoutStore()

    /// The Settings choice (persisted).
    private(set) var preference: ControllerLayoutPreference
    /// Layout of the controller in use, reported by `GamepadManager`.
    private(set) var detectedStyle: ControllerGlyphStyle = .xbox
    /// What Slumber shows.
    private(set) var style: ControllerGlyphStyle

    private init() {
        preference = ControllerLayoutAtomicState.preference
        style = ControllerLayoutAtomicState.style.withLock { $0 }
    }

    func setPreference(_ newValue: ControllerLayoutPreference) {
        guard preference != newValue else { return }
        preference = newValue
        UserDefaults.standard.set(newValue.rawValue, forKey: ControllerLayoutAtomicState.storageKey)
        resolve()
    }

    func setDetectedStyle(_ newValue: ControllerGlyphStyle) {
        guard detectedStyle != newValue else { return }
        detectedStyle = newValue
        resolve()
    }

    private func resolve() {
        let resolved = ControllerLayoutAtomicState.resolve(preference: preference, detected: detectedStyle)
        ControllerLayoutAtomicState.style.withLock { $0 = resolved }
        if style != resolved {
            style = resolved
        }
    }
}

/// Label of `button` in the active layout, for UI text: `tr("Press \(buttonName(.a)) to play", …)`.
/// Tracks `@Observable` changes in SwiftUI views when called on the main thread, like `tr`.
nonisolated func buttonName(_ button: ControllerButton) -> String {
    button.name(for: activeControllerGlyphStyle())
}

/// Short combo label: "View + Menu" on Xbox, "Create + Options" on PlayStation.
nonisolated func buttonComboName(_ first: ControllerButton, _ second: ControllerButton) -> String {
    let style = activeControllerGlyphStyle()
    return "\(first.compactName(for: style)) + \(second.compactName(for: style))"
}

nonisolated func activeControllerGlyphStyle() -> ControllerGlyphStyle {
    if Thread.isMainThread {
        return MainActor.assumeIsolated { ControllerLayoutStore.shared.style }
    }
    return ControllerLayoutAtomicState.style.withLock { $0 }
}
