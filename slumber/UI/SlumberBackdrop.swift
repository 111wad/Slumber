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
                CachedTiledPatternView(isPreview: isPreview)
            case .carbonPatchwork:
                PatchworkSalviaBackdropView(isPreview: isPreview)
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

// MARK: - 4. Patrones textiles (Tartán Salvia procedural & Patchwork Salvia fotográfico)

@MainActor
private final class SlumberPatternCache {
    static let shared = SlumberPatternCache()

    private var tartanImage: CGImage?

    private init() {}

    func tartanTileImage() -> CGImage? {
        if let existing = tartanImage { return existing }
        let created = Self.renderTartanTile(size: 384)
        tartanImage = created
        return created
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
}

private struct CachedTiledPatternView: View {
    let isPreview: Bool

    var body: some View {
        let tile = SlumberPatternCache.shared.tartanTileImage()
        let imageScale: CGFloat = isPreview ? 2.4 : 1.05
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
                    colors: [.clear, Color(hex: 0x0A0F14, opacity: 0.24)],
                    center: .center,
                    startRadius: 320,
                    endRadius: 1120
                )
            }
        }
    }
}

private struct PatchworkSalviaBackdropView: View {
    let isPreview: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Image("PatchworkSalviaBackdrop")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: max(1, geo.size.width), height: max(1, geo.size.height))
                    .clipped()

                if !isPreview {
                    RadialGradient(
                        colors: [.clear, Color(hex: 0x0A0F14, opacity: 0.16)],
                        center: .center,
                        startRadius: 340,
                        endRadius: 1180
                    )
                }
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
