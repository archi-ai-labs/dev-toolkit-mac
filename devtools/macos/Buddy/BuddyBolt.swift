import AppKit

/// Red lightning from the finger of an angry character to the pointer. A drawing only: nothing is clicked, moved or blocked.
enum Bolt {
    /// Seconds from the anger to the strike (the eyes turn red first), and how long it lasts.
    static let after = 0.35, length = 1.05
    /// How far the arm is up and pointing, `t` seconds after the anger began (0...1), and when it is all over.
    static let over = after + length + 0.3
    static func aim(_ t: Double) -> Double {
        let a = min(1, max(0, min(t / 0.3, (over - t) / 0.35)))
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
    /// How bright it is `t` seconds into the strike: up at once, two swells, then it fades. It does not flicker.
    static func light(_ t: Double) -> Double {
        guard t > 0, t < length else { return 0 }
        return min(1, t / 0.07) * min(1, (length - t) / 0.35) * (0.95 + 0.05 * cos(t / length * 4 * .pi))
    }
    /// Whether it strikes at all: only a pointer on the same screen, not too close and not too far.
    static func hits(from finger: CGPoint, to pointer: CGPoint, screen: CGRect) -> Bool {
        let d = hypot(pointer.x - finger.x, pointer.y - finger.y)
        return screen.insetBy(dx: -1, dy: -1).contains(pointer) && d > 24 && d < reach
    }
}

/// One strike, in a window of its own over the screen, which lets every click through. It closes itself.
final class BoltStrike {
    let panel = BuddyPanel()
    private let screen: CGRect, finger: () -> CGPoint, pointer: () -> CGPoint, began: Double
    private var timer: Timer?
    private let layers: [CAShapeLayer]
    private static let looks: [(Int, CGFloat, CGFloat)] = [(0xFF1E2D, 0.22, 26), (0xF00F1E, 1, 11), (0xFF9A8C, 1, 3), (0xF5101F, 1, 2.6)]   // the glow, the bolt, its core, and the sparks
    private(set) var done = false

    init(over window: NSWindow, screen: CGRect, now: Double, zoom: CGFloat = 1, finger: @escaping () -> CGPoint, pointer: @escaping () -> CGPoint) {
        self.screen = screen; self.finger = finger; self.pointer = pointer; began = now
        layers = Self.looks.map { hex, alpha, width in
            let l = CAShapeLayer(); l.fillColor = nil; l.strokeColor = BuddyPen.rgb(hex, alpha); l.lineWidth = width * max(0.6, min(1, zoom)); l.lineJoin = .miter; l.lineCap = .round
            l.contentsScale = window.backingScaleFactor; return l
        }
        let view = NSView(frame: CGRect(origin: .zero, size: screen.size)); view.wantsLayer = true
        panel.contentView = view; panel.ignoresMouseEvents = true; panel.setAccessibilityElement(false); panel.setFrame(screen, display: false)
        layers.forEach { view.layer?.addSublayer($0) }
        call(over: window.frame, zoom, window.backingScaleFactor, in: view)
        draw(now)
        panel.order(.above, relativeTo: window.windowNumber)
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.draw(ProcessInfo.processInfo.systemUptime) }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    deinit { timer?.invalidate(); panel.orderOut(nil) }

    func draw(_ now: Double) {
        let t = now - began, to = pointer(), from = finger()
        guard t < Bolt.length, Bolt.hits(from: from, to: to, screen: screen) else { return close() }
        let here = { (p: CGPoint) in CGPoint(x: p.x - self.screen.minX, y: p.y - self.screen.minY) }
        let shape = UInt64(max(0, t) * Bolt.shapes) + 1, main = CGMutablePath(), sparks = CGMutablePath(), end = here(to)
        // One thick bolt.
        main.addLines(between: Bolt.line(from: here(from), to: end, seed: shape &* 31))
        // Sparks where it hits, round the tip of the pointer.
        for k in 0..<6 {
            let a = CGFloat(k) / 6 * 2 * .pi + CGFloat(shape) * 0.7, r = 14 + CGFloat((Int(shape) * 7 + k * 5) % 11)
            sparks.move(to: CGPoint(x: end.x + cos(a) * 9, y: end.y + sin(a) * 9)); sparks.addLine(to: CGPoint(x: end.x + cos(a) * r, y: end.y + sin(a) * r))
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, l) in layers.enumerated() { l.path = i == 3 ? sparks : main; l.opacity = Float(Bolt.light(max(t, 0.001))) }
        CATransaction.commit()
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
        word.position = CGPoint(x: min(screen.width - box.width / 2 - 4, max(box.width / 2 + 4, f.midX - screen.minX)), y: min(screen.height - box.height / 2 - 4, f.maxY - screen.minY + box.height * 0.2))
        word.transform = CATransform3DMakeRotation(0.09, 0, 0, 1)
        view.layer?.addSublayer(word)
        let jump = CAKeyframeAnimation(keyPath: "transform.scale"); jump.values = [0.3, 1.25, 0.95, 1]; jump.keyTimes = [0, 0.45, 0.75, 1]; jump.duration = 0.28
        let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [1, 1, 0]; fade.keyTimes = [0, 0.72, 1]; fade.duration = Bolt.length; fade.fillMode = .forwards; fade.isRemovedOnCompletion = false
        word.add(jump, forKey: "jump"); word.add(fade, forKey: "fade")
    }

    func close() { guard !done else { return }; done = true; timer?.invalidate(); timer = nil; panel.orderOut(nil); panel.close() }
}
