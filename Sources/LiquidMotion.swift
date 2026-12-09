import SwiftUI

@MainActor
final class LiquidPresentation: ObservableObject {
    static let scale: CGFloat = 0.75
    static let size = CGSize(width: 384, height: 166)
    static let panelSize = CGSize(width: size.width * scale, height: size.height * scale)
    static let restingCenter = CGPoint(x: 192, y: 62)
    static let capsuleRect = CGRect(x: restingCenter.x - 158, y: restingCenter.y - 33.5, width: 316, height: 67)
    static let returnDuration = 0.40

    private let canvasWidth: CGFloat
    private let expandsOnOpen: Bool
    @Published private(set) var anchorX: CGFloat = 300
    @Published private(set) var presentedAt = Date.distantPast
    @Published private(set) var returnAt: Date?
    @Published private var morph = Morph()
    private var returnProgress: Double = 0.72
    private var returnExpansion: Double = 0
    private var returnTarget: Double = 0
    private var returnSqueeze: Double = 0

    init(canvasWidth: CGFloat? = nil, expandsOnOpen: Bool = false) {
        self.canvasWidth = canvasWidth ?? Self.size.width
        self.expandsOnOpen = expandsOnOpen
    }

    private struct Morph {
        var from: Double = 0
        var to: Double = 0
        var startedAt = Date.distantPast

        func value(at time: Date) -> Double {
            let elapsed = max(0, time.timeIntervalSince(startedAt))
            if from == to { return to }
            if to == 0 { return lerp(from, to, interval(elapsed, from: 0, to: 0.39)) }

            let t = max(0, elapsed - 0.045)
            let spring = 1 - exp(-13 * t) * (cos(17 * t) + 13.0 / 17 * sin(17 * t))
            return lerp(from, to, spring)
        }
    }

    private var readyCenter: CGPoint {
        CGPoint(x: min(max(anchorX, 46), canvasWidth - 46), y: Self.restingCenter.y)
    }

    func open(at anchor: CGFloat) {
        anchorX = anchor
        presentedAt = .now
        returnAt = nil
        morph = expandsOnOpen ? Morph(to: 1, startedAt: presentedAt.addingTimeInterval(0.23)) : Morph()
    }

    func moveAnchor(to anchor: CGFloat) {
        anchorX = anchor
    }

    func setExpanded(_ expanded: Bool, delay: TimeInterval = 0) {
        let target = expanded ? 1.0 : 0.0
        guard morph.to != target else { return }
        let now = Date.now
        morph = Morph(from: morph.value(at: now), to: target, startedAt: now.addingTimeInterval(delay))
    }

    func close() {
        let now = Date.now
        returnProgress = min(0.72, max(0, now.timeIntervalSince(presentedAt)))
        returnExpansion = morph.value(at: now)
        returnTarget = morph.to
        returnSqueeze = squeeze(at: now)
        returnAt = now
    }

    func frame(at time: Date, reduced: Bool, destination: CGRect? = nil) -> LiquidFrame {
        let stretchesInPlace = destination == nil
        let destination = destination ?? Self.capsuleRect
        let elapsed = max(0, time.timeIntervalSince(presentedAt))
        if reduced {
            let alpha = returnAt.map {
                eased($0.timeIntervalSince(presentedAt) / 0.14) * (1 - eased(time.timeIntervalSince($0) / 0.14))
            }
                ?? eased(elapsed / 0.14)
            let expanded = returnAt == nil ? morph.to : returnTarget
            let width = expanded == 0 ? 62 : destination.width
            let center = stretchesInPlace ? anchoredCenter(for: width, at: readyCenter)
                : CGPoint(x: destination.midX, y: destination.midY)
            return LiquidFrame(center: expanded == 0 ? readyCenter : center, width: width,
                               height: expanded == 0 ? 62 : destination.height,
                               alpha: alpha, neck: 0, content: 1, angle: 0, expansion: expanded)
        }

        if let returnAt {
            let t = min(1, max(0, time.timeIntervalSince(returnAt) / Self.returnDuration))
            let retract = 1 - interval(t, from: 0, to: 0.57)
            var state = falling(at: returnProgress * (1 - eased(t)), expansion: returnExpansion * retract,
                                squeeze: returnSqueeze * retract,
                                destination: destination, stretchesInPlace: stretchesInPlace)
            state.alpha *= 1 - interval(t, from: 0.79, to: 1)
            return state
        }

        return falling(at: elapsed, expansion: morph.value(at: time), squeeze: squeeze(at: time),
                       destination: destination, stretchesInPlace: stretchesInPlace)
    }

    private func squeeze(at date: Date) -> Double {
        let press = max(0, date.timeIntervalSince(morph.startedAt))
        return morph.to == 1 ? sin(.pi * min(1, press / 0.14)) : 0
    }

    private func falling(at t: Double, expansion: Double, squeeze: Double, destination: CGRect,
                         stretchesInPlace: Bool) -> LiquidFrame {
        let center = CGPoint(x: destination.midX, y: destination.midY)
        let fall = pow(min(t / 0.245, 1), 1.65)
        let grow = interval(t, from: 0.08, to: 0.30)
        let bounce = interval(t, from: 0.18, to: 0.26) * (1 - interval(t, from: 0.26, to: 0.41))
        let settle = max(0, t - 0.30)
        let rebound = exp(-18 * settle) * sin(31 * settle)
        let openX = lerp(anchorX, readyCenter.x, interval(t, from: 0.08, to: 0.30))
        let openY = lerp(-5, readyCenter.y, fall) + 7 * bounce - 2 * rebound
        let spread = interval(expansion, from: 0, to: 1)
        let smallWidth = lerp(21, 62, grow) + 8 * bounce + 5 * rebound
        let smallHeight = lerp(21, 62, grow) + 16 * sin(.pi * min(t / 0.28, 1)) - 9 * bounce
        let width = max(14, lerp(smallWidth, destination.width, expansion) + 5 * squeeze)
        let openCenter = CGPoint(x: openX, y: openY)
        let position: CGPoint
        if stretchesInPlace {
            position = expansion > 0 ? anchoredCenter(for: width, at: openCenter) : openCenter
        } else {
            position = CGPoint(x: lerp(openX, center.x, spread), y: lerp(openY, center.y, spread))
        }
        return LiquidFrame(
            center: position,
            width: width,
            height: max(14, lerp(smallHeight, destination.height, spread) - 9 * squeeze),
            alpha: interval(t, from: 0.00, to: 0.07),
            neck: interval(t, from: 0.035, to: 0.12) * (1 - interval(t, from: 0.13, to: 0.23)),
            content: interval(t, from: 0.165, to: 0.34),
            angle: (anchorX >= center.x ? -1 : 1) * (1.7 * bounce + 2.8 * (expansion - spread)),
            expansion: expansion
        )
    }

    private func anchoredCenter(for width: CGFloat, at drop: CGPoint) -> CGPoint {
        let inset = min(canvasWidth / 2, width / 2 + 13)
        return CGPoint(x: min(max(drop.x, inset), canvasWidth - inset), y: drop.y)
    }
}

struct LiquidFrame {
    var center: CGPoint
    var width: CGFloat
    var height: CGFloat
    var alpha: Double
    var neck: Double
    var content: Double
    var angle: Double
    var expansion: Double

    var rect: CGRect {
        CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }

    func scaled(by factor: CGFloat) -> LiquidFrame {
        var result = self
        result.center = CGPoint(x: center.x * factor, y: center.y * factor)
        result.width *= factor
        result.height *= factor
        return result
    }
}

struct LiquidContour: Shape {
    let frame: LiquidFrame
    var pointer: CGPoint?
    var attraction: Double = 1
    var voice: Double = 0
    var time: Double = 0
    var cornerRadius: CGFloat?

    func path(in _: CGRect) -> Path {
        let rect = frame.rect
        let radius = min(min(rect.width, rect.height) / 2, cornerRadius ?? .infinity)
        if abs(frame.angle) < 0.001, voice < 0.001, pointer == nil || attraction < 0.001 {
            return RoundedRectangle(cornerRadius: radius, style: .circular).path(in: rect)
        }
        let halfRun = rect.width / 2 - radius
        let halfRise = rect.height / 2 - radius
        let angle = frame.angle * .pi / 180
        let cosine = cos(angle)
        let sine = sin(angle)
        var points: [CGPoint] = []
        points.reserveCapacity(112)

        func point(_ x: CGFloat, _ y: CGFloat, _ nx: CGFloat, _ ny: CGFloat) -> CGPoint {
            let wave = voice * (1.3 + 0.9 * sin(x / 34 - time * 8.5) + 0.4 * cos(x / 20 + time * 5))
            let sx = x + nx * wave
            let sy = y + ny * wave
            let wx = frame.center.x + sx * cosine - sy * sine
            let wy = frame.center.y + sx * sine + sy * cosine
            guard let pointer else { return CGPoint(x: wx, y: wy) }

            let dx = pointer.x - wx
            let dy = pointer.y - wy
            let normalX = nx * cosine - ny * sine
            let normalY = nx * sine + ny * cosine
            let affinity = exp(-(dx * dx + dy * dy) / 2350)
            let outward = max(0.12, min(1, 0.60 + (dx * normalX + dy * normalY) / 55))
            let bulge = 12 * attraction * affinity * outward
            return CGPoint(x: wx + normalX * bulge, y: wy + normalY * bulge)
        }

        func arc(_ center: CGPoint, start: CGFloat) {
            for index in 0...12 {
                let t = start + .pi / 2 * CGFloat(index) / 12
                points.append(point(center.x + radius * cos(t), center.y + radius * sin(t), cos(t), sin(t)))
            }
        }

        func edge(from start: CGPoint, to end: CGPoint, normal: CGPoint) {
            guard start != end else { return }
            for index in 1..<18 {
                let t = CGFloat(index) / 18
                points.append(point(lerp(start.x, end.x, t), lerp(start.y, end.y, t), normal.x, normal.y))
            }
        }

        arc(CGPoint(x: halfRun, y: -halfRise), start: -.pi / 2)
        edge(from: CGPoint(x: radius + halfRun, y: -halfRise),
             to: CGPoint(x: radius + halfRun, y: halfRise), normal: CGPoint(x: 1, y: 0))
        arc(CGPoint(x: halfRun, y: halfRise), start: 0)
        edge(from: CGPoint(x: halfRun, y: radius + halfRise),
             to: CGPoint(x: -halfRun, y: radius + halfRise), normal: CGPoint(x: 0, y: 1))
        arc(CGPoint(x: -halfRun, y: halfRise), start: .pi / 2)
        edge(from: CGPoint(x: -radius - halfRun, y: halfRise),
             to: CGPoint(x: -radius - halfRun, y: -halfRise), normal: CGPoint(x: -1, y: 0))
        arc(CGPoint(x: -halfRun, y: -halfRise), start: .pi)
        edge(from: CGPoint(x: -halfRun, y: -radius - halfRise),
             to: CGPoint(x: halfRun, y: -radius - halfRise), normal: CGPoint(x: 0, y: -1))

        var path = Path()
        path.move(to: midpoint(points[points.count - 1], points[0]))
        for index in points.indices {
            let current = points[index]
            let next = points[(index + 1) % points.count]
            path.addQuadCurve(to: midpoint(current, next), control: current)
        }
        path.closeSubpath()
        return path
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}

struct PointerMotion {
    var from: CGPoint?
    var target: CGPoint?
    var changedAt = Date.distantPast

    mutating func move(to point: CGPoint?) {
        let now = Date.now
        from = sample(now).point
        target = point
        changedAt = now
    }

    func sample(_ now: Date) -> (point: CGPoint?, strength: Double) {
        let t = 1 - exp(-max(0, now.timeIntervalSince(changedAt)) * 19)
        switch (from, target) {
        case let (.some(a), .some(b)):
            return (CGPoint(x: lerp(a.x, b.x, t), y: lerp(a.y, b.y, t)), 1)
        case (.none, .some(let b)):
            return (b, t)
        case (.some(let a), .none):
            return (a, 1 - t)
        default:
            return (nil, 0)
        }
    }
}

func lerp(_ first: Double, _ last: Double, _ progress: Double) -> Double {
    first + (last - first) * progress
}

func interval(_ value: Double, from start: Double, to end: Double) -> Double {
    eased((value - start) / (end - start))
}

private func eased(_ progress: Double) -> Double {
    let x = min(1, max(0, progress))
    return x * x * (3 - 2 * x)
}

struct LiquidFilament: View {
    let frame: LiquidFrame
    let anchorX: CGFloat
    var scale: CGFloat = 1

    var body: some View {
        let bottom = max(5 * scale, frame.rect.minY + 13 * scale)
        let neck = frame.neck
        let topWidth = 9 * scale * neck
        let bottomWidth = 12 * scale
        let pinch = 2 * scale
        let center = frame.center.x

        Path { path in
            path.move(to: CGPoint(x: anchorX - topWidth, y: 0))
            path.addCurve(to: CGPoint(x: center - bottomWidth, y: bottom),
                          control1: CGPoint(x: anchorX - scale, y: bottom * 0.38),
                          control2: CGPoint(x: center - pinch, y: bottom * 0.82))
            path.addQuadCurve(to: CGPoint(x: center + bottomWidth, y: bottom),
                              control: CGPoint(x: center, y: bottom + bottomWidth))
            path.addCurve(to: CGPoint(x: anchorX + topWidth, y: 0),
                          control1: CGPoint(x: center + pinch, y: bottom * 0.82),
                          control2: CGPoint(x: anchorX + scale, y: bottom * 0.38))
            path.closeSubpath()
        }
        .fill(.linearGradient(colors: [.white.opacity(0.40), .cyan.opacity(0.25), .white.opacity(0.2)],
                               startPoint: .top, endPoint: .bottom))
        .opacity(neck)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
