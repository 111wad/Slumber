import SwiftUI

private struct SlumberTopSafeInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Margen superior seguro cuando la ventana llena de borde a borde una pantalla con notch (MacBook).
    var slumberTopSafeInset: CGFloat {
        get { self[SlumberTopSafeInsetKey.self] }
        set { self[SlumberTopSafeInsetKey.self] = newValue }
    }
}

struct ConsoleKeycapHint: View {
    let key: String
    let label: String
    let theme: SlumberTheme
    var emphasized: Bool = false

    var body: some View {
        HStack(spacing: 7) {
            Text(key)
                .font(.system(size: 11, weight: .semibold, design: theme.bodyDesign))
                .foregroundStyle(emphasized ? theme.activeBadgeForeground : theme.textPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .slumberMacOSPillSurface(theme: theme, isEmphasized: emphasized)

            Text(label)
                .font(.system(size: 12, weight: .medium, design: theme.bodyDesign))
                .foregroundStyle(theme.textSecondary)
        }
    }
}

extension View {
    /// Contenedor flotante estilo macOS 27 / UI Stacks (paneles, modales y Dock):
    /// relleno mate limpio, brillo especular superior muy sutil y borde hairline de 1 px iluminado desde arriba.
    func slumberMacOSPanelSurface(
        theme: SlumberTheme,
        cornerRadius: CGFloat = 24,
        fill: Color? = nil
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let baseFill = fill ?? theme.surfacePanel
        let topSheen = Color.white.opacity(theme.isLight ? 0.52 : 0.05)
        let rimTop = Color.white.opacity(theme.isLight ? 0.92 : 0.19)
        let rimMid = theme.borderSubtle.opacity(theme.isLight ? 0.65 : 0.58)
        let rimBottom = theme.isLight ? theme.borderSubtle.opacity(0.45) : Color.black.opacity(0.32)

        return self
            .background(
                ZStack {
                    shape.fill(baseFill)
                    shape.fill(
                        LinearGradient(
                            colors: [topSheen, .clear],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.38)
                        )
                    )
                }
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [rimTop, rimMid, rimBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            )
            .shadow(
                color: Color.black.opacity(theme.isLight ? 0.12 : 0.34),
                radius: 14,
                y: 6
            )
    }

    /// Superficie de tarjeta/fila estilo macOS 27 / UI Stacks:
    /// en reposo es sobria y encastrada; al enfocar eleva un velo especular vertical y un borde hairline de 1 px sin halo neón.
    func slumberMacOSCardSurface(
        theme: SlumberTheme,
        cornerRadius: CGFloat = 16,
        isFocused: Bool = false,
        fill: Color? = nil
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let topColor = fill ?? (isFocused ? theme.surfaceCardFocusedTop : theme.surfaceCardTop)
        let bottomColor = fill ?? (isFocused ? theme.surfaceCardFocusedBottom : theme.surfaceCardBottom)
        let rimTop: Color = isFocused
            ? (theme.isLight ? theme.accentPrimary.opacity(0.62) : Color.white.opacity(0.30))
            : (theme.isLight ? Color.white.opacity(0.82) : Color.white.opacity(0.09))
        let rimBottom: Color = isFocused
            ? theme.borderElevated.opacity(theme.isLight ? 0.65 : 0.72)
            : theme.borderSubtle.opacity(theme.isLight ? 0.68 : 0.55)

        return self
            .background(
                ZStack {
                    shape.fill(
                        LinearGradient(
                            colors: [topColor, bottomColor],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    if isFocused {
                        shape.fill(
                            LinearGradient(
                                colors: [Color.white.opacity(theme.isLight ? 0.36 : 0.07), .clear],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.55)
                            )
                        )
                    }
                }
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [rimTop, rimBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: isFocused ? 1.2 : 1
                )
            )
            .shadow(
                color: isFocused ? Color.black.opacity(theme.isLight ? 0.09 : 0.22) : .clear,
                radius: isFocused ? 6 : 0,
                y: isFocused ? 3 : 0
            )
    }

    /// Cápsula estilo macOS 27 / UI Stacks para botones, pastillas de estado y barras flotantes.
    func slumberMacOSPillSurface(
        theme: SlumberTheme,
        isEmphasized: Bool = false,
        isFocused: Bool = false,
        borderColor: Color? = nil,
        fill: Color? = nil
    ) -> some View {
        let baseFill = fill ?? (isEmphasized ? theme.activeBadgeBackground : (isFocused ? theme.surfaceCardFocusedTop : theme.surfacePill))
        let rimTop: Color = if let borderColor {
            borderColor
        } else if isEmphasized {
            Color.white.opacity(theme.isLight ? 0.35 : 0.55)
        } else if isFocused {
            theme.isLight ? theme.accentPrimary.opacity(0.65) : Color.white.opacity(0.32)
        } else {
            theme.isLight ? Color.white.opacity(0.88) : Color.white.opacity(0.16)
        }
        let rimBottom: Color = if let borderColor {
            borderColor.opacity(0.72)
        } else if isEmphasized {
            Color.clear
        } else {
            theme.borderSubtle.opacity(0.65)
        }

        return self
            .background(
                ZStack {
                    Capsule().fill(baseFill)
                    if !isEmphasized {
                        Capsule().fill(
                            LinearGradient(
                                colors: [Color.white.opacity(theme.isLight ? 0.45 : (isFocused ? 0.09 : 0.04)), .clear],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.6)
                            )
                        )
                    }
                }
            )
            .overlay(
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [rimTop, rimBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: isFocused && !isEmphasized ? 1.2 : 1
                )
            )
            .shadow(
                color: (isEmphasized || isFocused) ? Color.black.opacity(theme.isLight ? 0.10 : 0.24) : .clear,
                radius: (isEmphasized || isFocused) ? 4 : 0,
                y: (isEmphasized || isFocused) ? 2 : 0
            )
    }

    /// Marco cuadrado redondeado discreto para iconos dentro de tarjetas (con borde hairline).
    func slumberMacOSIconBadge(
        theme: SlumberTheme,
        size: CGFloat = 36,
        cornerRadius: CGFloat = 10,
        isFocused: Bool = false,
        accentTint: Color? = nil,
        fill: Color? = nil
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fillColor: Color = if let accentTint {
            accentTint
        } else if isFocused {
            theme.activeBadgeBackground
        } else if let fill {
            fill
        } else {
            theme.surfacePill
        }
        let rimColor: Color = isFocused || accentTint != nil
            ? Color.white.opacity(theme.isLight ? 0.35 : 0.20)
            : (theme.isLight ? theme.borderSubtle : Color.white.opacity(0.10))

        return self
            .frame(width: size, height: size)
            .background(fillColor, in: shape)
            .overlay(shape.strokeBorder(rimColor, lineWidth: 1))
    }

    /// Pista interior encastrada estilo `UI Stacks` (`GPT-5 mini | Claude Sonnet` y `Tokens | Cost | Time`):
    /// agrupa varias filas o botones dentro de un único panel limpio con borde hairline de 1 px.
    func slumberMacOSGroupSurface(
        theme: SlumberTheme,
        cornerRadius: CGFloat = 16
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fill = theme.isLight ? Color.black.opacity(0.03) : Color.black.opacity(0.24)
        let rim = theme.isLight ? Color.black.opacity(0.07) : Color.white.opacity(0.07)
        return self
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(rim, lineWidth: 1))
    }

    /// Fila interior dentro de un grupo `UI Stacks`: invisible en reposo y cápsula/tarjeta elevada con borde hairline al enfocar.
    func slumberMacOSGroupedRow(
        theme: SlumberTheme,
        cornerRadius: CGFloat = 12,
        isFocused: Bool = false
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let rimTop: Color = isFocused
            ? (theme.isLight ? theme.accentPrimary.opacity(0.55) : Color.white.opacity(0.26))
            : .clear
        let rimBottom: Color = isFocused
            ? (theme.isLight ? theme.borderElevated.opacity(0.55) : Color.white.opacity(0.06))
            : .clear

        return self
            .background(
                Group {
                    if isFocused {
                        ZStack {
                            shape.fill(
                                LinearGradient(
                                    colors: [theme.surfaceCardFocusedTop, theme.surfaceCardFocusedBottom],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            shape.fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(theme.isLight ? 0.35 : 0.06), .clear],
                                    startPoint: .top,
                                    endPoint: UnitPoint(x: 0.5, y: 0.55)
                                )
                            )
                        }
                    } else {
                        Color.clear
                    }
                }
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [rimTop, rimBottom], startPoint: .top, endPoint: .bottom),
                    lineWidth: isFocused ? 1.1 : 0
                )
            )
            .shadow(
                color: isFocused ? Color.black.opacity(theme.isLight ? 0.07 : 0.20) : .clear,
                radius: isFocused ? 6 : 0,
                y: isFocused ? 2 : 0
            )
    }

    /// Banner/callout suave teñido con el acento del tema (como la barra ámbar de créditos de `UI Stacks`).
    func slumberMacOSCalloutSurface(
        theme: SlumberTheme,
        cornerRadius: CGFloat = 14,
        tint: Color? = nil
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let accent = tint ?? theme.accentPrimary
        return self
            .background(accent.opacity(theme.isLight ? 0.10 : 0.11), in: shape)
            .overlay(shape.strokeBorder(accent.opacity(theme.isLight ? 0.26 : 0.24), lineWidth: 1))
    }
}

struct SlumberHairlineDivider: View {
    let theme: SlumberTheme
    var horizontalInset: CGFloat = 14

    var body: some View {
        Rectangle()
            .fill(theme.isLight ? Color.black.opacity(0.065) : Color.white.opacity(0.065))
            .frame(height: 1)
            .padding(.horizontal, horizontalInset)
    }
}

struct PaletteDotsPreview: View {
    let palette: SlumberPalette
    var dotSize: CGFloat = 10

    var body: some View {
        HStack(spacing: -3) {
            ForEach(palette.swatches.prefix(5)) { swatch in
                Circle()
                    .fill(swatch.color)
                    .frame(width: dotSize, height: dotSize)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.28), lineWidth: 0.8)
                    )
            }
        }
    }
}
