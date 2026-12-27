import CoreGraphics
import Foundation

/// The animals as flat pictures: plain colours and one dark line. All are drawn once, when an animal comes on; after that only
/// the picture is changed. Points, y down, the middle of the picture at 0,0, looking to the right.
enum CreatureArt {
    static let side: CGFloat = 76

    struct Key: Hashable { var pose: Creature.Pose, frame: Int, blinks: Bool }
    static func all(_ kind: Creature.Kind, scale: CGFloat) -> [Key: CGImage] {
        var out: [Key: CGImage] = [:]
        for pose in Creature.Pose.allCases { for i in 0..<pose.frames { for b in pose == .rest ? [false, true] : [false] {
            out[Key(pose: pose, frame: i, blinks: b)] = picture(kind, pose, i, blinks: b, scale: scale)
        } } }
        return out
    }

    static func picture(_ kind: Creature.Kind, _ pose: Creature.Pose, _ frame: Int, blinks: Bool = false, scale: CGFloat) -> CGImage? {
        draw(scale) { pen in
            let turn = CGFloat(frame) / CGFloat(pose.frames) * 2 * .pi
            if kind == .cat { cat(pen, pose, turn, blinks) } else { octopus(pen, pose, turn, blinks) }
            if pose == .sleep { snore(pen, frame) }
        }
    }
    /// What a click leaves for a moment: drops of ink, or the print of a paw.
    static func mark(_ kind: Creature.Kind, scale: CGFloat) -> CGImage? {
        draw(scale) { pen in
            if kind == .octopus {
                for i in 0..<8 { let a = CGFloat(i) / 8 * 2 * .pi + 0.3, r: CGFloat = i % 2 == 0 ? 2.6 : 1.8, far: CGFloat = i % 2 == 0 ? 17 : 21
                    group(pen, 0xFFFFFF, 1.4, [(BuddyPen.oval(cos(a) * far, sin(a) * far, r, r), 0x7A3FC4)]) }
            } else {
                var pads = [(BuddyPen.oval(0, 4, 6, 4.8), 0xD9712A)]
                for (x, y) in [(-7.6, -1.6), (-2.8, -5.6), (2.8, -5.6), (7.6, -1.6)] as [(CGFloat, CGFloat)] { pads.append((BuddyPen.oval(x, y, 2.1, 2.7), 0xD9712A)) }
                group(pen, 0xFFFFFF, 1.6, pads)
            }
        }
    }

    // MARK: Tools

    private static func draw(_ scale: CGFloat, _ work: (BuddyPen) -> Void) -> CGImage? {
        let n = Int(side * scale)
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: CGFloat(n) / 2, y: CGFloat(n) / 2); c.scaleBy(x: scale, y: -scale)
        c.setLineJoin(.round); c.setLineCap(.round)
        work(BuddyPen(c: c))
        return c.makeImage()
    }
    private static func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    /// Shapes that belong together: one line around all of them, none between them.
    private static func group(_ pen: BuddyPen, _ line: Int, _ width: CGFloat, _ shapes: [(CGPath, Int)]) {
        pen.c.setStrokeColor(BuddyPen.rgb(line)); pen.c.setLineWidth(width * 2)
        for s in shapes { pen.c.addPath(s.0); pen.c.strokePath() }
        for s in shapes { pen.fill(s.0, BuddyPen.rgb(s.1)) }
    }
    private static func limb(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ from: CGFloat, _ to: CGFloat) -> CGPath { BuddyPen.stroke(a, b, c, d, (from, (from + to) / 2, to)) }
    private static func shut(_ pen: BuddyPen, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ ink: Int, up: Bool = false) {
        pen.line(at(x - r, y), at(x, y + (up ? -r * 1.5 : r * 1.3)), at(x + r, y), 1.5, BuddyPen.rgb(ink), ends: 0.8)
    }
    private static func snore(_ pen: BuddyPen, _ frame: Int) {
        for (x, y, s) in frame == 0 ? [(17.0, -7.0, 2.4)] : [(17.0, -7.0, 2.4), (24.0, -17.0, 3.4)] as [(CGFloat, CGFloat, CGFloat)] {
            for (ink, w) in [(0xFFFFFF, 3.6), (0x5B5470, 1.6)] as [(Int, CGFloat)] {
                pen.c.setStrokeColor(BuddyPen.rgb(ink)); pen.c.setLineWidth(w)
                pen.c.addLines(between: [at(x - s, y - s), at(x + s, y - s), at(x - s, y + s), at(x + s, y + s)]); pen.c.strokePath()
            }
        }
    }

    // MARK: Cat

    private static let coat = 0xF39A45, stripe = 0xC9631F, cream = 0xFFF1DC, catLine = 0x4A2410, pink = 0xF29A9A

    private static func catHead(_ pen: BuddyPen, _ x: CGFloat, _ y: CGFloat, eyes: Eyes) {
        func ear(_ s: CGFloat, _ k: CGFloat) -> CGPath {
            let p = CGMutablePath()
            p.move(to: at(x + s * (7.5 - 4.6 * k), y - 6.5)); p.addLine(to: at(x + s * (7.8 + 1.6 * k), y - 9 - 8.5 * k)); p.addLine(to: at(x + s * (7.8 + 4 * k), y - 3)); p.closeSubpath()
            return p
        }
        group(pen, catLine, 1.5, [(ear(-1, 1), coat), (ear(1, 1), coat), (BuddyPen.oval(x, y, 13, 10.6), coat)])
        for s: CGFloat in [-1, 1] { pen.fill(ear(s, 0.5), BuddyPen.rgb(pink)) }
        for (dx, h) in [(-3.6, 3.2), (0.6, 4.6), (4.8, 3.2)] as [(CGFloat, CGFloat)] { pen.line(at(x + dx, y - 9.6), at(x + dx, y - 9 + h / 2), at(x + dx * 0.9, y - 9.2 + h), 1.9, BuddyPen.rgb(stripe), ends: 0.6) }
        pen.fill(BuddyPen.oval(x + 2.5, y + 4.8, 5.6, 3.8), BuddyPen.rgb(cream))
        for dx: CGFloat in [-3.4, 8] {
            if eyes == .open { pen.fill(BuddyPen.oval(x + dx, y - 0.4, 1.9, 2.5), BuddyPen.rgb(catLine)); pen.fill(BuddyPen.oval(x + dx + 0.6, y - 1.4, 0.75, 0.75), BuddyPen.rgb(0xFFFFFF)) }
            else { shut(pen, x + dx, y, 2, catLine, up: eyes == .glad) }
        }
        pen.fill(BuddyPen.oval(x + 2.5, y + 2.9, 1.6, 1.1), BuddyPen.rgb(0xE0606E))
        for dx: CGFloat in [1, 4] { pen.line(at(x + dx - 1.5, y + 4.8), at(x + dx, y + 6.4), at(x + dx + 1.5, y + 4.8), 0.9, BuddyPen.rgb(catLine), ends: 0.8) }
    }
    private enum Eyes { case open, shut, glad }

    private static func cat(_ pen: BuddyPen, _ pose: Creature.Pose, _ turn: CGFloat, _ blinks: Bool) {
        let sway = sin(turn)
        switch pose {
        case .go, .wait:
            // A gallop from the side: the legs of each pair swing together, the body bobs once a turn.
            let up = cos(turn) * 1.8, swing = sin(turn) * 9
            func leg(_ x: CGFloat, _ s: CGFloat, _ lift: CGFloat) -> CGPath { limb(at(x, 8 - up), at(x, 13 - up), at(x + s * 0.7, 16 - lift), at(x + s, 21 - lift), 6.4, 5) }
            let lift = max(0, cos(turn)) * 4
            group(pen, catLine, 1.5, [(leg(-9, -swing + 4, lift), stripe), (leg(7, swing - 4, lift), stripe)])
            group(pen, catLine, 1.5, [(limb(at(-14, 4 - up), at(-22, 5 - up), at(-26, -2 + sway * 3), at(-32, -7 + sway * 5), 5.4, 4.2), coat),
                                 (leg(-12, -swing, lift), coat), (leg(10, swing, lift), coat), (BuddyPen.box(-18, -4 - up, 33, 16, 8), coat)])
            for x: CGFloat in [-10, -4, 2] { pen.line(at(x, -4 - up), at(x + 0.6, 0 - up), at(x, 4 - up), 2.4, BuddyPen.rgb(stripe), ends: 0.5) }
            catHead(pen, 15, -7 - up * 0.6, eyes: .open)
        case .sleep:
            let b = sway == 0 && turn == 0 ? CGFloat(0) : 0.8
            group(pen, catLine, 1.5, [(BuddyPen.oval(-3, 13 - b / 2, 19, 10.5 + b / 2), coat)])
            for x: CGFloat in [-13, -7, -1] { pen.line(at(x, 4.6 - b), at(x - 0.6, 7.6 - b), at(x, 10.6), 2.4, BuddyPen.rgb(stripe), ends: 0.5) }
            catHead(pen, 7, 11, eyes: .shut)
            group(pen, catLine, 1.5, [(limb(at(-19, 15), at(-19, 25), at(-8, 25), at(2, 23), 5.6, 4.6), coat)])
        case .rest, .pat:
            group(pen, catLine, 1.5, [(limb(at(-9, 20), at(-21, 24), at(-28 + sway * 2, 13), at(-20 + sway * 4, 5), 5.6, 4.4), coat)])
            group(pen, catLine, 1.5, [(BuddyPen.oval(-1, 11, 11.5, 13), coat), (BuddyPen.oval(-6, 17.5, 8.5, 6.6), coat)])
            for y: CGFloat in [8, 13] { pen.line(at(-12, y), at(-9.4, y + 0.8), at(-6.4, y + 0.4), 2.2, BuddyPen.rgb(stripe), ends: 0.5) }
            pen.fill(BuddyPen.oval(5, 10, 4.6, 7), BuddyPen.rgb(cream))
            let far = limb(at(3, 13), at(3, 17), at(3, 19), at(3.4, 21.6), 5, 5.2)
            group(pen, catLine, 1.2, pose == .pat ? [(far, cream)] : [(far, cream), (limb(at(8.6, 13), at(8.8, 17), at(8.8, 19), at(9.4, 21.6), 5, 5.2), cream)])
            catHead(pen, 2, -8, eyes: pose == .pat ? .glad : blinks ? .shut : .open)
            if pose == .pat { group(pen, catLine, 1.3, [(limb(at(9, 12), at(17, 13), at(22, 5), at(23, -7), 6, 6.6), coat), (BuddyPen.oval(23, -8.5, 4, 4), cream)]) }
        }
    }

    // MARK: Octopus

    private static let skin = 0xA06BE0, dark = 0x7F48C6, pale = 0xE2C6FF, inkLine = 0x2C1550

    private static func octopus(_ pen: BuddyPen, _ pose: Creature.Pose, _ turn: CGFloat, _ blinks: Bool) {
        let sway = sin(turn), c = pen.c
        c.saveGState(); defer { c.restoreGState() }
        // Swims leaning forward; its arms open and close behind it.
        if pose == .go { c.rotate(by: 0.42) }
        let open: CGFloat = pose == .go ? 0.55 + 0.35 * cos(turn) : pose == .sleep ? 1.25 : 1
        let low: CGFloat = pose == .sleep ? 7 - max(0, cos(turn)) : pose == .wait ? 3 : sway * 0.6
        var back: [(CGPath, Int)] = [], front: [(CGPath, Int)] = []
        for i in 0..<6 {
            let s: CGFloat = i < 3 ? -1 : 1, k = CGFloat(i < 3 ? 2 - i : i - 3), wave = sin(turn + CGFloat(i) * 1.1) * (pose == .sleep ? 0.3 : 1.6)
            let x = s * (3 + k * 4), foot = s * (5 + k * 8.5) * open, y: CGFloat = pose == .go ? 27 - k * 2 - (open - 0.5) * 6 : 22 - k * 2.4
            if pose == .pat && i == 5 { continue }
            let arm: CGPath = pose == .wait && k > 0   // arms up, to juggle
                ? limb(at(x, 8), at(s * (12 + k * 5), 14), at(s * (17 + k * 4), 4 + wave), at(s * (15 + k * 5), -6 + k * 9 + wave * 2), 6, 3.4)
                : limb(at(x, 6 + low * 0.5), at(x + s * k * 2, 14), at(foot - s * 2, y + 1 + wave), at(foot + s * 3, y - 2 + wave), 6.6, 3.2)
            if i % 2 == 0 { front.append((arm, skin)) } else { back.append((arm, dark)) }
        }
        group(pen, inkLine, 1.5, back); group(pen, inkLine, 1.5, front)
        if pose == .pat {
            group(pen, inkLine, 1.5, [(limb(at(9, 7), at(18, 13), at(24, 4), at(22, -8), 6.6, 4), skin)])
            for (x, y) in [(18.6, 5.8), (21.4, 1.6), (22, -3)] as [(CGFloat, CGFloat)] { pen.fill(BuddyPen.oval(x, y, 1, 1), BuddyPen.rgb(pale)) }
        }
        let flat: CGFloat = pose == .sleep ? 0.84 : pose == .pat ? 0.94 : 1
        let head = BuddyPen.oval(0, -8 * flat + low, 15.5, 15 * flat).union(BuddyPen.box(-12, -6 + low, 24, 16, 7.5))
        group(pen, inkLine, 1.5, [(head, skin)])
        for (x, y, r) in [(-8, -15, 2.2), (-3.4, -18.6, 1.4), (-11, -9.6, 1.3)] as [(CGFloat, CGFloat, CGFloat)] { pen.fill(BuddyPen.oval(x, y * flat + low, r, r), BuddyPen.rgb(pale)) }
        for (i, x) in ([-4.6, 6.8] as [CGFloat]).enumerated() {
            let y = -1.5 + low
            if pose == .sleep || blinks { shut(pen, x, y, 2.8, inkLine) } else if pose == .pat { shut(pen, x, y + 1, 2.8, inkLine, up: true) } else {
                pen.fill(BuddyPen.oval(x, y, 4.1, 4.5), BuddyPen.rgb(0xFFFFFF))
                pen.fill(BuddyPen.oval(x + 1, y - (pose == .wait ? 1.6 : 0.4), 2.3, 2.7), BuddyPen.rgb(inkLine)); pen.fill(BuddyPen.oval(x + 1.8, y - 1.8, 0.85, 0.85), BuddyPen.rgb(0xFFFFFF))
            }
            pen.fill(BuddyPen.oval(i == 0 ? -8.4 : 11, y + 5.4, 2, 1.3), BuddyPen.rgb(0xF59AC0))
        }
        pen.line(at(-0.6, 3.6 + low), at(1.2, 5.4 + low), at(3, 3.6 + low), 1.2, BuddyPen.rgb(inkLine), ends: 0.8)
        if pose == .wait {   // three balls go round over its head
            for i in 0..<3 {
                let a = turn / 3 + CGFloat(i) / 3 * 2 * .pi
                group(pen, inkLine, 1.2, [(BuddyPen.oval(cos(a) * 19, -19 + sin(a) * 10, 3, 3), 0xFFC24B)])
            }
        }
    }
}
