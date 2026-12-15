import Foundation
import Observation
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

struct PaletteSwatch: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let hex: String
    let value: UInt32

    var color: Color {
        Color(hex: value)
    }
}

struct CardAccentStyle: Sendable {
    let primary: Color
    let secondary: Color
    let glow: Color
}

enum SlumberPalette: String, CaseIterable, Identifiable, Sendable {
    case carbonSalvia = "carbon_salvia"
    case indigoSol = "indigo_sol"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .carbonSalvia:
            "Carbón & Salvia"
        case .indigoSol:
            "Índigo & Sol"
        }
    }

    var subtitle: String {
        switch self {
        case .carbonSalvia:
            "Serena, mate y orgánica · Cine de salón sin deslumbramiento"
        case .indigoSol:
            "Índigo nocturno vibrante · Horizonte solar con crema dominante"
        }
    }

    var swatches: [PaletteSwatch] {
        switch self {
        case .carbonSalvia:
            [
                PaletteSwatch(id: "1A232B", name: "Carbón azulado", hex: "#1A232B", value: 0x1A232B),
                PaletteSwatch(id: "58645A", name: "Verde pizarra", hex: "#58645A", value: 0x58645A),
                PaletteSwatch(id: "83876E", name: "Verde musgo", hex: "#83876E", value: 0x83876E),
                PaletteSwatch(id: "95977B", name: "Verde oliva", hex: "#95977B", value: 0x95977B),
                PaletteSwatch(id: "C8C1A2", name: "Beige arena", hex: "#C8C1A2", value: 0xC8C1A2),
            ]
        case .indigoSol:
            [
                PaletteSwatch(id: "220F4A", name: "Índigo noche", hex: "#220F4A", value: 0x220F4A),
                PaletteSwatch(id: "1F2980", name: "Azul cobalto", hex: "#1F2980", value: 0x1F2980),
                PaletteSwatch(id: "630B82", name: "Morado intenso", hex: "#630B82", value: 0x630B82),
                PaletteSwatch(id: "D1087D", name: "Magenta vibrante", hex: "#D1087D", value: 0xD1087D),
                PaletteSwatch(id: "FA7274", name: "Rosa coral", hex: "#FA7274", value: 0xFA7274),
                PaletteSwatch(id: "FC9F3A", name: "Naranja mandarina", hex: "#FC9F3A", value: 0xFC9F3A),
                PaletteSwatch(id: "FCD147", name: "Amarillo dorado", hex: "#FCD147", value: 0xFCD147),
                PaletteSwatch(id: "FEF698", name: "Amarillo crema", hex: "#FEF698", value: 0xFEF698),
            ]
        }
    }

    var theme: SlumberTheme {
        switch self {
        case .carbonSalvia:
            SlumberTheme(
                palette: self,
                backgroundBase: Color(hex: 0x1A232B),
                backgroundLayerTop: Color(hex: 0x58645A, opacity: 0.24),
                backgroundLayerMid: Color(hex: 0x83876E, opacity: 0.14),
                backgroundLayerBottom: Color(hex: 0x58645A, opacity: 0.18),
                surfaceCardTop: Color(hex: 0x58645A, opacity: 0.26),
                surfaceCardBottom: Color(hex: 0x1A232B, opacity: 0.88),
                surfaceCardFocusedTop: Color(hex: 0x58645A, opacity: 0.56),
                surfaceCardFocusedBottom: Color(hex: 0x1A232B, opacity: 0.94),
                surfacePanel: Color(hex: 0x58645A, opacity: 0.22),
                surfacePill: Color(hex: 0x58645A, opacity: 0.34),
                borderSubtle: Color(hex: 0x83876E, opacity: 0.32),
                borderElevated: Color(hex: 0x95977B, opacity: 0.50),
                focusRingColors: [
                    Color(hex: 0xC8C1A2),
                    Color(hex: 0x95977B),
                    Color(hex: 0xC8C1A2),
                ],
                focusGlow: Color(hex: 0xC8C1A2, opacity: 0.34),
                textPrimary: Color(hex: 0xC8C1A2),
                textSecondary: Color(hex: 0x95977B),
                textMuted: Color(hex: 0x83876E),
                accentPrimary: Color(hex: 0xC8C1A2),
                accentSecondary: Color(hex: 0x95977B),
                accentWarm: Color(hex: 0x83876E),
                activeBadgeBackground: Color(hex: 0xC8C1A2),
                activeBadgeForeground: Color(hex: 0x1A232B),
                connectedIndicator: Color(hex: 0xC8C1A2),
                disconnectedIndicator: Color(hex: 0x83876E),
                cardAccents: [
                    CardAccentStyle(
                        primary: Color(hex: 0xC8C1A2),
                        secondary: Color(hex: 0x95977B),
                        glow: Color(hex: 0xC8C1A2, opacity: 0.22)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0x95977B),
                        secondary: Color(hex: 0x58645A),
                        glow: Color(hex: 0x95977B, opacity: 0.24)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0xC8C1A2),
                        secondary: Color(hex: 0x83876E),
                        glow: Color(hex: 0x83876E, opacity: 0.26)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0x83876E),
                        secondary: Color(hex: 0x58645A),
                        glow: Color(hex: 0x58645A, opacity: 0.32)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0x95977B),
                        secondary: Color(hex: 0x83876E),
                        glow: Color(hex: 0x95977B, opacity: 0.24)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0xC8C1A2),
                        secondary: Color(hex: 0x58645A),
                        glow: Color(hex: 0xC8C1A2, opacity: 0.20)
                    ),
                ]
            )

        case .indigoSol:
            SlumberTheme(
                palette: self,
                backgroundBase: Color(hex: 0x220F4A),
                backgroundLayerTop: Color(hex: 0x1F2980, opacity: 0.42),
                backgroundLayerMid: Color(hex: 0x630B82, opacity: 0.34),
                backgroundLayerBottom: Color(hex: 0xD1087D, opacity: 0.20),
                surfaceCardTop: Color(hex: 0x1F2980, opacity: 0.46),
                surfaceCardBottom: Color(hex: 0x220F4A, opacity: 0.90),
                surfaceCardFocusedTop: Color(hex: 0x630B82, opacity: 0.68),
                surfaceCardFocusedBottom: Color(hex: 0x1F2980, opacity: 0.92),
                surfacePanel: Color(hex: 0x1F2980, opacity: 0.34),
                surfacePill: Color(hex: 0x630B82, opacity: 0.46),
                borderSubtle: Color(hex: 0xD1087D, opacity: 0.30),
                borderElevated: Color(hex: 0xFA7274, opacity: 0.55),
                focusRingColors: [
                    Color(hex: 0xFEF698),
                    Color(hex: 0xFCD147),
                    Color(hex: 0xFC9F3A),
                    Color(hex: 0xFA7274),
                    Color(hex: 0xD1087D),
                    Color(hex: 0xFEF698),
                ],
                focusGlow: Color(hex: 0xFEF698, opacity: 0.40),
                textPrimary: Color(hex: 0xFEF698),
                textSecondary: Color(hex: 0xFCD147, opacity: 0.88),
                textMuted: Color(hex: 0xFA7274, opacity: 0.82),
                accentPrimary: Color(hex: 0xFEF698),
                accentSecondary: Color(hex: 0xFC9F3A),
                accentWarm: Color(hex: 0xD1087D),
                activeBadgeBackground: Color(hex: 0xFEF698),
                activeBadgeForeground: Color(hex: 0x220F4A),
                connectedIndicator: Color(hex: 0xFCD147),
                disconnectedIndicator: Color(hex: 0xFA7274, opacity: 0.65),
                cardAccents: [
                    CardAccentStyle(
                        primary: Color(hex: 0xFC9F3A),
                        secondary: Color(hex: 0xD1087D),
                        glow: Color(hex: 0xFC9F3A, opacity: 0.30)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0xFCD147),
                        secondary: Color(hex: 0xFC9F3A),
                        glow: Color(hex: 0xFCD147, opacity: 0.28)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0xFA7274),
                        secondary: Color(hex: 0xD1087D),
                        glow: Color(hex: 0xFA7274, opacity: 0.30)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0xD1087D),
                        secondary: Color(hex: 0x1F2980),
                        glow: Color(hex: 0xD1087D, opacity: 0.32)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0xFEF698),
                        secondary: Color(hex: 0xFA7274),
                        glow: Color(hex: 0xFEF698, opacity: 0.26)
                    ),
                    CardAccentStyle(
                        primary: Color(hex: 0x630B82),
                        secondary: Color(hex: 0xD1087D),
                        glow: Color(hex: 0x630B82, opacity: 0.36)
                    ),
                ]
            )
        }
    }
}

struct SlumberTheme: Sendable {
    let palette: SlumberPalette

    let backgroundBase: Color
    let backgroundLayerTop: Color
    let backgroundLayerMid: Color
    let backgroundLayerBottom: Color

    let surfaceCardTop: Color
    let surfaceCardBottom: Color
    let surfaceCardFocusedTop: Color
    let surfaceCardFocusedBottom: Color
    let surfacePanel: Color
    let surfacePill: Color

    let borderSubtle: Color
    let borderElevated: Color
    let focusRingColors: [Color]
    let focusGlow: Color

    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color

    let accentPrimary: Color
    let accentSecondary: Color
    let accentWarm: Color

    let activeBadgeBackground: Color
    let activeBadgeForeground: Color

    let connectedIndicator: Color
    let disconnectedIndicator: Color

    let cardAccents: [CardAccentStyle]

    func accent(for index: Int) -> CardAccentStyle {
        guard !cardAccents.isEmpty else {
            return CardAccentStyle(primary: accentPrimary, secondary: accentSecondary, glow: focusGlow)
        }
        return cardAccents[index % cardAccents.count]
    }
}

enum YouTubeEnginePreference: String, CaseIterable, Identifiable, Sendable {
    case integrated = "integrated"
    case braveTV = "brave_tv"
    case vacuumTube = "vacuum_tube"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .integrated: "Integrado (WKWebView)"
        case .braveTV: "Brave TV (Chromium + Shields)"
        case .vacuumTube: "VacuumTube (AdBlock + SponsorBlock)"
        }
    }

    var shortLabel: String {
        switch self {
        case .integrated: "Integrado"
        case .braveTV: "Brave TV"
        case .vacuumTube: "VacuumTube"
        }
    }

    var next: YouTubeEnginePreference {
        switch self {
        case .integrated: .braveTV
        case .braveTV: .vacuumTube
        case .vacuumTube: .integrated
        }
    }
}

@MainActor
@Observable
final class AppSettingsStore {
    private static let paletteKey = "slumber.selectedPalette"
    private static let launchFullScreenKey = "slumber.launchInFullScreen"
    private static let captureHomeButtonKey = "slumber.captureHomeButton"
    private static let youtubeAdBlockerKey = "slumber.youtubeAdBlockerEnabled"
    private static let youtubeEngineKey = "slumber.youtubeEnginePreference"
    private static let displayModeKey = "slumber.displayModePreference"
    private static let forceExternalFullScreenKey = "slumber.forceExternalAppsFullScreen"
    private static let infuseGyroMouseKey = "slumber.infuseGyroMouseEnabled"

    var selectedPalette: SlumberPalette {
        didSet {
            UserDefaults.standard.set(selectedPalette.rawValue, forKey: Self.paletteKey)
        }
    }

    var launchInFullScreen: Bool {
        didSet {
            UserDefaults.standard.set(launchInFullScreen, forKey: Self.launchFullScreenKey)
        }
    }

    /// Automático detecta TV real (>= 30" o nombre TV) -> Modo TV; MacBook / móvil / Sidecar -> Modo MacBook.
    var displayModePreference: DisplayModePreference {
        didSet {
            UserDefaults.standard.set(displayModePreference.rawValue, forKey: Self.displayModeKey)
        }
    }

    /// Fuerza pantalla completa nativa en apps externas al abrirlas (Infuse, Plex HTPC, apps personalizadas).
    var forceExternalAppsFullScreen: Bool {
        didSet {
            UserDefaults.standard.set(forceExternalAppsFullScreen, forKey: Self.forceExternalFullScreenKey)
        }
    }

    /// Mueve el puntero de rescate de Infuse con el giroscopio del mando 8BitDo compatible.
    var infuseGyroMouseEnabled: Bool {
        didSet {
            UserDefaults.standard.set(infuseGyroMouseEnabled, forKey: Self.infuseGyroMouseKey)
        }
    }

    /// Si está activo, Slumber solicita a macOS desactivar el gesto de sistema del botón Home (Apple Games)
    /// para poder usar Home dentro de la propia app.
    var captureHomeButton: Bool {
        didSet {
            UserDefaults.standard.set(captureHomeButton, forKey: Self.captureHomeButtonKey)
        }
    }

    /// Bloqueador nativo de anuncios (WKContentRuleList + auto-skip) en el YouTube TV integrado.
    var youtubeAdBlockerEnabled: Bool {
        didSet {
            UserDefaults.standard.set(youtubeAdBlockerEnabled, forKey: Self.youtubeAdBlockerKey)
        }
    }

    /// Motor de YouTube preferido (configurable en Opciones de YouTube desde el Hub).
    var youtubeEnginePreference: YouTubeEnginePreference {
        didSet {
            UserDefaults.standard.set(youtubeEnginePreference.rawValue, forKey: Self.youtubeEngineKey)
        }
    }

    var theme: SlumberTheme {
        selectedPalette.theme
    }

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.paletteKey),
           let saved = SlumberPalette(rawValue: raw) {
            self.selectedPalette = saved
        } else {
            self.selectedPalette = .carbonSalvia
        }

        if UserDefaults.standard.object(forKey: Self.launchFullScreenKey) != nil {
            self.launchInFullScreen = UserDefaults.standard.bool(forKey: Self.launchFullScreenKey)
        } else {
            self.launchInFullScreen = true
        }

        if let rawMode = UserDefaults.standard.string(forKey: Self.displayModeKey),
           let savedMode = DisplayModePreference(rawValue: rawMode) {
            self.displayModePreference = savedMode
        } else {
            self.displayModePreference = .automatic
        }

        if UserDefaults.standard.object(forKey: Self.forceExternalFullScreenKey) != nil {
            self.forceExternalAppsFullScreen = UserDefaults.standard.bool(forKey: Self.forceExternalFullScreenKey)
        } else {
            self.forceExternalAppsFullScreen = true
        }

        self.infuseGyroMouseEnabled = UserDefaults.standard.bool(forKey: Self.infuseGyroMouseKey)

        if UserDefaults.standard.object(forKey: Self.captureHomeButtonKey) != nil {
            self.captureHomeButton = UserDefaults.standard.bool(forKey: Self.captureHomeButtonKey)
        } else {
            self.captureHomeButton = true
        }

        if UserDefaults.standard.object(forKey: Self.youtubeAdBlockerKey) != nil {
            self.youtubeAdBlockerEnabled = UserDefaults.standard.bool(forKey: Self.youtubeAdBlockerKey)
        } else {
            self.youtubeAdBlockerEnabled = true
        }

        if let rawEngine = UserDefaults.standard.string(forKey: Self.youtubeEngineKey),
           let savedEngine = YouTubeEnginePreference(rawValue: rawEngine) {
            self.youtubeEnginePreference = savedEngine
        } else {
            self.youtubeEnginePreference = .integrated
        }
    }

    func togglePalette() {
        selectedPalette = selectedPalette == .carbonSalvia ? .indigoSol : .carbonSalvia
    }
}
