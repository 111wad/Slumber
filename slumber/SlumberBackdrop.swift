import AppKit
import CoreGraphics
import Foundation
import SwiftUI

private struct SlumberAnimationsEnabledKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    /// Controla si los fondos animados están activos (se pausa automáticamente al perder foco o con Reducir movimiento).
    var slumberAnimationsEnabled: Bool {
        get { self[SlumberAnimationsEnabledKey.self] }
        set { self[SlumberAnimationsEnabledKey.self] = newValue }
    }
}

/// Fondo atmosférico y procedural de Slumber a la tasa nativa de la pantalla (60 Hz / 120 Hz ProMotion).
/// - Sombras papercut suavizadas con degradado Gaussiano vectorial (sin pases Gaussian blur offscreen por capa).
/// - Los patrones textiles (Patchwork Salvia y Apple TV Tweed) se rasterizan una sola vez en memoria y se repiten con `.tiledImage`.
/// - La línea de tiempo se pausa cuando Slumber está en segundo plano, en miniaturas `isPreview` o con Reducir movimiento.
struct SlumberBackdrop: View {
    let theme: SlumberTheme
    var focusedAccentGlow: Color? = nil
    var animate: Bool = true
    var isPreview: Bool = false

    @Environment(\.slumberAnimationsEnabled) private var envAnimationsEnabled

    private var shouldAnimate: Bool {
        theme.palette.isAnimated && animate && envAnimationsEnabled && !isPreview
    }

    var body: some View {
        ZStack {
            SlumberBackdropSurface(palette: theme.palette, shouldAnimate: shouldAnimate, isPreview: isPreview)
                .equatable()

            if !isPreview {
                theme.backdropScrim
            }
        }
        .ignoresSafeArea(.all, edges: .all)
        .animation(.easeInOut(duration: 0.30), value: theme.palette)
    }
}

/// Aislado con `Equatable` para que los cambios de foco en las tarjetas nunca reinicien ni redibujen el `TimelineView`.
private struct SlumberBackdropSurface: View, Equatable {
    let palette: SlumberPalette
    let shouldAnimate: Bool
    let isPreview: Bool

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.palette == rhs.palette && lhs.shouldAnimate == rhs.shouldAnimate && lhs.isPreview == rhs.isPreview
    }

    var body: some View {
        if palette.isAnimated {
            TimelineView(.animation(paused: !shouldAnimate)) { context in
                let phase = shouldAnimate ? context.date.timeIntervalSinceReferenceDate : 12.4
                switch palette {
                case .indigoSol:
                    IndigoSolTopographicCanvas(phase: phase, isPreview: isPreview)
                case .clusterLabs:
                    ClusterLabsWireframeCanvas(phase: phase, isPreview: isPreview)
                case .oceanicGlass:
                    OceanicGlassRibbonsCanvas(phase: phase, isPreview: isPreview)
                default:
                    Color.clear
                }
            }
        } else {
            switch palette {
            case .carbonSalvia:
                CarbonSalviaMinimalCanvas()
            case .carbonTartan:
                CachedTiledPatternView(kind: .tartan, isPreview: isPreview)
            case .carbonPatchwork:
                CachedTiledPatternView(kind: .patchwork, isPreview: isPreview)
            case .macosGraphite:
                MacOSGraphiteCanvas()
            default:
                Color(hex: 0x1A1A1C)
            }
        }
    }
}

// MARK: - 1. Índigo & Lava (Mapa topográfico papercut 2D · Shader Metal GPU 60/120 Hz)

private struct IndigoSolTopographicCanvas: View {
    let phase: Double
    let isPreview: Bool

    var body: some View {
        GeometryReader { geo in
            let wrapped = Float(phase.truncatingRemainder(dividingBy: 3600.0))
            Rectangle()
                .colorEffect(
                    ShaderLibrary.indigoLava(
                        .float2(geo.size),
                        .float(isPreview ? 2.4 : wrapped)
                    )
                )
        }
    }
}

// MARK: - 2. Cluster Labs (Papel roto + ondas wireframe azul cobalto · Sin puzzle)

private struct ClusterLabsWireframeCanvas: View {
    let phase: Double
    let isPreview: Bool

    var body: some View {
        Canvas(rendersAsynchronously: !isPreview) { context, size in
            let w = size.width
            let h = size.height
            let t = phase * 0.36

            let paper = Gradient(colors: [
                Color(hex: 0xF5F5F1),
                Color(hex: 0xEFEFEB),
                Color(hex: 0xE7E7E1),
            ])
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(paper, startPoint: .zero, endPoint: CGPoint(x: w, y: h))
            )

            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.55), .clear]),
                    center: CGPoint(x: w * 0.56, y: h * 0.48),
                    startRadius: 20,
                    endRadius: max(w, h) * 0.58
                )
            )

            let strandCount = isPreview ? 12 : 20
            let steps = isPreview ? 44 : 96
            let eyeX = 0.67 + sin(t * 0.42) * 0.02
            let eyeY = 0.54 + cos(t * 0.35) * 0.02
            let eyeRadiusX = 0.155
            let eyeRadiusY = 0.24
            let breathing = 1.0 + sin(t * 0.65) * 0.07
            let twistShift = sin(t * 0.55) * 0.16

            for s in 0..<strandCount {
                let norm = (Double(s) / Double(max(1, strandCount - 1))) * 2.0 - 1.0
                let side: Double = norm < 0 ? -1.0 : 1.0
                let absNorm = abs(norm)
                let ringOffset = (0.13 + absNorm * 0.11) * breathing
                var path = Path()

                for i in 0...steps {
                    let u = Double(i) / Double(steps)
                    let x = u * w
                    let twistAngle = u * .pi * 1.45 - 0.55 + twistShift
                    let spread = (0.14 + 0.09 * sin(u * .pi * 0.9)) * cos(twistAngle)
                    let primaryWave = sin(u * .pi * 2.0 - 0.9 + t * 0.48 + norm * 0.28) * 0.065
                    let secondaryWave = cos(u * .pi * 3.1 + t * 0.32) * 0.018
                    var yNorm = 0.57 + primaryWave + secondaryWave + norm * spread

                    let dx = (u - eyeX) / eyeRadiusX
                    let dy = (yNorm - eyeY) / eyeRadiusY
                    let distSq = dx * dx + dy * dy
                    if distSq < 2.8 {
                        let influence = exp(-distSq * 1.05)
                        let pushDir = abs(yNorm - eyeY) < 0.01 ? side : (yNorm < eyeY ? -1.0 : 1.0)
                        yNorm += pushDir * influence * ringOffset
                    }

                    if u > 0.78 {
                        let rightPinch = 1.0 - pow((u - 0.78) / 0.22, 1.8) * 0.72
                        yNorm = 0.56 + (yNorm - 0.56) * rightPinch
                    }

                    let pt = CGPoint(x: x, y: yNorm * h)
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }

                let edgeWeight = 1.0 - absNorm * 0.52
                let opacity = (0.22 + 0.42 * edgeWeight) * (isPreview ? 0.95 : 0.85)
                let lineWidth = isPreview ? 0.9 : (0.95 + 0.55 * edgeWeight)
                let strokeColor = s.isMultiple(of: 2)
                    ? Color(hex: 0x2952FF, opacity: opacity)
                    : Color(hex: 0x3B63F6, opacity: opacity)
                context.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

// MARK: - 3. Oceanic Cristal (Cintas 3D de cristal azul sin Gaussian blur)

private struct OceanicGlassRibbonsCanvas: View {
    let phase: Double
    let isPreview: Bool

    var body: some View {
        Canvas(rendersAsynchronously: !isPreview) { context, size in
            let w = size.width
            let h = size.height
            let t = phase * 0.26

            let ocean = Gradient(colors: [
                Color(hex: 0xF5F9FF),
                Color(hex: 0xE5F0FF),
                Color(hex: 0xD6E8FF),
            ])
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .linearGradient(ocean, startPoint: .zero, endPoint: CGPoint(x: w, y: h))
            )

            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.82), .clear]),
                    center: CGPoint(x: w * 0.22, y: h * 0.25),
                    startRadius: 10,
                    endRadius: max(w, h) * 0.65
                )
            )

            let ribbons: [(p0: CGPoint, c1: CGPoint, c2: CGPoint, p1: CGPoint, width: Double, shift: Double)] = [
                (CGPoint(x: -0.08 * w, y: 0.14 * h), CGPoint(x: 0.22 * w, y: -0.10 * h), CGPoint(x: 0.14 * w, y: 0.62 * h), CGPoint(x: 0.42 * w, y: 0.56 * h), h * 0.34, 0.0),
                (CGPoint(x: 0.16 * w, y: 0.78 * h), CGPoint(x: 0.28 * w, y: 0.18 * h), CGPoint(x: 0.62 * w, y: 0.12 * h), CGPoint(x: 0.52 * w, y: 0.64 * h), h * 0.40, 1.7),
                (CGPoint(x: 0.44 * w, y: 0.96 * h), CGPoint(x: 0.54 * w, y: 0.38 * h), CGPoint(x: 0.86 * w, y: 0.34 * h), CGPoint(x: 0.78 * w, y: 1.06 * h), h * 0.36, 3.2),
                (CGPoint(x: 0.76 * w, y: 0.86 * h), CGPoint(x: 0.92 * w, y: 0.58 * h), CGPoint(x: 1.06 * w, y: 0.72 * h), CGPoint(x: 1.08 * w, y: 1.08 * h), h * 0.26, 4.5),
            ]

            for (idx, r) in ribbons.enumerated() {
                let driftX = sin(t + r.shift) * w * 0.022
                let driftY = cos(t * 0.85 + r.shift) * h * 0.032

                let p0 = CGPoint(x: r.p0.x + driftX, y: r.p0.y + driftY)
                let c1 = CGPoint(x: r.c1.x - driftX * 0.8, y: r.c1.y + driftY * 1.1)
                let c2 = CGPoint(x: r.c2.x + driftX * 1.1, y: r.c2.y - driftY * 0.9)
                let p1 = CGPoint(x: r.p1.x - driftX * 0.5, y: r.p1.y + driftY)

                var band = Path()
                band.move(to: p0)
                band.addCurve(to: p1, control1: c1, control2: c2)
                band.addLine(to: CGPoint(x: p1.x + r.width * 0.28, y: p1.y + r.width * 0.52))
                band.addCurve(
                    to: CGPoint(x: p0.x - r.width * 0.14, y: p0.y + r.width * 0.46),
                    control1: CGPoint(x: c2.x + r.width * 0.22, y: c2.y + r.width * 0.68),
                    control2: CGPoint(x: c1.x - r.width * 0.10, y: c1.y + r.width * 0.56)
                )
                band.closeSubpath()

                // Sombra vectorial desplazada, sin blur offscreen.
                var shadowBand = band
                shadowBand = shadowBand.offsetBy(dx: 0, dy: isPreview ? 4 : 14)
                context.fill(shadowBand, with: .color(Color(hex: 0x244B8A, opacity: 0.08)))

                let glassFill = Gradient(stops: [
                    .init(color: Color.white.opacity(idx == 1 ? 0.72 : 0.58), location: 0.0),
                    .init(color: Color(hex: 0xB9D5FA, opacity: 0.42), location: 0.42),
                    .init(color: Color(hex: 0x5486C6, opacity: 0.20), location: 0.86),
                    .init(color: Color(hex: 0x244B8A, opacity: 0.12), location: 1.0),
                ])
                context.fill(band, with: .linearGradient(glassFill, startPoint: c1, endPoint: CGPoint(x: p1.x, y: p1.y + r.width * 0.5)))

                var rim = Path()
                rim.move(to: p0)
                rim.addCurve(to: p1, control1: c1, control2: c2)
                context.stroke(
                    rim,
                    with: .linearGradient(
                        Gradient(colors: [.clear, Color.white.opacity(0.92), Color(hex: 0x7BA9F2, opacity: 0.50), .clear]),
                        startPoint: p0,
                        endPoint: p1
                    ),
                    style: StrokeStyle(lineWidth: isPreview ? 1.2 : 2.2, lineCap: .round)
                )
            }

            if !isPreview {
                var rule = Path()
                rule.move(to: CGPoint(x: 0, y: h * 0.36))
                rule.addLine(to: CGPoint(x: w, y: h * 0.36))
                context.stroke(rule, with: .color(Color(hex: 0x244B8A, opacity: 0.14)), lineWidth: 0.8)
            }
        }
    }
}

// MARK: - 4. Patrones textiles rasterizados una sola vez (Apple TV Tweed & Patchwork Salvia)

private enum SlumberTilePatternKind {
    case tartan
    case patchwork
}

@MainActor
private final class SlumberPatternCache {
    static let shared = SlumberPatternCache()

    private var tartanImage: CGImage?
    private var patchworkImage: CGImage?

    private init() {}

    func image(for kind: SlumberTilePatternKind) -> CGImage? {
        switch kind {
        case .tartan:
            if let existing = tartanImage { return existing }
            let created = Self.renderTartanTile(size: 384)
            tartanImage = created
            return created
        case .patchwork:
            if let existing = patchworkImage { return existing }
            let created = Self.renderPatchworkTile(size: 768)
            patchworkImage = created
            return created
        }
    }

    private static func makeBitmapImage(size: Int, draw: (CGContext, CGFloat) -> Void) -> CGImage? {
        let s = CGFloat(size)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return nil
        }
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        draw(ctx, s)
        return ctx.makeImage()
    }

    private nonisolated static func cgColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
        CGColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }

    /// Tartán Salvia (Verde 1, fiel a `image4.png`): fondo carbón azulado profundo, bandas anchas salvia/oliva
    /// y rayas crema tejidas con sarga diagonal real a 45° (con cruces en damero).
    private static func renderTartanTile(size: Int) -> CGImage? {
        makeBitmapImage(size: size) { ctx, s in
            let full = CGRect(x: 0, y: 0, width: s, height: s)
            ctx.setFillColor(cgColor(0x0D151B))
            ctx.fill(full)

            func fillTwillRect(_ rect: CGRect, color: UInt32, alpha: CGFloat, vertical: Bool, pitch: CGFloat = 5.0) {
                ctx.saveGState()
                ctx.clip(to: rect)
                ctx.setFillColor(cgColor(color, alpha: alpha * 0.42))
                ctx.fill(rect)
                ctx.setStrokeColor(cgColor(color, alpha: alpha))
                ctx.setLineWidth(pitch * 0.48)
                let span = rect.width + rect.height
                var d: CGFloat = -span
                while d < span {
                    ctx.beginPath()
                    if vertical {
                        ctx.move(to: CGPoint(x: rect.minX + d, y: rect.minY))
                        ctx.addLine(to: CGPoint(x: rect.minX + d + rect.height, y: rect.maxY))
                    } else {
                        ctx.move(to: CGPoint(x: rect.minX, y: rect.minY + d))
                        ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + d + rect.width))
                    }
                    ctx.strokePath()
                    d += pitch
                }
                ctx.restoreGState()
            }

            // Bandas anchas salvia/oliva translúcidas (horizontales y verticales)
            let wideSalvia: [(CGFloat, CGFloat, UInt32, CGFloat)] = [
                (0.10, 0.18, 0x35443A, 0.68),
                (0.35, 0.08, 0x455346, 0.52),
                (0.58, 0.18, 0x35443A, 0.68),
                (0.84, 0.08, 0x455346, 0.52),
            ]
            for (pos, w, hex, a) in wideSalvia {
                fillTwillRect(CGRect(x: pos * s, y: 0, width: w * s, height: s), color: hex, alpha: a, vertical: true, pitch: 6.0)
                fillTwillRect(CGRect(x: 0, y: pos * s, width: s, height: w * s), color: hex, alpha: a, vertical: false, pitch: 6.0)
            }

            // Líneas oscuras finas que enmarcan los carriles crema
            let darkThreads: [(CGFloat, CGFloat)] = [
                (0.165, 0.008), (0.212, 0.008),
                (0.645, 0.008), (0.692, 0.008),
            ]
            ctx.setFillColor(cgColor(0x070D12, alpha: 0.72))
            for (pos, w) in darkThreads {
                ctx.fill(CGRect(x: pos * s, y: 0, width: w * s, height: s))
                ctx.fill(CGRect(x: 0, y: pos * s, width: s, height: w * s))
            }

            // Rayas crema/arena tejidas en sarga diagonal (principales + finas secundarias)
            let creamStripes: [(CGFloat, CGFloat, UInt32, CGFloat)] = [
                (0.175, 0.035, 0xCFC8AA, 0.86),
                (0.655, 0.035, 0xCFC8AA, 0.86),
                (0.020, 0.015, 0xA8A68B, 0.78),
                (0.495, 0.015, 0xA8A68B, 0.78),
            ]
            for (pos, w, hex, a) in creamStripes {
                fillTwillRect(CGRect(x: pos * s, y: 0, width: w * s, height: s), color: hex, alpha: a, vertical: true, pitch: 4.2)
                fillTwillRect(CGRect(x: 0, y: pos * s, width: s, height: w * s), color: hex, alpha: a, vertical: false, pitch: 4.2)
            }
        }
    }

    /// Collage patchwork textil irregular fiel a la referencia de Apple TV:
    /// retales de distintos tamaños en mosaico escalonado con tiras puente verticales y alto contraste
    /// en negro tinta, salvia, oliva y crema marfil (8 tejidos distintos).
    private static func renderPatchworkTile(size: Int) -> CGImage? {
        makeBitmapImage(size: size) { ctx, s in
            // Base de seguridad para garantizar cero huecos
            drawGlenPlaid(ctx: ctx, rect: CGRect(x: 0, y: 0, width: s, height: s), step: 7, base: 0x0E151C, mid: 0x5B675B, accent: 0xE2DCC4)

            let bands: [(y0: CGFloat, y1: CGFloat, splits: [CGFloat], kinds: [Int])] = [
                (0.00, 0.17, [0.00, 0.16, 0.31, 0.44, 0.62, 0.75, 0.89, 1.00], [5, 0, 6, 4, 2, 7, 1]),
                (0.17, 0.35, [0.00, 0.21, 0.33, 0.51, 0.63, 0.82, 1.00],       [3, 4, 1, 7, 0, 2]),
                (0.35, 0.53, [0.00, 0.13, 0.28, 0.42, 0.58, 0.72, 0.87, 1.00], [0, 6, 3, 2, 4, 5, 1]),
                (0.53, 0.70, [0.00, 0.19, 0.36, 0.48, 0.66, 0.81, 1.00],       [4, 1, 7, 0, 3, 6]),
                (0.70, 0.86, [0.00, 0.14, 0.27, 0.45, 0.57, 0.74, 0.90, 1.00], [7, 2, 5, 1, 6, 0, 4]),
                (0.86, 1.00, [0.00, 0.20, 0.35, 0.52, 0.68, 0.84, 1.00],       [2, 0, 4, 3, 7, 5]),
            ]

            for band in bands {
                for i in 0..<(band.splits.count - 1) {
                    let rect = CGRect(
                        x: band.splits[i] * s,
                        y: band.y0 * s,
                        width: (band.splits[i + 1] - band.splits[i]) * s,
                        height: (band.y1 - band.y0) * s
                    )
                    drawPatch(ctx: ctx, rect: rect, kind: band.kinds[i % band.kinds.count])
                }
            }

            // Tiras puente verticales para romper cualquier línea horizontal continua (como un quilt real)
            let bridges: [(x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, kind: Int)] = [
                (0.06, 0.09, 0.11, 0.32, 0),
                (0.37, 0.22, 0.09, 0.34, 4),
                (0.67, 0.04, 0.10, 0.30, 1),
                (0.22, 0.56, 0.12, 0.30, 0),
                (0.54, 0.44, 0.10, 0.34, 7),
                (0.84, 0.62, 0.11, 0.32, 2),
                (0.45, 0.82, 0.12, 0.28, 3), // envuelve en Y (0.82..1.10)
            ]

            for b in bridges {
                let rect = CGRect(x: b.x * s, y: b.y * s, width: b.w * s, height: b.h * s)
                drawPatch(ctx: ctx, rect: rect, kind: b.kind)
                if b.y + b.h > 1.0 {
                    let wrapped = rect.offsetBy(dx: 0, dy: -s)
                    drawPatch(ctx: ctx, rect: wrapped, kind: b.kind)
                }
            }
        }
    }

    private static func drawPatch(ctx: CGContext, rect: CGRect, kind: Int) {
        ctx.saveGState()
        ctx.clip(to: rect)
        switch kind {
        case 0:
            drawHoundstooth(ctx: ctx, rect: rect, step: 40, dark: 0x0A1016, light: 0xEAE4CC)
        case 1:
            drawHoundstooth(ctx: ctx, rect: rect, step: 26, dark: 0x0D141B, light: 0xDDD7BE)
        case 2:
            drawHoundstooth(ctx: ctx, rect: rect, step: 14, dark: 0x0E161D, light: 0xD6D0B8)
        case 3:
            drawHoundstooth(ctx: ctx, rect: rect, step: 20, dark: 0x10181F, light: 0x93987C)
        case 4:
            drawHerringbone(ctx: ctx, rect: rect, band: 12, pitch: 4.5, dark: 0x0D141B, light: 0xE2DCC4)
        case 5:
            drawHerringbone(ctx: ctx, rect: rect, band: 11, pitch: 4.2, dark: 0x10181F, light: 0x6F7A68)
        case 6:
            drawGlenPlaid(ctx: ctx, rect: rect, step: 6.5, base: 0x0E161D, mid: 0x606D60, accent: 0xE4DEC6)
        default:
            drawBuffaloCheck(ctx: ctx, rect: rect, cell: 16, dark: 0x0C131A, mid: 0x4E5B50, light: 0xCFC9AE)
        }
        // Costura oscura + puntada clara muy sutil en el perímetro del retal
        let inset = rect.insetBy(dx: 0.6, dy: 0.6)
        ctx.setStrokeColor(cgColor(0x060A0E, alpha: 0.78))
        ctx.setLineWidth(1.2)
        ctx.stroke(inset)
        ctx.setStrokeColor(cgColor(0xE6E0C8, alpha: 0.16))
        ctx.setLineWidth(0.6)
        ctx.setLineDash(phase: 0, lengths: [3, 3])
        ctx.stroke(rect.insetBy(dx: 2.0, dy: 2.0))
        ctx.restoreGState()
    }

    private static func drawBuffaloCheck(ctx: CGContext, rect: CGRect, cell: CGFloat, dark: UInt32, mid: UInt32, light: UInt32) {
        ctx.setFillColor(cgColor(dark))
        ctx.fill(rect)
        var row = 0
        var y = rect.minY
        while y < rect.maxY + cell {
            var col = 0
            var x = rect.minX
            while x < rect.maxX + cell {
                let sum = (row + col) % 2
                if row.isMultiple(of: 2) && col.isMultiple(of: 2) {
                    ctx.setFillColor(cgColor(light))
                } else if sum == 1 {
                    ctx.setFillColor(cgColor(mid))
                } else {
                    ctx.setFillColor(cgColor(dark))
                }
                ctx.fill(CGRect(x: x, y: y, width: cell, height: cell))
                x += cell
                col += 1
            }
            y += cell
            row += 1
        }
    }

    /// Teselación clásica exacta 50/50 de pata de gallo (cuatro cuadrantes 2q×2q con dientes a 45°).
    private static func drawHoundstooth(ctx: CGContext, rect: CGRect, step: CGFloat, dark: UInt32, light: UInt32) {
        ctx.setFillColor(cgColor(dark))
        ctx.fill(rect)
        ctx.setFillColor(cgColor(light))

        let q = step / 4.0
        var y = rect.minY - step
        while y < rect.maxY + step {
            var x = rect.minX - step
            while x < rect.maxX + step {
                // Q1: bloque claro 2q×2q
                ctx.fill(CGRect(x: x, y: y, width: q * 2, height: q * 2))

                // Q2 (arriba-derecha): diente superior + franja diagonal encajada
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x + q * 2, y: y))
                ctx.addLine(to: CGPoint(x: x + q * 3, y: y))
                ctx.addLine(to: CGPoint(x: x + q * 2, y: y + q))
                ctx.closePath()
                ctx.fillPath()

                ctx.beginPath()
                ctx.move(to: CGPoint(x: x + q * 4, y: y))
                ctx.addLine(to: CGPoint(x: x + q * 4, y: y + q))
                ctx.addLine(to: CGPoint(x: x + q * 3, y: y + q * 2))
                ctx.addLine(to: CGPoint(x: x + q * 2, y: y + q * 2))
                ctx.closePath()
                ctx.fillPath()

                // Q3 (abajo-izquierda): diente izquierdo + franja diagonal encajada
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x, y: y + q * 2))
                ctx.addLine(to: CGPoint(x: x + q, y: y + q * 2))
                ctx.addLine(to: CGPoint(x: x, y: y + q * 3))
                ctx.closePath()
                ctx.fillPath()

                ctx.beginPath()
                ctx.move(to: CGPoint(x: x + q * 2, y: y + q * 2))
                ctx.addLine(to: CGPoint(x: x + q * 2, y: y + q * 3))
                ctx.addLine(to: CGPoint(x: x + q, y: y + q * 4))
                ctx.addLine(to: CGPoint(x: x, y: y + q * 4))
                ctx.closePath()
                ctx.fillPath()

                x += step
            }
            y += step
        }
    }

    private static func drawHerringbone(ctx: CGContext, rect: CGRect, band: CGFloat, pitch: CGFloat, dark: UInt32, light: UInt32) {
        ctx.setFillColor(cgColor(dark))
        ctx.fill(rect)
        ctx.setStrokeColor(cgColor(light))
        ctx.setLineWidth(pitch * 0.48)

        var col = 0
        var x = rect.minX
        while x < rect.maxX + band {
            let goingUp = col.isMultiple(of: 2)
            var y = rect.minY - band
            while y < rect.maxY + band {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x, y: goingUp ? y + band * 0.5 : y))
                ctx.addLine(to: CGPoint(x: x + band, y: goingUp ? y : y + band * 0.5))
                ctx.strokePath()
                y += pitch
            }
            x += band
            col += 1
        }
    }

    private static func drawGlenPlaid(ctx: CGContext, rect: CGRect, step: CGFloat, base: UInt32, mid: UInt32, accent: UInt32) {
        ctx.setFillColor(cgColor(base))
        ctx.fill(rect)
        var pos = rect.minX
        var idx = 0
        while pos < rect.maxX + step {
            let isAccent = idx.isMultiple(of: 6)
            ctx.setFillColor(cgColor(isAccent ? accent : mid, alpha: isAccent ? 0.55 : 0.28))
            ctx.fill(CGRect(x: pos, y: rect.minY, width: isAccent ? 1.5 : 2.5, height: rect.height))
            pos += step
            idx += 1
        }
        pos = rect.minY
        idx = 0
        while pos < rect.maxY + step {
            let isAccent = idx.isMultiple(of: 6)
            ctx.setFillColor(cgColor(isAccent ? accent : mid, alpha: isAccent ? 0.48 : 0.26))
            ctx.fill(CGRect(x: rect.minX, y: pos, width: rect.width, height: isAccent ? 1.5 : 2.5))
            pos += step
            idx += 1
        }
    }
}

private struct CachedTiledPatternView: View {
    let kind: SlumberTilePatternKind
    let isPreview: Bool

    var body: some View {
        let tile = SlumberPatternCache.shared.image(for: kind)
        // `scale` en `Image(decorative:scale:)` divide el tamaño en puntos: mayor valor = patrón más pequeño/denso.
        let imageScale: CGFloat = switch kind {
        case .tartan: isPreview ? 2.4 : 1.05
        case .patchwork: isPreview ? 3.2 : 1.38
        }
        let vignetteOpacity: Double = switch kind {
        case .tartan: 0.24
        case .patchwork: 0.20
        }
        ZStack {
            if let tile {
                Image(decorative: tile, scale: imageScale, orientation: .up)
                    .resizable(resizingMode: .tile)
                    .interpolation(.medium)
            } else {
                Color(hex: 0x161E24)
            }

            if !isPreview {
                RadialGradient(
                    colors: [.clear, Color(hex: 0x0A0F14, opacity: vignetteOpacity)],
                    center: .center,
                    startRadius: 320,
                    endRadius: 1120
                )
            }
        }
    }
}

// MARK: - 5. Carbón & Salvia (Mate arquitectónico sereno · Estático)

private struct CarbonSalviaMinimalCanvas: View {
    var body: some View {
        ZStack {
            Color(hex: 0x161E24)

            RadialGradient(
                colors: [Color(hex: 0x58645A, opacity: 0.28), .clear],
                center: .topLeading,
                startRadius: 30,
                endRadius: 760
            )

            RadialGradient(
                colors: [Color(hex: 0x83876E, opacity: 0.16), .clear],
                center: .trailing,
                startRadius: 20,
                endRadius: 700
            )

            Canvas { context, size in
                let w = size.width
                let h = size.height

                var ridge1 = Path()
                ridge1.move(to: CGPoint(x: 0, y: h * 0.72))
                ridge1.addLine(to: CGPoint(x: w * 0.34, y: h * 0.58))
                ridge1.addLine(to: CGPoint(x: w * 0.70, y: h * 0.64))
                ridge1.addLine(to: CGPoint(x: w, y: h * 0.52))
                ridge1.addLine(to: CGPoint(x: w, y: h))
                ridge1.addLine(to: CGPoint(x: 0, y: h))
                ridge1.closeSubpath()
                context.fill(ridge1, with: .color(Color(hex: 0x58645A, opacity: 0.12)))

                var ridge2 = Path()
                ridge2.move(to: CGPoint(x: 0, y: h * 0.86))
                ridge2.addLine(to: CGPoint(x: w * 0.48, y: h * 0.74))
                ridge2.addLine(to: CGPoint(x: w, y: h * 0.82))
                ridge2.addLine(to: CGPoint(x: w, y: h))
                ridge2.addLine(to: CGPoint(x: 0, y: h))
                ridge2.closeSubpath()
                context.fill(ridge2, with: .color(Color(hex: 0x11181D, opacity: 0.55)))
            }

            LinearGradient(
                colors: [Color.black.opacity(0.18), .clear, Color.black.opacity(0.32)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .drawingGroup(opaque: true)
    }
}

// MARK: - 6. macOS 27 Grafito (Cristal oscuro grafito & ámbar · Estático)

private struct MacOSGraphiteCanvas: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x2C2C2E), Color(hex: 0x1F1F21), Color(hex: 0x151517)],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                colors: [Color.white.opacity(0.065), .clear],
                center: .top,
                startRadius: 20,
                endRadius: 680
            )

            RadialGradient(
                colors: [Color(hex: 0xE5A32E, opacity: 0.085), .clear],
                center: .bottom,
                startRadius: 30,
                endRadius: 720
            )
        }
        .drawingGroup(opaque: true)
    }
}
