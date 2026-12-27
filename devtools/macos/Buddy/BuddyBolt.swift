import AppKit

/// Red lightning from the finger of an angry character to the pointer. A drawing only: nothing is clicked, moved or blocked.
enum Bolt {
    /// Seconds after the anger began: it lifts its arm, light gathers in its hand, it strikes; and how long the strike lasts.
    static let lifts = 0.95, charge = 1.25, after = 1.8, length = 1.2
    /// How far it has worked itself up (0...1): slowly, and it lets go as the arm goes up.
    static func rage(_ t: Double) -> Double {
        let a = min(1, max(0, t / 0.9)); return a * a * (3 - 2 * a) * (1 - aim(t))
    }
    /// How far the arm is up and pointing, `t` seconds after the anger began (0...1), and when it is all over.
    static let over = after + length + 0.3
    static func aim(_ t: Double) -> Double {
        let a = min(1, max(0, min((t - lifts) / 0.3, (over - t) / 0.35)))
        return a * a * a * (a * (6 * a - 15) + 10)
    }
    /// What it shouts.
    static let shout = "FOD!"
    /// It changes its shape this often, and is gone when the pointer is farther away than this.
    static let shapes = 14.0, reach = 1600.0

    /// The corners of a bolt: jagged in between, exact at both ends. The same `seed` gives the same bolt.
    static func line(from a: CGPoint, to b: CGPoint, seed: UInt64, spread: CGFloat = 0.16) -> [CGPoint] {
        var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
        func chance() -> CGFloat { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return CGFloat(state % 2001) / 1000 - 1 }
        var p = [a, b], swing = min(74, hypot(b.x - a.x, b.y - a.y) * spread)
        for _ in 0..<5 {
            var next = [p[0]]
            for (u, v) in zip(p, p.dropFirst()) {
                let dx = v.x - u.x, dy = v.y - u.y, d = max(1, hypot(dx, dy)), off = chance() * swing
                next += [CGPoint(x: (u.x + v.x) / 2 - dy / d * off, y: (u.y + v.y) / 2 + dx / d * off), v]
            }
            p = next; swing *= 0.6
        }
        return p
    }
    /// A bolt with a body, thinner towards its end: `wide` at the start and at the end.
    static func ribbon(_ p: [CGPoint], _ wide: (CGFloat, CGFloat), into path: CGMutablePath) {
        guard p.count > 1 else { return }
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in p.indices {
            let a = p[max(0, i - 1)], b = p[min(p.count - 1, i + 1)], d = max(0.001, hypot(b.x - a.x, b.y - a.y))
            let w = (wide.0 + (wide.1 - wide.0) * CGFloat(i) / CGFloat(p.count - 1)) / 2 * (i == 0 ? 0.3 : 1), n = CGPoint(x: -(b.y - a.y) / d * w, y: (b.x - a.x) / d * w)
            left.append(CGPoint(x: p[i].x + n.x, y: p[i].y + n.y)); right.append(CGPoint(x: p[i].x - n.x, y: p[i].y - n.y))
        }
        path.addLines(between: left + right.reversed()); path.closeSubpath()
    }
    /// The side bolts: each leaves the main one, forward and aside. Few, short and thin, so the main one stands out.
    static func forks(of main: [CGPoint], seed: UInt64) -> [[CGPoint]] {
        guard let a = main.first, let b = main.last else { return [] }
        let far = hypot(b.x - a.x, b.y - a.y), way = atan2(b.y - a.y, b.x - a.x)
        var all: [[CGPoint]] = []
        for (k, at) in [7, 15, 23].enumerated() where at < main.count {
            let n = seed &* 7 &+ UInt64(k), side: CGFloat = (k + Int(seed % 2)) % 2 == 0 ? 1 : -1, long = min(110, far * (0.08 + 0.02 * CGFloat(n % 4))), turn = way + side * (0.42 + 0.09 * CGFloat(n % 4))
            let tip = CGPoint(x: main[at].x + cos(turn) * long, y: main[at].y + sin(turn) * long)
            all.append(line(from: main[at], to: tip, seed: n &* 53, spread: 0.2))
        }
        return all
    }
    /// How bright it is `t` seconds into the strike: up at once, two swells, then it fades. It does not flicker.
    static func light(_ t: Double) -> Double {
        guard t > 0, t < length else { return 0 }
        return min(1, t / 0.07) * min(1, (length - t) / 0.35) * (0.95 + 0.05 * cos(t / length * 4 * .pi))
    }
    /// Whether it strikes at all: only a pointer on the same screen, not too close and not too far.
    static func hits(from finger: CGPoint, to pointer: CGPoint, screen: CGRect, near: CGFloat = 24) -> Bool {
        let d = hypot(pointer.x - finger.x, pointer.y - finger.y)
        return screen.insetBy(dx: -1, dy: -1).contains(pointer) && d > near && d < reach
    }
}

/// One strike, in a window of its own over the screen, which lets every click through. It closes itself.
final class BoltStrike {
    let panel = BuddyPanel()
    private let screen: CGRect, hand: () -> CGPoint, finger: () -> CGPoint, pointer: () -> CGPoint, began: Double
    private var timer: Timer?
    private let layers: [CAShapeLayer], blooms: [CAGradientLayer], body: CGRect, zoom: CGFloat, lead: Double, scale: CGFloat, near: CGFloat
    /// From the outside in: two glows, the red bolt, its hot inside and a white core. Colour, how solid, how wide.
    private static let looks: [(Int, CGFloat, CGFloat)] = [(0xFF1424, 0.13, 4.2), (0xFF1E2D, 0.3, 2.3), (0xF50A1A, 1, 1), (0xFF6450, 1, 0.58), (0xFFFFFF, 1, 0.27)]
    private var called = false
    private(set) var done = false

    /// `lead`: seconds in which light gathers in the hand before it strikes. `figure`: where the one who strikes is, if it does not fill
    /// the window (the companion beside the pointer).
    init(over window: NSWindow, figure: CGRect? = nil, screen: CGRect, now: Double, zoom: CGFloat = 1, lead: Double = 0, hand: (() -> CGPoint)? = nil, finger: @escaping () -> CGPoint, pointer: @escaping () -> CGPoint) {
        self.screen = screen; self.finger = finger; self.hand = hand ?? finger; self.pointer = pointer; self.lead = lead; began = now
        self.zoom = max(0.6, min(1, zoom)); near = figure == nil ? 24 : 6; body = (figure ?? window.frame).offsetBy(dx: -screen.minX, dy: -screen.minY); scale = window.backingScaleFactor
        layers = Self.looks.map { hex, alpha, _ in
            let l = CAShapeLayer(); l.strokeColor = nil; l.fillColor = BuddyPen.rgb(hex, alpha); l.contentsScale = window.backingScaleFactor; return l
        }
        // The light at the finger and where it hits.
        blooms = (0..<2).map { _ in
            let g = CAGradientLayer(); g.type = .radial; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1); g.locations = [0, 0.14, 0.4, 1]
            g.colors = [BuddyPen.rgb(0xFFFFFF), BuddyPen.rgb(0xFFC2B0, 0.95), BuddyPen.rgb(0xFF2030, 0.45), BuddyPen.rgb(0xFF2030, 0)]; g.opacity = 0; return g
        }
        let view = NSView(frame: CGRect(origin: .zero, size: screen.size)); view.wantsLayer = true
        panel.contentView = view; panel.ignoresMouseEvents = true; panel.setAccessibilityElement(false); panel.setFrame(screen, display: false)
        if figure != nil { panel.level = window.level }
        for l in Array(layers.prefix(2)) as [CALayer] + blooms + Array(layers.dropFirst(2)) { view.layer?.addSublayer(l) }
        draw(now)
        panel.order(.above, relativeTo: window.windowNumber)
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.draw(ProcessInfo.processInfo.systemUptime) }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    deinit { timer?.invalidate(); panel.orderOut(nil) }

    func draw(_ now: Double) {
        let t = now - began - lead, to = pointer(), from = finger()
        guard t < Bolt.length, Bolt.hits(from: from, to: to, screen: screen, near: near) else { return close() }
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        let here = { (p: CGPoint) in CGPoint(x: p.x - self.screen.minX, y: p.y - self.screen.minY) }
        let shape = UInt64(max(0, now - began) * Bolt.shapes) + 1
        if t < 0 { return gather(1 + t / max(lead, 0.01), in: here(hand()), to: here(from)) }
        if !called { called = true; call(over: body, zoom, scale, in: panel.contentView!) }
        // One thick bolt, widest at once, with side bolts that end in the air.
        let main = Bolt.line(from: here(from), to: here(to), seed: shape &* 31), forks = Bolt.forks(of: main, seed: shape), burst = 1 + 0.6 * CGFloat(exp(-t * 9))
        for (l, look) in zip(layers, Self.looks) {
            let path = CGMutablePath(), w = look.2 * zoom * burst
            Bolt.ribbon(main, (15 * w, 9 * w), into: path)
            for f in forks { Bolt.ribbon(f, (3.6 * w, 0.4 * w), into: path) }
            l.path = path; l.opacity = Float(Bolt.light(max(t, 0.001)))
        }
        for (g, (p, size)) in zip(blooms, [(here(from), CGFloat(74)), (here(to), 130)]) {
            let s = size * zoom * burst * (1 + 0.08 * CGFloat(sin(t * 23)))
            g.frame = CGRect(x: p.x - s / 2, y: p.y - s / 2, width: s, height: s); g.opacity = Float(Bolt.light(max(t, 0.001)))
        }
    }
    /// Before the strike: light gathers in its hand, and only there. It grows, throbs faster and faster, and runs to the fingertip at the end.
    private func gather(_ k: Double, in hand: CGPoint, to finger: CGPoint) {
        let go = CGFloat(max(0, (k - 0.8) / 0.2)), at = CGPoint(x: hand.x + (finger.x - hand.x) * go, y: hand.y + (finger.y - hand.y) * go)
        let s = (18 + 72 * CGFloat(k * k)) * zoom * (1 + 0.1 * CGFloat(sin(k * k * 30)))
        blooms[0].frame = CGRect(x: at.x - s / 2, y: at.y - s / 2, width: s, height: s); blooms[0].opacity = Float(min(1, k * 4))
    }

    /// The shout over its head: red with a white edge. It jumps out and fades with the lightning.
    private func call(over f: CGRect, _ zoom: CGFloat, _ scale: CGFloat, in view: NSView) {
        let size = max(17, 30 * zoom), base = NSFont.systemFont(ofSize: size, weight: .black), font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        func text(_ color: Int, edge: CGFloat) -> NSAttributedString {
            NSAttributedString(string: Bolt.shout, attributes: [.font: font, .kern: size * 0.04, .foregroundColor: NSColor(cgColor: BuddyPen.rgb(color))!, .strokeColor: NSColor(cgColor: BuddyPen.rgb(color))!, .strokeWidth: edge])
        }
        let red = text(0xE8101E, edge: 0), s = red.size(), box = CGRect(x: 0, y: 0, width: s.width + size * 0.6, height: s.height + size * 0.3)
        let word = CALayer(); word.bounds = box; word.name = "shout"
        for t in [text(0xFFFFFF, edge: -22), red] {
            let l = CATextLayer(); l.string = t; l.alignmentMode = .center; l.contentsScale = scale; l.frame = box.offsetBy(dx: 0, dy: -size * 0.15); word.addSublayer(l)
        }
        // Over its head, and inside the screen.
        word.position = CGPoint(x: min(screen.width - box.width / 2 - 4, max(box.width / 2 + 4, f.midX)), y: min(screen.height - box.height / 2 - 4, f.maxY + box.height * 0.2))
        word.transform = CATransform3DMakeRotation(0.09, 0, 0, 1)
        view.layer?.addSublayer(word)
        let jump = CAKeyframeAnimation(keyPath: "transform.scale"); jump.values = [0.3, 1.25, 0.95, 1]; jump.keyTimes = [0, 0.45, 0.75, 1]; jump.duration = 0.28
        let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [1, 1, 0]; fade.keyTimes = [0, 0.72, 1]; fade.duration = Bolt.length; fade.fillMode = .forwards; fade.isRemovedOnCompletion = false
        word.add(jump, forKey: "jump"); word.add(fade, forKey: "fade")
    }

    func close() { guard !done else { return }; done = true; timer?.invalidate(); timer = nil; panel.orderOut(nil); panel.close() }
}
