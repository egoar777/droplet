import SwiftUI

struct LiquidSurface: View {
    let frame: LiquidFrame
    let contour: LiquidContour
    let cursor: CGPoint?
    let cursorStrength: Double
    let time: Double
    let energy: WaveEnergy
    let look: WaveLook
    let solid: Bool
    var glowIntensity: Double = 1

    var body: some View {
        let rect = frame.rect
        ZStack {
            contour
                .fill(.black.opacity(0.39))
                .blur(radius: 12)
                .offset(y: 8)

            if !solid {
                Color.clear
                    .glassEffect(.clear, in: contour)
            }

            Canvas { context, bounds in
                let outline = contour.path(in: CGRect(origin: .zero, size: bounds))
                var glass = context
                glass.clip(to: outline)
                drawTint(in: glass, outline: outline, rect: rect)
                if glowIntensity > 0.001 {
                    var glow = glass
                    glow.opacity = glowIntensity
                    drawGlow(in: glow, rect: rect)
                }
                if let cursor, cursorStrength > 0.02 {
                    bloom(in: glass, at: cursor, x: 41, y: 29, color: .white, strength: 0.17 * cursorStrength)
                }
                drawRim(in: glass, outline: outline, rect: rect, weight: 5.2, inner: true)
                drawRim(in: context, outline: outline, rect: rect, weight: 1.15, inner: false)
            }
            .saturation(look.saturation)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawTint(in context: GraphicsContext, outline: Path, rect: CGRect) {
        let tint = Gradient(stops: [
            .init(color: Color(red: 0.08, green: 0.13, blue: 0.26).opacity(solid ? 1 : 0.72), location: 0),
            .init(color: Color(red: 0.11, green: 0.17, blue: 0.28).opacity(solid ? 1 : 0.48), location: 0.43),
            .init(color: Color(red: 0.15, green: 0.17, blue: 0.32).opacity(solid ? 1 : 0.42), location: 0.75),
            .init(color: Color(red: 0.28, green: 0.40, blue: 0.54).opacity(solid ? 1 : 0.47), location: 1)
        ])
        context.fill(outline, with: .linearGradient(tint,
                                                     startPoint: CGPoint(x: rect.midX, y: rect.minY),
                                                     endPoint: CGPoint(x: rect.midX, y: rect.maxY)))
        bloom(in: context, at: CGPoint(x: rect.minX + rect.width * 0.11, y: rect.minY + 1),
              x: rect.width * 0.41, y: rect.height * 0.56,
              color: Color(red: 0.58, green: 0.83, blue: 1), strength: 0.22)
        bloom(in: context, at: CGPoint(x: rect.maxX - 7, y: rect.maxY - 5),
              x: rect.width * 0.23, y: rect.height * 0.65,
              color: Color(red: 0.43, green: 0.76, blue: 0.98), strength: 0.29)
        bloom(in: context, at: CGPoint(x: rect.minX + rect.width * 0.15, y: rect.maxY),
              x: rect.width * 0.27, y: rect.height * 0.5,
              color: Color(red: 0.67, green: 0.67, blue: 1), strength: 0.20)
    }

    private func drawGlow(in context: GraphicsContext, rect: CGRect) {
        let energy = min(1, energy.level * 1.46 + energy.peak * 0.13)
        let rise = rect.height * energy * 0.31
        let travel = sin(time * 2.7) * energy * 0.047
        for (index, color) in look.bands.enumerated() {
            let band = Double(index)
            let x = rect.minX + rect.width * (0.25 + 0.167 * band + travel)
            let y = rect.maxY + 6 - rise * (0.89 + 0.13 * sin(time * 4.1 + band * 1.6))
            bloom(in: context, at: CGPoint(x: x, y: y),
                  x: rect.width * (0.21 + 0.067 * energy), y: rect.height * (0.39 + 0.34 * energy),
                  color: color.color, strength: 0.31 + energy * 0.48)
        }

        bloom(in: context, at: CGPoint(x: rect.midX + rect.width * travel, y: rect.maxY + 1),
              x: rect.width * (0.31 + energy * 0.09), y: 2.1 + energy * 4,
              color: look.highlight.color, strength: 0.16 + energy * 0.51)
    }

    private func drawRim(in context: GraphicsContext, outline: Path, rect: CGRect, weight: Double, inner: Bool) {
        let rim = Gradient(stops: [
            .init(color: .white.opacity(inner ? 0.16 : 0.74), location: 0),
            .init(color: Color(red: 0.57, green: 0.79, blue: 1).opacity(inner ? 0.15 : 0.52), location: 0.18),
            .init(color: .white.opacity(inner ? 0.01 : 0.24), location: 0.44),
            .init(color: Color(red: 0.08, green: 0.11, blue: 0.29).opacity(inner ? 0.35 : 0.66), location: 0.68),
            .init(color: .white.opacity(inner ? 0.12 : 0.60), location: 0.90),
            .init(color: Color(red: 0.60, green: 0.83, blue: 1).opacity(inner ? 0.28 : 0.78), location: 1)
        ])
        context.stroke(outline, with: .linearGradient(rim,
                        startPoint: CGPoint(x: rect.minX + rect.width * 0.30, y: rect.minY),
                        endPoint: CGPoint(x: rect.minX + rect.width * 0.69, y: rect.maxY)),
                       lineWidth: weight)
    }

    private func bloom(in context: GraphicsContext, at center: CGPoint, x: CGFloat, y: CGFloat,
                       color: Color, strength: Double) {
        var glow = context
        glow.translateBy(x: center.x, y: center.y)
        glow.scaleBy(x: max(x, 1), y: max(y, 1))
        let gradient = Gradient(stops: [
            .init(color: color.opacity(strength), location: 0),
            .init(color: color.opacity(strength * 0.58), location: 0.39),
            .init(color: color.opacity(strength * 0.17), location: 0.70),
            .init(color: color.opacity(0), location: 1)
        ])
        let bounds = CGRect(x: -1, y: -1, width: 2, height: 2)
        glow.fill(Path(ellipseIn: bounds), with: .radialGradient(gradient, center: .zero, startRadius: 0, endRadius: 1))
    }
}
