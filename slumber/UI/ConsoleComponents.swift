import Accelerate
import AppKit
import SwiftUI

private struct SlumberTopSafeInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Safe top inset when the window spans edge to edge across a notched display (MacBook).
    var slumberTopSafeInset: CGFloat {
        get { self[SlumberTopSafeInsetKey.self] }
        set { self[SlumberTopSafeInsetKey.self] = newValue }
    }
}

/// One piece of a keycap: a controller button (named for the active Xbox/PlayStation layout) or plain text.
enum ConsoleKeycapPart {
    case button(ControllerButton)
    /// Short name for combos ("View" instead of "View (-)").
    case compactButton(ControllerButton)
    case text(String)
}

/// Bottom-bar hint: a keycap ("A", "✕", "LB / RB", "↑↓", "Esc") followed by what it does.
/// Controller buttons follow `ControllerLayoutStore`, so the hint switches between Xbox and PlayStation by itself.
struct ConsoleKeycapHint: View {
    let parts: [ConsoleKeycapPart]
    let label: String
    let theme: SlumberTheme
    var emphasized: Bool = false

    /// A keycap that is not a controller button (arrows, keyboard keys).
    init(key: String, label: String, theme: SlumberTheme, emphasized: Bool = false) {
        self.init([.text(key)], label: label, theme: theme, emphasized: emphasized)
    }

    init(button: ControllerButton, label: String, theme: SlumberTheme, emphasized: Bool = false) {
        self.init([.button(button)], label: label, theme: theme, emphasized: emphasized)
    }

    init(_ parts: [ConsoleKeycapPart], label: String, theme: SlumberTheme, emphasized: Bool = false) {
        self.parts = parts
        self.label = label
        self.theme = theme
        self.emphasized = emphasized
    }

    var body: some View {
        let style = ControllerLayoutStore.shared.style
        HStack(spacing: 7) {
            HStack(spacing: 3) {
                ForEach(parts.indices, id: \.self) { index in
                    partView(parts[index], style: style)
                }
            }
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

    @ViewBuilder
    private func partView(_ part: ConsoleKeycapPart, style: ControllerGlyphStyle) -> some View {
        switch part {
        case .text(let text):
            Text(text)
        case .compactButton(let button):
            Text(button.compactName(for: style))
        case .button(let button):
            if let symbol = button.symbolName(for: style) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .heavy))
                    .frame(minWidth: 10)
                    .accessibilityLabel(button.name(for: style))
            } else {
                Text(button.name(for: style))
            }
        }
    }
}

extension View {
    /// Floating macOS 27 / UI Stacks-style container (panels, modals, and Dock):
    /// clean matte fill, a very subtle top specular highlight, and a 1 px hairline border lit from above.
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

    /// macOS 27 / UI Stacks-style card/row surface:
    /// understated and recessed at rest; when focused, it raises a vertical specular veil and a 1 px hairline border without a neon halo.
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

    /// macOS 27 / UI Stacks-style capsule for buttons, status pills, and floating bars.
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

    /// Subtle rounded-square frame for icons inside cards (with a hairline border).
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

    /// Recessed inner track in the `UI Stacks` style (`GPT-5 mini | Claude Sonnet` and `Tokens | Cost | Time`):
    /// groups multiple rows or buttons inside a single clean panel with a 1 px hairline border.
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

    /// Inner row in a `UI Stacks` group: invisible at rest, raised capsule/card with a hairline border when focused.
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

    /// Soft banner/callout tinted with the theme accent (like the amber credits bar in `UI Stacks`).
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

/// Short message about something that was just done, in Settings and in the controller editor.
struct SlumberToast: View {
    let message: String
    let theme: SlumberTheme

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(theme.accentPrimary)
            Text(message)
                .font(.system(size: 13.5, weight: .semibold, design: .default))
                .foregroundStyle(theme.textPrimary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(theme.surfaceCardFocusedTop, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.accentPrimary.opacity(0.55), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.32), radius: 12, y: 4)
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

/// Slumber's logo, reduced once to the exact pixels it covers on the current screen. Letting macOS shrink the large
/// artwork while drawing leaves its thin rings jagged.
struct SlumberLogoImage: View {
    let size: CGFloat
    @Environment(\.displayScale) private var displayScale

    private static var cache: [Int: CGImage] = [:]

    var body: some View {
        if let image = Self.image(pixels: Int((size * displayScale).rounded())) {
            Image(decorative: image, scale: displayScale)
                .frame(width: size, height: size)
        }
    }

    private static func image(pixels: Int) -> CGImage? {
        if let cached = cache[pixels] { return cached }
        guard pixels > 0,
              let source = NSImage(named: "SlumberLogo")?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = bitmap(pixels) else { return nil }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        // Small sizes lose contrast between the rings, so they get a light sharpening.
        let result = pixels <= 128 ? sharpened(context) : context.makeImage()
        cache[pixels] = result
        return result
    }

    private static func bitmap(_ pixels: Int) -> CGContext? {
        CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )
    }

    private static func sharpened(_ context: CGContext) -> CGImage? {
        guard let output = bitmap(context.width), let from = context.data, let to = output.data else {
            return context.makeImage()
        }
        let side = vImagePixelCount(context.width)
        var source = vImage_Buffer(data: from, height: side, width: side, rowBytes: context.bytesPerRow)
        var target = vImage_Buffer(data: to, height: side, width: side, rowBytes: output.bytesPerRow)
        let kernel: [Int16] = [0, -1, 0, -1, 14, -1, 0, -1, 0]
        let error = vImageConvolve_ARGB8888(
            &source, &target, nil, 0, 0, kernel, 3, 3, 10, nil, vImage_Flags(kvImageEdgeExtend)
        )
        return error == kvImageNoError ? output.makeImage() : context.makeImage()
    }
}
