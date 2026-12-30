import AppKit
import QuartzCore

/// The bolt for a click: light gathers in the hand, a jagged bolt jumps to the pointer, changing its shape 22 times a second, sparks fly,
/// it fades. Red outside, orange, nearly white inside.
struct ArchiZap {
    /// Seconds it lasts, and when it jumps.
    static let long: Float = 0.62, jump: Float = 0.11, jag: Float = 22
    typealias P = CGPoint

    /// A few numbers that look like chance and are always the same: -1...1.
    static func noise(_ n: Double) -> CGFloat { let v = sin(n * 127.1 + 311.7) * 43758.5453; return CGFloat((v - v.rounded(.down)) * 2 - 1) }
    /// A jagged way from a to b: split in halves, each middle pushed aside, less and less.
    static func way(_ a: P, _ b: P, _ wide: CGFloat, _ seed: Double) -> [P] {
        var l = [a, b], wide = wide
        for d in 0..<4 {
            var m = [l[0]]
            for i in 1..<l.count {
                let p = l[i - 1], q = l[i], long = max(hypot(q.x - p.x, q.y - p.y), 0.01), o = noise(seed + Double(d) * 17 + Double(i) * 3.7) * wide
                m += [P(x: (p.x + q.x) / 2 - (q.y - p.y) / long * o, y: (p.y + q.y) / 2 + (q.x - p.x) / long * o), q]
            }
            l = m; wide *= 0.6
        }
        return l
    }
    /// Thick at its root, thin at its end.
    static func ribbon(_ l: [P], _ from: CGFloat, _ to: CGFloat, into path: CGMutablePath) {
        let n = l.count - 1; var one: [P] = [], two: [P] = []
        for (i, p) in l.enumerated() {
            let a = l[max(0, i - 1)], b = l[min(n, i + 1)], long = max(hypot(b.x - a.x, b.y - a.y), 0.01), w = (from + (to - from) * CGFloat(i) / CGFloat(n)) / 2, x = -(b.y - a.y) / long * w, y = (b.x - a.x) / long * w
            one.append(P(x: p.x + x, y: p.y + y)); two.append(P(x: p.x - x, y: p.y - y))
        }
        path.addLines(between: one + two.reversed()); path.closeSubpath()
    }

    /// What shows at one moment: shapes by colour, how much of each, and the two lights.
    var twin = CGMutablePath(), red = CGMutablePath(), orange = CGMutablePath(), white = CGMutablePath(), sparks = CGMutablePath(), ring = CGMutablePath()
    var main: [P] = [], light: Float = 0, spark: Float = 0, ringWidth: CGFloat = 0, hand: CGFloat = 0, end: CGFloat = 0, endLight: Float = 0

    init(_ t: Float, from a: P, to b: P, seed: Int) {
        let up = CGFloat(min(1, t / Self.jump)), on = CGFloat(t - Self.jump), fade = CGFloat(max(0, min(1, (Self.long - t) / 0.2))), beat = Int(t * Self.jag), s = Double(seed) * 31 + Double(beat) * 7.3
        let far = hypot(b.x - a.x, b.y - a.y), glow = up * fade * (0.85 + 0.15 * Self.noise(Double(beat)))
        hand = 15 * glow; light = Float(fade) * (beat % 5 == 3 ? 0.6 : 1)
        func dot(_ p: P, _ r: CGFloat, _ path: CGMutablePath) { path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
        dot(a, 3.6 * glow, orange); dot(a, 2.1 * glow, white)
        guard on >= 0 else {   // light drawn into the hand
            light = 1; spark = 1; for i in 0..<6 { let w = CGFloat(i) * 1.05 + CGFloat(seed), r = 15 * (1 - up) + 3; dot(P(x: a.x + cos(w) * r, y: a.y + sin(w) * r), 1.1, sparks) }
            return
        }
        let grow = min(1, on / 0.05), end = P(x: a.x + (b.x - a.x) * grow, y: a.y + (b.y - a.y) * grow)
        main = Self.way(a, end, far * 0.2, s); Self.ribbon(Self.way(a, end, far * 0.34, s + 50), 1.3, 0.5, into: twin)
        for (i, k) in [(4, 1), (7, -1), (11, 1)] as [(Int, CGFloat)] {
            let p = main[i], w = atan2(b.y - a.y, b.x - a.x) + k * (0.65 + 0.3 * Self.noise(s + Double(i))), l = far * (0.3 + 0.12 * Self.noise(s + Double(i) * 2)), arm = Self.way(p, P(x: p.x + cos(w) * l, y: p.y + sin(w) * l), l * 0.2, s + Double(i) * 5)
            Self.ribbon(arm, 2.2, 0.1, into: red); Self.ribbon(arm, 1, 0.1, into: orange)
        }
        Self.ribbon(main, 4.6, 2.6, into: red); Self.ribbon(main, 2.9, 1.6, into: orange); Self.ribbon(main, 1.6, 0.9, into: white)
        guard grow == 1 else { return }
        let u = min(1, (on - 0.05) / CGFloat(Self.long - Self.jump - 0.05)), pop = exp(-u * 5), e = 1 - pow(1 - u, 3), r = 3 + 9 * e
        self.end = 10 + 16 * pop; endLight = Float(0.8 * fade); dot(b, r, ring); ringWidth = 0.3 + 2.2 * (1 - u); spark = Float(min(1, 1.6 * (1 - u)))
        for i in 0..<14 {   // sparks fly off and fall
            let w = CGFloat(i) * 0.449 + Self.noise(Double(seed + i)) * 0.3, v = 13 + 13 * abs(Self.noise(Double(seed + i * 3)))
            func at(_ q: CGFloat) -> P { P(x: b.x + cos(w) * v * q, y: b.y + sin(w) * v * q + 4 * q * q) }
            Self.ribbon([at(e), at(max(0, e - 0.28))], 2.6 * (1 - u * 0.5), 0.3, into: sparks)
        }
        let w = 9 * pop + 2.5 * fade
        white.addLines(between: (0..<16).map { i in let r = i % 2 == 1 ? w * 0.38 : w * (i % 4 == 2 ? 0.7 : 1.15), q = CGFloat(i) * .pi / 8 + CGFloat(seed); return P(x: b.x + cos(q) * r, y: b.y + sin(q) * r) }); white.closeSubpath()
    }
}

/// Shows it: shapes the window server draws, nothing kept while there is no bolt. Points of the screen, y down.
@MainActor final class ArchiZapLayer {
    let layer = CALayer()
    private let twin = CAShapeLayer(), red = CAShapeLayer(), orange = CAShapeLayer(), white = CAShapeLayer(), sparks = CAShapeLayer(), ring = CAShapeLayer(), lights = [CAGradientLayer(), CAGradientLayer()]
    private var beat = -1

    init(size: CGSize, scale: CGFloat) {
        layer.frame = CGRect(origin: .zero, size: size); layer.isGeometryFlipped = true; layer.isHidden = true
        for l in lights { l.type = .radial; l.startPoint = CGPoint(x: 0.5, y: 0.5); l.endPoint = CGPoint(x: 1, y: 1); l.locations = [0, 0.35, 1]; l.colors = [0.8, 0.36, 0].map { BuddyPen.rgb(0xFF281E, $0) }; layer.addSublayer(l) }
        for (l, hex) in [(ring, 0xFF4A34), (twin, 0xFF5A46), (red, 0xF0162A), (orange, 0xFF8A5C), (sparks, 0xFF6A38), (white, 0xFFFAF0)] { l.fillColor = BuddyPen.rgb(hex); l.contentsScale = scale; layer.addSublayer(l) }
        ring.fillColor = nil; ring.strokeColor = BuddyPen.rgb(0xFF4A34)
        red.shadowColor = BuddyPen.rgb(0xFF1E14); red.shadowOpacity = 0.9; red.shadowRadius = 4.5; red.shadowOffset = .zero
    }
    func hide() { if !layer.isHidden { layer.isHidden = true } }
    func show(_ t: Float, from a: CGPoint, to b: CGPoint, seed: Int) {
        let z = ArchiZap(t, from: a, to: b, seed: seed)
        layer.isHidden = false
        twin.path = z.twin; red.path = z.red; orange.path = z.orange; white.path = z.white; sparks.path = z.sparks; ring.path = z.ring
        for l in [twin, red, orange, white] { l.opacity = z.light }; sparks.opacity = z.spark; ring.opacity = z.spark * z.spark; ring.lineWidth = z.ringWidth
        for (l, (p, r, o)) in zip(lights, [(a, z.hand, Float(1)), (b, z.end, z.endLight)]) { l.frame = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r); l.opacity = r > 0 ? o : 0 }
    }
}
