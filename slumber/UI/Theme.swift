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
    case macosGraphite = "macos_graphite"
    case carbonSalvia = "carbon_salvia"
    case carbonTartan = "carbon_tartan"
    case carbonPatchwork = "carbon_patchwork"
    case indigoSol = "indigo_sol"
    case clusterLabs = "cluster_labs"
    case oceanicGlass = "oceanic_glass"

    var id: String { rawValue }

    var isAnimated: Bool {
        switch self {
        case .indigoSol, .clusterLabs, .oceanicGlass: true
        default: false
        }
    }

    var isLight: Bool {
        self == .clusterLabs || self == .oceanicGlass
    }

    var usesLightCovers: Bool {
        self == .clusterLabs || self == .oceanicGlass
    }

    var styleBadge: String {
        switch self {
        case .clusterLabs: tr("Light · Animated", "Claro · Animado")
        case .indigoSol: tr("Animated · Metal", "Animado · Metal")
        case .oceanicGlass: tr("Light · Animated", "Claro · Animado")
        case .carbonTartan: tr("Green 1 · Static", "Verde 1 · Estático")
        case .carbonPatchwork: tr("Green 2 · Static", "Verde 2 · Estático")
        case .macosGraphite: tr("Default", "Predeterminado")
        default: tr("Static", "Estático")
        }
    }

    var displayName: String {
        switch self {
        case .macosGraphite: tr("macOS 27 Graphite", "macOS 27 Grafito")
        case .carbonSalvia: tr("Charcoal & Sage", "Carbón & Salvia")
        case .carbonTartan: tr("Sage Tartan (Green 1)", "Tartán Salvia (Verde 1)")
        case .carbonPatchwork: tr("Sage Patchwork (Green 2)", "Patchwork Salvia (Verde 2)")
        case .indigoSol: tr("Indigo & Lava", "Índigo & Lava")
        case .clusterLabs: "Cluster Labs"
        case .oceanicGlass: tr("Oceanic Glass", "Oceanic Cristal")
        }
    }

    var subtitle: String {
        switch self {
        case .macosGraphite:
            tr(
                "Native dark graphite glass, specular edges, and warm amber accent",
                "Cristal grafito oscuro nativo, bordes especulares y acento ámbar"
            )
        case .carbonSalvia:
            tr(
                "Calm, matte, and organic · Glare-free living room cinema",
                "Serena, mate y orgánica · Cine de salón sin deslumbramiento"
            )
        case .carbonTartan:
            tr(
                "Dark Scottish plaid in charcoal, sage, and diagonally woven cream stripes (Green 1)",
                "Cuadros escoceses oscuros en carbón, salvia y rayas crema tejidas en diagonal (Verde 1)"
            )
        case .carbonPatchwork:
            tr(
                "Irregular woven patchwork of houndstooth, herringbone, and sage-cream checks (Green 2)",
                "Collage textil irregular de pata de gallo, espiga y cuadros salvia y crema (Verde 2)"
            )
        case .indigoSol:
            tr(
                "Layered papercut lava topographic map · Native 60/120 Hz Metal shader",
                "Mapa topográfico de lava papercut en capas · Shader Metal nativo 60/120 Hz"
            )
        case .clusterLabs:
            tr(
                "Torn paper light mode · Cobalt wireframe waves, editorial serif, and light covers",
                "Claro papel roto · Ondas wireframe azul cobalto, serif y carátulas claras"
            )
        case .oceanicGlass:
            tr(
                "Translucent blue 3D glass ribbons · Crisp light covers with highlights",
                "Cintas 3D de cristal azul translúcido · Carátulas claras con reflejos"
            )
        }
    }

    var swatches: [PaletteSwatch] {
        switch self {
        case .carbonSalvia, .carbonTartan, .carbonPatchwork:
            [
                PaletteSwatch(id: "1A232B", name: "Carbón", hex: "#1A232B", value: 0x1A232B),
                PaletteSwatch(id: "58645A", name: "Pizarra", hex: "#58645A", value: 0x58645A),
                PaletteSwatch(id: "83876E", name: "Musgo", hex: "#83876E", value: 0x83876E),
                PaletteSwatch(id: "95977B", name: "Oliva", hex: "#95977B", value: 0x95977B),
                PaletteSwatch(id: "C8C1A2", name: "Arena", hex: "#C8C1A2", value: 0xC8C1A2),
            ]
        case .indigoSol:
            [
                PaletteSwatch(id: "220F4A", name: "Índigo", hex: "#220F4A", value: 0x220F4A),
                PaletteSwatch(id: "1F2980", name: "Cobalto", hex: "#1F2980", value: 0x1F2980),
                PaletteSwatch(id: "630B82", name: "Morado", hex: "#630B82", value: 0x630B82),
                PaletteSwatch(id: "D1087D", name: "Magenta", hex: "#D1087D", value: 0xD1087D),
                PaletteSwatch(id: "FA7274", name: "Coral", hex: "#FA7274", value: 0xFA7274),
                PaletteSwatch(id: "FC9F3A", name: "Mandarina", hex: "#FC9F3A", value: 0xFC9F3A),
                PaletteSwatch(id: "FCD147", name: "Dorado", hex: "#FCD147", value: 0xFCD147),
                PaletteSwatch(id: "FEF698", name: "Crema", hex: "#FEF698", value: 0xFEF698),
            ]
        case .clusterLabs:
            [
                PaletteSwatch(id: "F2F2EE", name: "Papel", hex: "#F2F2EE", value: 0xF2F2EE),
                PaletteSwatch(id: "FFFFFF", name: "Porcelana", hex: "#FFFFFF", value: 0xFFFFFF),
                PaletteSwatch(id: "3B63F6", name: "Azul onda", hex: "#3B63F6", value: 0x3B63F6),
                PaletteSwatch(id: "2952FF", name: "Cobalto", hex: "#2952FF", value: 0x2952FF),
                PaletteSwatch(id: "132257", name: "Tinta", hex: "#132257", value: 0x132257),
            ]
        case .oceanicGlass:
            [
                PaletteSwatch(id: "244B8A", name: "Profundo", hex: "#244B8A", value: 0x244B8A),
                PaletteSwatch(id: "2F5FA8", name: "Cobalto", hex: "#2F5FA8", value: 0x2F5FA8),
                PaletteSwatch(id: "3B6CB7", name: "Cerúleo", hex: "#3B6CB7", value: 0x3B6CB7),
                PaletteSwatch(id: "A8C9FF", name: "Cristal", hex: "#A8C9FF", value: 0xA8C9FF),
                PaletteSwatch(id: "F5F9FF", name: "Blanco", hex: "#F5F9FF", value: 0xF5F9FF),
            ]
        case .macosGraphite:
            [
                PaletteSwatch(id: "18181A", name: "Ónix", hex: "#18181A", value: 0x18181A),
                PaletteSwatch(id: "242426", name: "Grafito", hex: "#242426", value: 0x242426),
                PaletteSwatch(id: "38383A", name: "Acero", hex: "#38383A", value: 0x38383A),
                PaletteSwatch(id: "E5A32E", name: "Ámbar", hex: "#E5A32E", value: 0xE5A32E),
                PaletteSwatch(id: "F4F4F5", name: "Marfil", hex: "#F4F4F5", value: 0xF4F4F5),
            ]
        }
    }

    var theme: SlumberTheme {
        switch self {
        case .carbonSalvia, .carbonTartan, .carbonPatchwork:
            SlumberTheme(
                palette: self,
                isLight: false,
                usesLightCovers: false,
                titleDesign: .default,
                bodyDesign: .default,
                dockSurface: Color(hex: 0x131A20, opacity: self == .carbonSalvia ? 0.62 : 0.78),
                backdropScrim: Color.black.opacity(self == .carbonSalvia ? 0.06 : 0.08),
                backgroundBase: Color(hex: 0x1A232B),
                backgroundLayerTop: Color(hex: 0x58645A, opacity: 0.24),
                backgroundLayerMid: Color(hex: 0x83876E, opacity: 0.14),
                backgroundLayerBottom: Color(hex: 0x58645A, opacity: 0.18),
                surfaceCardTop: Color(hex: 0x243038, opacity: self == .carbonSalvia ? 0.78 : 0.86),
                surfaceCardBottom: Color(hex: 0x161E24, opacity: 0.92),
                surfaceCardFocusedTop: Color(hex: 0x3B4842, opacity: 0.90),
                surfaceCardFocusedBottom: Color(hex: 0x1A232B, opacity: 0.96),
                surfacePanel: Color(hex: 0x1B242B, opacity: self == .carbonSalvia ? 0.68 : 0.82),
                surfacePill: Color(hex: 0x273238, opacity: 0.80),
                borderSubtle: Color(hex: 0x83876E, opacity: 0.34),
                borderElevated: Color(hex: 0x95977B, opacity: 0.56),
                focusRingColors: [
                    Color(hex: 0xC8C1A2),
                    Color(hex: 0x95977B),
                    Color(hex: 0xC8C1A2),
                ],
                focusGlow: Color(hex: 0xC8C1A2, opacity: 0.34),
                textPrimary: Color(hex: 0xE6E1CE),
                textSecondary: Color(hex: 0xB3B29B),
                textMuted: Color(hex: 0x8C8E7A),
                accentPrimary: Color(hex: 0xC8C1A2),
                accentSecondary: Color(hex: 0x95977B),
                accentWarm: Color(hex: 0x83876E),
                activeBadgeBackground: Color(hex: 0xC8C1A2),
                activeBadgeForeground: Color(hex: 0x161E24),
                connectedIndicator: Color(hex: 0xC8C1A2),
                disconnectedIndicator: Color(hex: 0x83876E),
                cardAccents: [
                    CardAccentStyle(primary: Color(hex: 0xC8C1A2), secondary: Color(hex: 0x95977B), glow: Color(hex: 0xC8C1A2, opacity: 0.24)),
                    CardAccentStyle(primary: Color(hex: 0x95977B), secondary: Color(hex: 0x58645A), glow: Color(hex: 0x95977B, opacity: 0.24)),
                    CardAccentStyle(primary: Color(hex: 0xC8C1A2), secondary: Color(hex: 0x83876E), glow: Color(hex: 0x83876E, opacity: 0.26)),
                    CardAccentStyle(primary: Color(hex: 0x83876E), secondary: Color(hex: 0x58645A), glow: Color(hex: 0x58645A, opacity: 0.32)),
                    CardAccentStyle(primary: Color(hex: 0x95977B), secondary: Color(hex: 0x83876E), glow: Color(hex: 0x95977B, opacity: 0.24)),
                    CardAccentStyle(primary: Color(hex: 0xC8C1A2), secondary: Color(hex: 0x58645A), glow: Color(hex: 0xC8C1A2, opacity: 0.20)),
                ]
            )

        case .indigoSol:
            SlumberTheme(
                palette: self,
                isLight: false,
                usesLightCovers: false,
                titleDesign: .default,
                bodyDesign: .default,
                dockSurface: Color(hex: 0x160933, opacity: 0.78),
                backdropScrim: Color(hex: 0x120729, opacity: 0.28),
                backgroundBase: Color(hex: 0x1D0B42),
                backgroundLayerTop: Color(hex: 0x1F2980, opacity: 0.42),
                backgroundLayerMid: Color(hex: 0x630B82, opacity: 0.34),
                backgroundLayerBottom: Color(hex: 0xD1087D, opacity: 0.20),
                surfaceCardTop: Color(hex: 0x201552, opacity: 0.84),
                surfaceCardBottom: Color(hex: 0x160A33, opacity: 0.94),
                surfaceCardFocusedTop: Color(hex: 0x4E1270, opacity: 0.90),
                surfaceCardFocusedBottom: Color(hex: 0x1B1454, opacity: 0.96),
                surfacePanel: Color(hex: 0x180B38, opacity: 0.90),
                surfacePill: Color(hex: 0x291254, opacity: 0.84),
                borderSubtle: Color(hex: 0xFA7274, opacity: 0.28),
                borderElevated: Color(hex: 0xFCD147, opacity: 0.56),
                focusRingColors: [
                    Color(hex: 0xFEF698),
                    Color(hex: 0xFCD147),
                    Color(hex: 0xFC9F3A),
                    Color(hex: 0xFA7274),
                    Color(hex: 0xD1087D),
                    Color(hex: 0xFEF698),
                ],
                focusGlow: Color(hex: 0xFEF698, opacity: 0.44),
                textPrimary: Color(hex: 0xFFF8D6),
                textSecondary: Color(hex: 0xFDE08D, opacity: 0.90),
                textMuted: Color(hex: 0xF9A8B8, opacity: 0.82),
                accentPrimary: Color(hex: 0xFEF698),
                accentSecondary: Color(hex: 0xFC9F3A),
                accentWarm: Color(hex: 0xD1087D),
                activeBadgeBackground: Color(hex: 0xFEF698),
                activeBadgeForeground: Color(hex: 0x1D0B42),
                connectedIndicator: Color(hex: 0xFCD147),
                disconnectedIndicator: Color(hex: 0xFA7274, opacity: 0.72),
                cardAccents: [
                    CardAccentStyle(primary: Color(hex: 0xFC9F3A), secondary: Color(hex: 0xD1087D), glow: Color(hex: 0xFC9F3A, opacity: 0.34)),
                    CardAccentStyle(primary: Color(hex: 0xFCD147), secondary: Color(hex: 0xFC9F3A), glow: Color(hex: 0xFCD147, opacity: 0.32)),
                    CardAccentStyle(primary: Color(hex: 0xFA7274), secondary: Color(hex: 0xD1087D), glow: Color(hex: 0xFA7274, opacity: 0.32)),
                    CardAccentStyle(primary: Color(hex: 0xD1087D), secondary: Color(hex: 0x1F2980), glow: Color(hex: 0xD1087D, opacity: 0.36)),
                    CardAccentStyle(primary: Color(hex: 0xFEF698), secondary: Color(hex: 0xFA7274), glow: Color(hex: 0xFEF698, opacity: 0.30)),
                    CardAccentStyle(primary: Color(hex: 0x9333EA), secondary: Color(hex: 0xD1087D), glow: Color(hex: 0x9333EA, opacity: 0.36)),
                ]
            )

        case .clusterLabs:
            SlumberTheme(
                palette: self,
                isLight: true,
                usesLightCovers: true,
                titleDesign: .serif,
                bodyDesign: .default,
                dockSurface: Color.white.opacity(0.68),
                backdropScrim: Color(hex: 0xF2F2EE, opacity: 0.14),
                backgroundBase: Color(hex: 0xF2F2EE),
                backgroundLayerTop: Color(hex: 0x3B63F6, opacity: 0.10),
                backgroundLayerMid: Color(hex: 0x2952FF, opacity: 0.08),
                backgroundLayerBottom: Color(hex: 0x2952FF, opacity: 0.12),
                surfaceCardTop: Color.white.opacity(0.84),
                surfaceCardBottom: Color(hex: 0xF7F7F3, opacity: 0.92),
                surfaceCardFocusedTop: Color.white.opacity(0.98),
                surfaceCardFocusedBottom: Color(hex: 0xEEF2FF, opacity: 0.98),
                surfacePanel: Color.white.opacity(0.84),
                surfacePill: Color.white.opacity(0.90),
                borderSubtle: Color(hex: 0x2952FF, opacity: 0.18),
                borderElevated: Color(hex: 0x2952FF, opacity: 0.42),
                focusRingColors: [
                    Color(hex: 0x2952FF),
                    Color(hex: 0x3B63F6),
                    Color(hex: 0x1D42E8),
                ],
                focusGlow: Color(hex: 0x2952FF, opacity: 0.24),
                textPrimary: Color(hex: 0x152566),
                textSecondary: Color(hex: 0x354B9E),
                textMuted: Color(hex: 0x5E70B2),
                accentPrimary: Color(hex: 0x2952FF),
                accentSecondary: Color(hex: 0x3B63F6),
                accentWarm: Color(hex: 0x1D42E8),
                activeBadgeBackground: Color(hex: 0x2952FF),
                activeBadgeForeground: Color.white,
                connectedIndicator: Color(hex: 0x15803D),
                disconnectedIndicator: Color(hex: 0xB91C1C),
                cardAccents: [
                    CardAccentStyle(primary: Color(hex: 0x2952FF), secondary: Color(hex: 0x3B63F6), glow: Color(hex: 0x2952FF, opacity: 0.20)),
                    CardAccentStyle(primary: Color(hex: 0x3B63F6), secondary: Color(hex: 0x1D42E8), glow: Color(hex: 0x3B63F6, opacity: 0.18)),
                    CardAccentStyle(primary: Color(hex: 0x1D42E8), secondary: Color(hex: 0x2952FF), glow: Color(hex: 0x1D42E8, opacity: 0.20)),
                    CardAccentStyle(primary: Color(hex: 0x2952FF), secondary: Color(hex: 0x60A5FA), glow: Color(hex: 0x2952FF, opacity: 0.18)),
                    CardAccentStyle(primary: Color(hex: 0x3B63F6), secondary: Color(hex: 0x2952FF), glow: Color(hex: 0x3B63F6, opacity: 0.18)),
                    CardAccentStyle(primary: Color(hex: 0x1E3A8A), secondary: Color(hex: 0x3B63F6), glow: Color(hex: 0x1E3A8A, opacity: 0.18)),
                ]
            )

        case .oceanicGlass:
            SlumberTheme(
                palette: self,
                isLight: true,
                usesLightCovers: true,
                titleDesign: .default,
                bodyDesign: .default,
                dockSurface: Color.white.opacity(0.76),
                backdropScrim: Color(hex: 0xEFF6FF, opacity: 0.10),
                backgroundBase: Color(hex: 0xEAF3FF),
                backgroundLayerTop: Color(hex: 0x7BA9F2, opacity: 0.20),
                backgroundLayerMid: Color(hex: 0x3B6CB7, opacity: 0.12),
                backgroundLayerBottom: Color(hex: 0xD9E9FF, opacity: 0.60),
                surfaceCardTop: Color.white.opacity(0.86),
                surfaceCardBottom: Color(hex: 0xF4F8FF, opacity: 0.96),
                surfaceCardFocusedTop: Color.white.opacity(0.98),
                surfaceCardFocusedBottom: Color(hex: 0xE2EEFF, opacity: 0.98),
                surfacePanel: Color.white.opacity(0.84),
                surfacePill: Color(hex: 0xD9E9FF, opacity: 0.84),
                borderSubtle: Color(hex: 0x2F5FA8, opacity: 0.20),
                borderElevated: Color(hex: 0x2F5FA8, opacity: 0.48),
                focusRingColors: [
                    Color(hex: 0x2F5FA8),
                    Color(hex: 0x7BA9F2),
                    Color(hex: 0x244B8A),
                ],
                focusGlow: Color(hex: 0x7BA9F2, opacity: 0.34),
                textPrimary: Color(hex: 0x17345E),
                textSecondary: Color(hex: 0x35577F),
                textMuted: Color(hex: 0x58789E),
                accentPrimary: Color(hex: 0x2F5FA8),
                accentSecondary: Color(hex: 0x3B6CB7),
                accentWarm: Color(hex: 0x244B8A),
                activeBadgeBackground: Color(hex: 0x2F5FA8),
                activeBadgeForeground: Color.white,
                connectedIndicator: Color(hex: 0x15803D),
                disconnectedIndicator: Color(hex: 0xB91C1C),
                cardAccents: [
                    CardAccentStyle(primary: Color(hex: 0x2F5FA8), secondary: Color(hex: 0x93C5FD), glow: Color(hex: 0x93C5FD, opacity: 0.28)),
                    CardAccentStyle(primary: Color(hex: 0x3869B4), secondary: Color(hex: 0x60A5FA), glow: Color(hex: 0x60A5FA, opacity: 0.24)),
                    CardAccentStyle(primary: Color(hex: 0x244B8A), secondary: Color(hex: 0xBFDBFE), glow: Color(hex: 0xBFDBFE, opacity: 0.22)),
                    CardAccentStyle(primary: Color(hex: 0x3B6CB7), secondary: Color(hex: 0x93C5FD), glow: Color(hex: 0x3B6CB7, opacity: 0.22)),
                    CardAccentStyle(primary: Color(hex: 0x2F5FA8), secondary: Color(hex: 0x7DD3FC), glow: Color(hex: 0x7DD3FC, opacity: 0.22)),
                    CardAccentStyle(primary: Color(hex: 0x244B8A), secondary: Color(hex: 0xA8C9FF), glow: Color(hex: 0xA8C9FF, opacity: 0.24)),
                ]
            )

        case .macosGraphite:
            SlumberTheme(
                palette: self,
                isLight: false,
                usesLightCovers: false,
                titleDesign: .default,
                bodyDesign: .default,
                dockSurface: Color(hex: 0x141416, opacity: 0.72),
                backdropScrim: Color.clear,
                backgroundBase: Color(hex: 0x1A1A1C),
                backgroundLayerTop: Color.white.opacity(0.05),
                backgroundLayerMid: Color(hex: 0x2C2C2E, opacity: 0.30),
                backgroundLayerBottom: Color(hex: 0xE5A32E, opacity: 0.08),
                surfaceCardTop: Color(hex: 0x242426, opacity: 0.90),
                surfaceCardBottom: Color(hex: 0x1B1B1D, opacity: 0.96),
                surfaceCardFocusedTop: Color(hex: 0x323235, opacity: 0.96),
                surfaceCardFocusedBottom: Color(hex: 0x222224, opacity: 0.98),
                surfacePanel: Color(hex: 0x1E1E20, opacity: 0.88),
                surfacePill: Color(hex: 0x2C2C2E, opacity: 0.92),
                borderSubtle: Color.white.opacity(0.10),
                borderElevated: Color.white.opacity(0.22),
                focusRingColors: [
                    Color(hex: 0xF5B041),
                    Color(hex: 0xE5A32E),
                    Color(hex: 0xFDE68A),
                ],
                focusGlow: Color(hex: 0xE5A32E, opacity: 0.28),
                textPrimary: Color(hex: 0xF4F4F5),
                textSecondary: Color(hex: 0xA1A1AA),
                textMuted: Color(hex: 0x71717A),
                accentPrimary: Color(hex: 0xF5B041),
                accentSecondary: Color(hex: 0xE5A32E),
                accentWarm: Color(hex: 0xFBBF24),
                activeBadgeBackground: Color(hex: 0xF4F4F5),
                activeBadgeForeground: Color(hex: 0x141416),
                connectedIndicator: Color(hex: 0x4ADE80),
                disconnectedIndicator: Color(hex: 0xF87171),
                cardAccents: [
                    CardAccentStyle(primary: Color(hex: 0xF5B041), secondary: Color(hex: 0xE5A32E), glow: Color(hex: 0xE5A32E, opacity: 0.22)),
                    CardAccentStyle(primary: Color(hex: 0xF4F4F5), secondary: Color(hex: 0xA1A1AA), glow: Color.white.opacity(0.16)),
                    CardAccentStyle(primary: Color(hex: 0xE5A32E), secondary: Color(hex: 0xD97706), glow: Color(hex: 0xE5A32E, opacity: 0.22)),
                    CardAccentStyle(primary: Color(hex: 0xFBBF24), secondary: Color(hex: 0xE5A32E), glow: Color(hex: 0xFBBF24, opacity: 0.20)),
                    CardAccentStyle(primary: Color(hex: 0xE4E4E7), secondary: Color(hex: 0x71717A), glow: Color.white.opacity(0.14)),
                    CardAccentStyle(primary: Color(hex: 0xF5B041), secondary: Color(hex: 0xF4F4F5), glow: Color(hex: 0xF5B041, opacity: 0.20)),
                ]
            )
        }
    }
}

struct SlumberTheme: Sendable {
    let palette: SlumberPalette
    let isLight: Bool
    let usesLightCovers: Bool
    let titleDesign: Font.Design
    let bodyDesign: Font.Design
    let dockSurface: Color
    let backdropScrim: Color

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

    func titleFont(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: titleDesign)
    }

    func bodyFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: bodyDesign)
    }

    func accent(for index: Int) -> CardAccentStyle {
        guard !cardAccents.isEmpty else {
            return CardAccentStyle(primary: accentPrimary, secondary: accentSecondary, glow: focusGlow)
        }
        return cardAccents[index % cardAccents.count]
    }
}

enum YouTubeEnginePreference: String, CaseIterable, Identifiable, Sendable {
    case vacuumTube = "vacuum_tube"
    case integrated = "integrated"
    case braveTV = "brave_tv"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vacuumTube: tr("VacuumTube (Recommended · AdBlock + SponsorBlock)", "VacuumTube (Recomendado · AdBlock + SponsorBlock)")
        case .integrated: tr("Integrated YouTube (WKWebView Module · 0 MB)", "YouTube Integrado (Módulo WKWebView · 0 MB)")
        case .braveTV: tr("Brave TV (Chromium + Shields)", "Brave TV (Chromium + Shields)")
        }
    }

    var shortLabel: String {
        switch self {
        case .vacuumTube: "VacuumTube"
        case .integrated: tr("Integrated", "Integrado")
        case .braveTV: "Brave TV"
        }
    }

    var next: YouTubeEnginePreference {
        switch self {
        case .vacuumTube: .integrated
        case .integrated: .braveTV
        case .braveTV: .vacuumTube
        }
    }
}

enum SpotifyAudioReceiverPreference: String, CaseIterable, Identifiable, Sendable {
    case spotifast = "spotifast"
    case spotify = "spotify"
    case connectOnly = "connect_only"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .spotifast: "Spotifast"
        case .spotify: tr("Official Spotify", "Spotify oficial")
        case .connectOnly: tr("Connect Only", "Solo Connect")
        }
    }

    var next: SpotifyAudioReceiverPreference {
        switch self {
        case .spotifast: .spotify
        case .spotify: .connectOnly
        case .connectOnly: .spotifast
        }
    }
}

/// Icon on Spontrol's Hub tile (App Options → Hub Icon). Spotify and Spotifast use the real icon of the app
/// installed on this Mac; a choice whose app is missing falls back to Spontrol's own mark.
enum SpontrolHubIcon: String, CaseIterable, Identifiable, Sendable {
    case spontrol
    case spotify
    case spotifast

    var id: String { rawValue }

    var label: String {
        switch self {
        case .spontrol: "Spontrol"
        case .spotify: "Spotify"
        case .spotifast: "Spotifast"
        }
    }

    /// Choices that can be shown right now: Spontrol always, Spotify and Spotifast only when installed.
    static func available(spotifyInstalled: Bool, spotifastInstalled: Bool) -> [SpontrolHubIcon] {
        allCases.filter { icon in
            switch icon {
            case .spontrol: true
            case .spotify: spotifyInstalled
            case .spotifast: spotifastInstalled
            }
        }
    }
}

/// Spontrol Home layout.
enum SpotifyHomeLayout: String, CaseIterable, Identifiable, Sendable {
    /// Greeting + shortcut tiles + recently played songs row + top artists row.
    case minimized
    /// Greeting + recently played as big Hub-style covers.
    case maximized

    var id: String { rawValue }

    var label: String {
        switch self {
        case .minimized: tr("Minimized", "Minimizado")
        case .maximized: tr("Maximized", "Maximizado")
        }
    }

    var next: SpotifyHomeLayout {
        self == .minimized ? .maximized : .minimized
    }
}

/// How often Slumber looks for new GitHub releases on its own.
enum UpdateCheckFrequency: String, CaseIterable, Identifiable, Sendable {
    case never
    case weekly
    case monthly
    /// On every launch (and once a day while Slumber stays open).
    case always

    var id: String { rawValue }

    var label: String {
        switch self {
        case .never: tr("No", "No")
        case .weekly: tr("Weekly", "Semanal")
        case .monthly: tr("Monthly", "Mensual")
        case .always: tr("Yes", "Sí")
        }
    }

    /// Minimum time between automatic checks (`nil` = never check automatically).
    var interval: TimeInterval? {
        switch self {
        case .never: nil
        case .weekly: 7 * 24 * 3600
        case .monthly: 30 * 24 * 3600
        case .always: 24 * 3600
        }
    }

    var next: UpdateCheckFrequency {
        switch self {
        case .never: .weekly
        case .weekly: .monthly
        case .monthly: .always
        case .always: .never
        }
    }
}

@MainActor
@Observable
final class AppSettingsStore {
    private static let paletteKey = "slumber.selectedPalette"
    private static let animatedBackdropsKey = "slumber.animatedBackdropsEnabled"
    private static let hubItemOrderKey = "slumber.hubItemOrder"
    private static let pinnedHubItemIDsKey = "slumber.pinnedHubItemIDs"
    private static let launchFullScreenKey = "slumber.launchInFullScreen"
    private static let captureHomeButtonKey = "slumber.captureHomeButton"
    private static let steamHomeButtonBehaviorKey = "slumber.steamHomeButtonBehavior"
    private static let hasCompletedOnboardingKey = "slumber.hasCompletedOnboarding"
    private static let youtubeAdBlockerKey = "slumber.youtubeAdBlockerEnabled"
    private static let youtubeEngineKey = "slumber.youtubeEnginePreference"
    private static let integratedYouTubeInstalledKey = "slumber.integratedYouTubeInstalled"
    private static let spotifyModuleInstalledKey = "slumber.spotifyModuleInstalled"
    private static let spotifyClientIDKey = "slumber.spotifyClientID"
    private static let spotifyAudioReceiverKey = "slumber.spotifyAudioReceiver"
    private static let spotifyLocalModeKey = "slumber.spotifyLocalModeEnabled"
    private static let spotifyHomeLayoutKey = "slumber.spotifyHomeLayout"
    private static let spontrolHubIconKey = "slumber.spontrolHubIcon"
    private static let updateCheckFrequencyKey = "slumber.updateCheckFrequency"
    private static let packageInstallDirectoryKey = "slumber.packageInstallDirectoryPath"
    private static let displayModeKey = "slumber.displayModePreference"
    private static let forceExternalFullScreenKey = "slumber.forceExternalAppsFullScreen"
    private static let infuseGyroMouseKey = "slumber.infuseGyroMouseEnabled"

    var appLanguage: AppLanguage {
        didSet {
            LocalizationStore.shared.setLanguage(appLanguage)
        }
    }

    /// Button names and glyphs: Automatic (follows the controller in use), Xbox, or PlayStation.
    /// Persisted by `ControllerLayoutStore`, which the whole UI reads.
    var controllerLayout: ControllerLayoutPreference {
        didSet {
            ControllerLayoutStore.shared.setPreference(controllerLayout)
        }
    }

    var selectedPalette: SlumberPalette {
        didSet {
            UserDefaults.standard.set(selectedPalette.rawValue, forKey: Self.paletteKey)
        }
    }

    /// Enables gentle motion in themes with animated waves/ribbons (automatically pauses in the background).
    var animatedBackdropsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(animatedBackdropsEnabled, forKey: Self.animatedBackdropsKey)
        }
    }

    /// Custom order of IDs in the Hub (the first `columnCount` items form the favorites dock).
    var hubItemOrder: [String] {
        didSet {
            UserDefaults.standard.set(hubItemOrder, forKey: Self.hubItemOrderKey)
        }
    }

    /// IDs explicitly pinned to the top Dock (always occupy the first slots in this order).
    var pinnedHubItemIDs: [String] {
        didSet {
            UserDefaults.standard.set(pinnedHubItemIDs, forKey: Self.pinnedHubItemIDsKey)
        }
    }

    var launchInFullScreen: Bool {
        didSet {
            UserDefaults.standard.set(launchInFullScreen, forKey: Self.launchFullScreenKey)
        }
    }

    /// Automatic mode detects a physical TV (>= 30" or a TV name) -> TV Mode; MacBook / mobile / Sidecar -> MacBook Mode.
    var displayModePreference: DisplayModePreference {
        didSet {
            UserDefaults.standard.set(displayModePreference.rawValue, forKey: Self.displayModeKey)
        }
    }

    /// Screen Slumber runs on, and where it opens every app (display UUID); `nil` = Automatic
    /// (TV first, then the largest external screen, then the MacBook). Mac-specific, so not exported.
    private(set) var preferredScreenID: String? {
        didSet {
            UserDefaults.standard.set(preferredScreenID, forKey: SlumberScreens.preferredScreenIDKey)
        }
    }

    /// Name of the chosen screen, shown in Settings while it is disconnected.
    private(set) var preferredScreenName: String? {
        didSet {
            UserDefaults.standard.set(preferredScreenName, forKey: SlumberScreens.preferredScreenNameKey)
        }
    }

    func setPreferredScreen(_ option: SlumberScreenOption?) {
        preferredScreenName = option?.name
        preferredScreenID = option?.id
    }

    /// Forces native full screen in external apps when opening them (Infuse, Plex HTPC, custom apps).
    var forceExternalAppsFullScreen: Bool {
        didSet {
            UserDefaults.standard.set(forceExternalAppsFullScreen, forKey: Self.forceExternalFullScreenKey)
        }
    }

    /// Moves Infuse's rescue pointer with the gyro in a compatible 8BitDo controller.
    var infuseGyroMouseEnabled: Bool {
        didSet {
            UserDefaults.standard.set(infuseGyroMouseEnabled, forKey: Self.infuseGyroMouseKey)
        }
    }

    /// When active, Slumber asks macOS to disable the Home button system gesture (Apple Games)
    /// so Home can be used inside the app.
    var captureHomeButton: Bool {
        didSet {
            UserDefaults.standard.set(captureHomeButton, forKey: Self.captureHomeButtonKey)
        }
    }

    /// What Home does while Steam owns the controller: return to Slumber (default) or stay in Steam on a short press.
    var steamHomeButtonBehavior: SteamHomeButtonBehavior {
        didSet {
            UserDefaults.standard.set(steamHomeButtonBehavior.rawValue, forKey: Self.steamHomeButtonBehaviorKey)
        }
    }

    /// Set once the user finishes or skips the quick start guide shown on first launch.
    var hasCompletedOnboarding: Bool {
        didSet {
            UserDefaults.standard.set(hasCompletedOnboarding, forKey: Self.hasCompletedOnboardingKey)
        }
    }

    /// Native ad blocker (WKContentRuleList + auto-skip) in integrated YouTube TV.
    var youtubeAdBlockerEnabled: Bool {
        didSet {
            UserDefaults.standard.set(youtubeAdBlockerEnabled, forKey: Self.youtubeAdBlockerKey)
        }
    }

    /// Indicates whether the user explicitly installed/enabled the optional Integrated YouTube module (WKWebView).
    /// None of the three YouTube options are installed by default.
    var isIntegratedYouTubeInstalled: Bool {
        didSet {
            UserDefaults.standard.set(isIntegratedYouTubeInstalled, forKey: Self.integratedYouTubeInstalledKey)
        }
    }

    /// YouTube engine chosen by the user (`nil` until one is installed or selected; none is preinstalled).
    var youtubeEnginePreference: YouTubeEnginePreference? {
        didSet {
            if let youtubeEnginePreference {
                UserDefaults.standard.set(youtubeEnginePreference.rawValue, forKey: Self.youtubeEngineKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.youtubeEngineKey)
            }
        }
    }

    /// Optional Spontrol module (Spotify Free or Premium, built into Slumber: nothing to download). It is not installed by default.
    var isSpotifyModuleInstalled: Bool {
        didSet {
            UserDefaults.standard.set(isSpotifyModuleInstalled, forKey: Self.spotifyModuleInstalledKey)
        }
    }

    /// Public Spotify Developer Dashboard Client ID (PKCE; OAuth tokens are stored in Keychain).
    var spotifyClientID: String {
        didSet {
            UserDefaults.standard.set(spotifyClientID, forKey: Self.spotifyClientIDKey)
        }
    }

    /// Preferred local Spotify Connect receiver on this Mac (`nil` = Auto: Spotifast → Spotify → Connect only).
    var spotifyAudioReceiver: SpotifyAudioReceiverPreference? {
        didSet {
            if let spotifyAudioReceiver {
                UserDefaults.standard.set(spotifyAudioReceiver.rawValue, forKey: Self.spotifyAudioReceiverKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.spotifyAudioReceiverKey)
            }
        }
    }

    /// Account-less Spotify mode: the console drives the official Spotify app on this Mac (works with Spotify Free).
    var spotifyLocalModeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(spotifyLocalModeEnabled, forKey: Self.spotifyLocalModeKey)
        }
    }

    /// Spontrol Home layout (Minimized by default).
    var spotifyHomeLayout: SpotifyHomeLayout {
        didSet {
            UserDefaults.standard.set(spotifyHomeLayout.rawValue, forKey: Self.spotifyHomeLayoutKey)
        }
    }

    /// Icon on Spontrol's Hub tile (Spontrol's own mark by default).
    var spontrolHubIcon: SpontrolHubIcon {
        didSet {
            UserDefaults.standard.set(spontrolHubIcon.rawValue, forKey: Self.spontrolHubIconKey)
        }
    }

    /// Moves to the next (`step` 1) or previous (`step` -1) icon among `available`. A saved choice whose app is
    /// no longer installed counts as Spontrol.
    func cycleSpontrolHubIcon(step: Int, available: [SpontrolHubIcon]) {
        guard !available.isEmpty else { return }
        let current = available.firstIndex(of: spontrolHubIcon) ?? 0
        let count = available.count
        spontrolHubIcon = available[((current + step) % count + count) % count]
    }

    /// Automatic checks for new Slumber releases on GitHub (weekly by default).
    var updateCheckFrequency: UpdateCheckFrequency {
        didSet {
            UserDefaults.standard.set(updateCheckFrequency.rawValue, forKey: Self.updateCheckFrequencyKey)
        }
    }

    /// Custom folder for installing apps/packages (e.g. an external SSD). `nil` = `/Applications`.
    var customPackageInstallDirectoryPath: String? {
        didSet {
            if let path = customPackageInstallDirectoryPath?.trimmingCharacters(in: .whitespacesAndNewlines),
               !path.isEmpty,
               path != "/Applications" {
                if customPackageInstallDirectoryPath != path {
                    customPackageInstallDirectoryPath = path
                    return
                }
                UserDefaults.standard.set(path, forKey: Self.packageInstallDirectoryKey)
            } else {
                if customPackageInstallDirectoryPath != nil {
                    customPackageInstallDirectoryPath = nil
                    return
                }
                UserDefaults.standard.removeObject(forKey: Self.packageInstallDirectoryKey)
            }
        }
    }

    var effectivePackageInstallDirectoryPath: String {
        customPackageInstallDirectoryPath ?? "/Applications"
    }

    var theme: SlumberTheme {
        selectedPalette.theme
    }

    init() {
        self.appLanguage = LocalizationStore.shared.language
        self.controllerLayout = ControllerLayoutStore.shared.preference
        if let raw = UserDefaults.standard.string(forKey: Self.paletteKey) {
            if raw == "carbon_tweed" {
                self.selectedPalette = .carbonPatchwork
            } else if raw == "carbon_tartan" || raw == "apple_tv_tweed" {
                self.selectedPalette = .carbonTartan
            } else if let saved = SlumberPalette(rawValue: raw) {
                self.selectedPalette = saved
            } else {
                self.selectedPalette = .macosGraphite
            }
        } else {
            self.selectedPalette = .macosGraphite
        }

        if UserDefaults.standard.object(forKey: Self.animatedBackdropsKey) != nil {
            self.animatedBackdropsEnabled = UserDefaults.standard.bool(forKey: Self.animatedBackdropsKey)
        } else {
            self.animatedBackdropsEnabled = true
        }

        self.hubItemOrder = UserDefaults.standard.stringArray(forKey: Self.hubItemOrderKey) ?? []
        self.pinnedHubItemIDs = UserDefaults.standard.stringArray(forKey: Self.pinnedHubItemIDsKey) ?? []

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

        self.preferredScreenID = UserDefaults.standard.string(forKey: SlumberScreens.preferredScreenIDKey)
        self.preferredScreenName = UserDefaults.standard.string(forKey: SlumberScreens.preferredScreenNameKey)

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

        self.steamHomeButtonBehavior = UserDefaults.standard.string(forKey: Self.steamHomeButtonBehaviorKey)
            .flatMap(SteamHomeButtonBehavior.init(rawValue:)) ?? .returnToSlumber
        self.hasCompletedOnboarding = UserDefaults.standard.bool(forKey: Self.hasCompletedOnboardingKey)

        if UserDefaults.standard.object(forKey: Self.youtubeAdBlockerKey) != nil {
            self.youtubeAdBlockerEnabled = UserDefaults.standard.bool(forKey: Self.youtubeAdBlockerKey)
        } else {
            self.youtubeAdBlockerEnabled = true
        }

        let savedEngine = UserDefaults.standard.string(forKey: Self.youtubeEngineKey)
            .flatMap(YouTubeEnginePreference.init(rawValue:))
        self.youtubeEnginePreference = savedEngine

        if UserDefaults.standard.object(forKey: Self.integratedYouTubeInstalledKey) != nil {
            self.isIntegratedYouTubeInstalled = UserDefaults.standard.bool(forKey: Self.integratedYouTubeInstalledKey)
        } else {
            // Gentle migration: preserve the integrated engine if the user had explicitly saved it before.
            self.isIntegratedYouTubeInstalled = (savedEngine == .integrated)
        }

        self.isSpotifyModuleInstalled = UserDefaults.standard.bool(forKey: Self.spotifyModuleInstalledKey)
        self.spotifyClientID = UserDefaults.standard.string(forKey: Self.spotifyClientIDKey) ?? ""
        self.spotifyAudioReceiver = UserDefaults.standard.string(forKey: Self.spotifyAudioReceiverKey)
            .flatMap(SpotifyAudioReceiverPreference.init(rawValue:))
        self.spotifyLocalModeEnabled = UserDefaults.standard.bool(forKey: Self.spotifyLocalModeKey)
        self.spotifyHomeLayout = UserDefaults.standard.string(forKey: Self.spotifyHomeLayoutKey)
            .flatMap(SpotifyHomeLayout.init(rawValue:)) ?? .minimized
        self.spontrolHubIcon = UserDefaults.standard.string(forKey: Self.spontrolHubIconKey)
            .flatMap(SpontrolHubIcon.init(rawValue:)) ?? .spontrol
        self.updateCheckFrequency = UserDefaults.standard.string(forKey: Self.updateCheckFrequencyKey)
            .flatMap(UpdateCheckFrequency.init(rawValue:)) ?? .weekly

        if let savedDir = UserDefaults.standard.string(forKey: Self.packageInstallDirectoryKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !savedDir.isEmpty,
           savedDir != "/Applications" {
            self.customPackageInstallDirectoryPath = savedDir
        } else {
            self.customPackageInstallDirectoryPath = nil
        }
    }

    func togglePalette() {
        let all = SlumberPalette.allCases
        guard let idx = all.firstIndex(of: selectedPalette) else {
            selectedPalette = .macosGraphite
            return
        }
        selectedPalette = all[(idx + 1) % all.count]
    }

// MARK: - Hub Order and Pinned Favorites in the Dock

    nonisolated struct DockPinResult: Sendable {
        let newIndex: Int
        let isPinned: Bool
        let displacedTitle: String?
    }

    func orderedHubItems(from raw: [HubAppItem]) -> [HubAppItem] {
        guard !pinnedHubItemIDs.isEmpty || !hubItemOrder.isEmpty else { return raw }
        let byID = Dictionary(uniqueKeysWithValues: raw.map { ($0.id, $0) })
        var result: [HubAppItem] = []
        var seen: Set<String> = []
        if hubItemOrder.isEmpty {
            for id in pinnedHubItemIDs {
                if let item = byID[id], seen.insert(id).inserted {
                    result.append(item)
                }
            }
        } else {
            for id in hubItemOrder {
                if let item = byID[id], seen.insert(id).inserted {
                    result.append(item)
                }
            }
        }
        for item in raw where seen.insert(item.id).inserted {
            result.append(item)
        }
        return result
    }

    func isPinnedInDock(_ itemID: String) -> Bool {
        pinnedHubItemIDs.contains(itemID)
    }

    @discardableResult
    func togglePinInDock(_ itemID: String, orderedItems: [HubAppItem], dockCount: Int) -> DockPinResult? {
        let validIDs = Set(orderedItems.map(\.id))
        guard validIDs.contains(itemID) else { return nil }
        let titleByID = Dictionary(uniqueKeysWithValues: orderedItems.map { ($0.id, $0.title) })
        let cap = min(max(1, dockCount), orderedItems.count)

        var pinned = pinnedHubItemIDs.filter { validIDs.contains($0) }
        if pinned.count > cap {
            pinned = Array(pinned.prefix(cap))
        }
        var unpinned = orderedItems.map(\.id).filter { !pinned.contains($0) }
        var displacedTitle: String?

        let targetIdx: Int
        let nowPinned: Bool

        if let existingPinIdx = pinned.firstIndex(of: itemID) {
            pinned.remove(at: existingPinIdx)
        // When removing it from the Dock, place it just below the top row so the change is immediate and visible.
            let insertAt = min(max(0, cap - pinned.count), unpinned.count)
            unpinned.insert(itemID, at: insertAt)
            targetIdx = pinned.count + insertAt
            nowPinned = false
        } else {
            unpinned.removeAll { $0 == itemID }
            if pinned.count >= cap, let displaced = pinned.popLast() {
                unpinned.insert(displaced, at: 0)
                displacedTitle = titleByID[displaced]
            }
            pinned.append(itemID)
            targetIdx = pinned.count - 1
            nowPinned = true
        }

        pinnedHubItemIDs = pinned
        hubItemOrder = pinned + unpinned
        return DockPinResult(newIndex: targetIdx, isPinned: nowPinned, displacedTitle: displacedTitle)
    }

    @discardableResult
    func moveHubItemToIndex(_ itemID: String, to requestedIndex: Int, orderedItems: [HubAppItem], dockCount: Int) -> Int? {
        var ids = orderedItems.map(\.id)
        guard let currentIdx = ids.firstIndex(of: itemID) else { return nil }
        let targetIdx = max(0, min(ids.count - 1, requestedIndex))
        guard targetIdx != currentIdx else { return currentIdx }
        ids.remove(at: currentIdx)
        ids.insert(itemID, at: targetIdx)

        let cap = min(max(1, dockCount), ids.count)
        var pinnedSet = Set(pinnedHubItemIDs)
        if targetIdx < cap {
            pinnedSet.insert(itemID)
        } else {
            pinnedSet.remove(itemID)
        }
        pinnedHubItemIDs = Array(ids.prefix(cap).filter { pinnedSet.contains($0) })
        hubItemOrder = ids
        return targetIdx
    }

    func restoreHubOrder(order: [String], pinned: [String]) {
        pinnedHubItemIDs = pinned
        hubItemOrder = order
    }

    @discardableResult
    func moveHubItem(_ itemID: String, by delta: Int, orderedItems: [HubAppItem], dockCount: Int) -> Int? {
        guard delta != 0 else { return nil }
        var ids = orderedItems.map(\.id)
        guard let currentIdx = ids.firstIndex(of: itemID) else { return nil }
        let targetIdx = max(0, min(ids.count - 1, currentIdx + delta))
        guard targetIdx != currentIdx else { return currentIdx }
        ids.remove(at: currentIdx)
        ids.insert(itemID, at: targetIdx)

        let cap = min(max(1, dockCount), ids.count)
        let currentPinnedSet = Set(pinnedHubItemIDs)
        if !currentPinnedSet.isEmpty {
            let reorderedPinned = ids.prefix(cap).filter { currentPinnedSet.contains($0) }
            pinnedHubItemIDs = Array(reorderedPinned)
        }
        hubItemOrder = ids
        return targetIdx
    }
}
