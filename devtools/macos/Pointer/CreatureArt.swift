import CoreGraphics
import Foundation

/// The cat as flat stickers: one black shape, a white edge, orange rings for eyes. Each picture is drawn once, when it is first
/// needed; after that it is only shown or moved. Points, y down, the middle of the picture at 0,0.
enum CreatureArt {
    static let side: CGFloat = 100
    static let black = 0x121114, white = 0xFFFFFF, orange = 0xF5A03C, pink = 0xF0567A, grey = 0x55525C

    struct Key: Hashable { var pose: Creature.Pose, frame: Int, right: Bool }

    static func picture(_ key: Key, scale: CGFloat) -> CGImage? {
        draw(scale) { pen in
            pen.c.saveGState()
            if !key.right { pen.c.scaleBy(x: -1, y: 1) }   // all shapes are drawn looking to the right
            cat(pen, key.pose, key.frame)
            pen.c.restoreGState()
            if key.pose == .meow { bubble(pen, key.right ? 7 : -7) }   // letters are never mirrored
            if key.pose == .sleep { snore(pen, key.right ? 27 : -27) }
        }
    }
    /// What a click leaves for a moment: the print of a paw.
    static func mark(scale: CGFloat) -> CGImage? {
        draw(scale) { pen in
            var pads = [oval(0, 4, 6, 4.8)]
            for (x, y) in [(-7.6, -1.6), (-2.8, -5.6), (2.8, -5.6), (7.6, -1.6)] as [(CGFloat, CGFloat)] { pads.append(oval(x, y, 2.1, 2.7)) }
            sticker(pen, pads, edge: 1.8)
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
    private static func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ turn: CGFloat = 0) -> CGPath { BuddyPen.oval(x, y, rx, ry, turn: turn) }
    /// A tail that gets thin towards its tip, or an arm that does not: round spots close together along a bent line.
    private static func limb(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ from: CGFloat, _ to: CGFloat) -> CGPath {
        let path = CGMutablePath(), n = 40
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n), u = 1 - t, r = (from + (to - from) * t) / 2
            path.addPath(oval(u * u * u * a.x + 3 * u * u * t * b.x + 3 * u * t * t * c.x + t * t * t * d.x, u * u * u * a.y + 3 * u * u * t * b.y + 3 * u * t * t * c.y + t * t * t * d.y, r, r))
        }
        return path
    }
    /// One black shape with a white edge round all of it.
    private static func sticker(_ pen: BuddyPen, _ shapes: [CGPath], edge: CGFloat = 2) {
        for (ink, w) in [(white, edge * 2 + 1), (black, 1)] as [(Int, CGFloat)] {   // the second rounds the corners
            pen.c.setStrokeColor(BuddyPen.rgb(ink)); pen.c.setLineWidth(w)
            for s in shapes { pen.c.addPath(s); pen.c.strokePath() }
        }
        for s in shapes { pen.fill(s, BuddyPen.rgb(black)) }
    }
    private static func stroke(_ pen: BuddyPen, _ ink: Int, _ w: CGFloat, _ points: [CGPoint]) { pen.c.setStrokeColor(BuddyPen.rgb(ink)); pen.c.setLineWidth(w); pen.c.addLines(between: points); pen.c.strokePath() }
    private static func arc(_ pen: BuddyPen, _ ink: Int, _ w: CGFloat, _ m: CGPoint, _ r: CGFloat, _ from: CGFloat, _ to: CGFloat) {
        pen.c.setStrokeColor(BuddyPen.rgb(ink)); pen.c.setLineWidth(w)
        pen.c.addArc(center: m, radius: r, startAngle: from, endAngle: to, clockwise: false); pen.c.strokePath()
    }

    private enum Eyes { case open, glad, shut, turning(CGFloat) }
    private static func eyes(_ pen: BuddyPen, _ kind: Eyes, _ m: CGPoint, _ r: CGFloat, narrow: CGFloat = 1) {
        pen.c.saveGState(); pen.c.translateBy(x: m.x, y: m.y); pen.c.scaleBy(x: narrow, y: 1)
        switch kind {
        case .open: arc(pen, orange, 1.6, .zero, r, 0, 2 * .pi)
        case .glad: arc(pen, orange, 1.7, at(0, 1.4), r, 1.05 * .pi, 1.95 * .pi)
        case .shut: arc(pen, orange, 1.7, at(0, -1), r, 0.05 * .pi, 0.95 * .pi)
        case .turning(let t): arc(pen, orange, 1.7, .zero, r, t, t + 1.35 * .pi)
        }
        pen.c.restoreGState()
    }
    /// Lettered by hand, a little uneven.
    private static func bubble(_ pen: BuddyPen, _ x: CGFloat) {
        let y: CGFloat = -39
        for (s, w) in [(oval(x, y, 19, 7.4, -3), 1.3), (oval(x * 0.6, y + 9.6, 2.3, 1.7), 1)] as [(CGPath, CGFloat)] {
            pen.fill(s, BuddyPen.rgb(white)); pen.c.setStrokeColor(BuddyPen.rgb(black)); pen.c.setLineWidth(w); pen.c.addPath(s); pen.c.strokePath()
        }
        let letters: [[(CGFloat, CGFloat)]] = [[(-14, 3.6), (-13.2, -2.6), (-10.8, 1.4), (-8.6, -3), (-7.8, 3.2)], [(-1.8, -3.2), (-5.6, -2.8), (-5.2, 3), (-1.4, 2.6)], [(-5.4, 0), (-2.4, -0.2)],
                                               [(5.8, -3.4), (7, 2.6), (8.8, -1), (10.6, 2.4), (11.8, -3.8)], [(14.6, -4), (14.2, 0.4)], [(14.1, 2.6), (14.1, 2.7)]]
        for l in letters { stroke(pen, black, 1.5, l.map { at(x + $0.0, y + $0.1) }) }
        pen.c.addEllipse(in: CGRect(x: x + 0.2, y: y - 3, width: 4.6, height: 5.8)); pen.c.setLineWidth(1.5); pen.c.strokePath()
    }
    private static func snore(_ pen: BuddyPen, _ x: CGFloat) {
        for (dx, y, s) in [(0, -7, 2.4), (6, -17, 3.4)] as [(CGFloat, CGFloat, CGFloat)] { for (ink, w) in [(white, 4.2), (black, 1.8)] as [(Int, CGFloat)] {
            stroke(pen, ink, w, [at(x + dx - s, y - s), at(x + dx + s, y - s), at(x + dx - s, y + s), at(x + dx + s, y + s)])
        } }
    }

    // MARK: Poses

    /// A kitten's build: 50 high without the tail and 36 wide, more than half of the height is head and ears, the legs are short
    /// and round. Every pose is one closed line through its points; a point with `true` is a corner, the tip of an ear.
    private typealias Point = (x: CGFloat, y: CGFloat, corner: Bool)
    private static func p(_ x: CGFloat, _ y: CGFloat, _ corner: Bool = false) -> Point { (x, y, corner) }

    private static func outline(_ pts: [Point]) -> CGPath {
        let path = CGMutablePath(), n = pts.count
        /// How the line leaves a point: along its neighbours, or straight at a corner.
        func lean(_ i: Int) -> CGVector { let a = pts[(i + n - 1) % n], b = pts[(i + 1) % n]; return pts[i].corner ? .zero : CGVector(dx: (b.x - a.x) / 6, dy: (b.y - a.y) / 6) }
        path.move(to: at(pts[0].x, pts[0].y))
        for i in 0..<n {
            let a = pts[i], b = pts[(i + 1) % n], u = lean(i), v = lean((i + 1) % n)
            path.addCurve(to: at(b.x, b.y), control1: at(a.x + u.dx, a.y + u.dy), control2: at(b.x - v.dx, b.y - v.dy))
        }
        path.closeSubpath()
        return path
    }
    /// The right half, from the top down; the left one is its mirror.
    private static func even(_ half: [Point]) -> [Point] { half + half.reversed().filter { $0.x != 0 }.map { (-$0.x, $0.y, $0.corner) } }

    /// `s`: how far the legs are apart while it walks.
    private static func side(_ s: CGFloat, pats: Bool = false) -> [CGPath] {
        var pts: [Point] = [p(-7.6, -26, true), p(-1, -20.8), p(4, -20.6), p(11.8, -30.4, true), p(16.4, -19), p(19.4, -10.5), p(18.2, -3.6), p(14.6, 1)]
        pts += pats ? [p(18, 5), p(25, 9), p(29, 13.6), p(27, 18.4), p(21, 17.4), p(14.4, 13.4), p(9.4, 14)]
                    : [p(13.8, 8), p(14.8 + s * 0.5, 15), p(14.6 + s, 20.4), p(11 + s, 22), p(7.4 + s * 0.5, 18.6)]
        pts += [p(6.8 - s, 21.6), p(3 - s, 23.2), p(-0.6 - s, 21.4), p(-1.4 - s * 0.4, 16), p(-4.4, 14.8), p(-6.6 + s * 0.6, 18.6), p(-10.6 + s, 21.4), p(-15.6 + s, 20),
                p(-16.6, 12), p(-17, 2), p(-16, -5.6), p(-12, -8), p(-8, -8.4), p(-6.4, -12), p(-7.2, -18)]
        var shapes = [outline(pts), limb(at(-13.6, -2), at(-17.6, -9), at(-17 - s * 0.2, -20), at(-21 - s * 0.5, -31), 7, 2.8)]
        if s != 0 { shapes.append(limb(at(-10, 8), at(-10 - s * 0.3, 12), at(-10 - s, 15), at(-10.4 - s * 1.2, 19), 7, 6.6)) }
        return shapes
    }
    private static func sideFace(_ pen: BuddyPen, _ kind: Eyes, _ dx: CGFloat = 0, _ dy: CGFloat = 0, line: Bool = true) {
        if line { arc(pen, grey, 0.8, at(-9 + dx, -10 + dy), 10, -0.02 * .pi, 0.3 * .pi) }   // the cheek against the body
        eyes(pen, kind, at(8.6 + dx, -8.4 + dy), 2.6)
        eyes(pen, kind, at(16 + dx, -8.8 + dy), 2.4, narrow: 0.66)   // the far one, seen at an angle
    }

    private static func cat(_ pen: BuddyPen, _ pose: Creature.Pose, _ frame: Int) {
        let odd = frame % 2 == 1
        switch pose {
        case .stand, .walk, .pat, .meow:
            pen.c.translateBy(x: 0, y: pose == .walk && odd ? -1.2 : 0)
            sticker(pen, side(pose == .walk ? [3.4, 0, -3.4, 0][frame] : 0, pats: pose == .pat))
            sideFace(pen, pose == .pat || pose == .meow ? .glad : .open)
            if pose != .walk { stroke(pen, grey, 0.8, [at(5.6, 9.4), at(5.2, 14.6)]) }
            if pose == .meow { pen.fill(oval(12.9, -3.4, 3, 3.2), BuddyPen.rgb(pink)); pen.fill(oval(12.9, -1.8, 1.7, 1.2), BuddyPen.rgb(0xFF9DB2)) }
        case .dash:
            let front: [Point] = [p(0.6, -23, true), p(6.4, -17.4), p(10, -17.2), p(16.8, -27.2, true), p(21, -15.6), p(23.6, -7), p(22, 0.4)]
            let legs: [Point] = odd
                ? [p(18.4, 6), p(16.6, 13), p(12, 18.4), p(7.4, 16.6), p(8.4, 10.4), p(2, 8.6), p(-1, 11), p(3, 16.4), p(0.6, 20.6), p(-6, 19.4), p(-15, 12), p(-19.4, 3), p(-18, -5), p(-11, -9.4), p(-4, -8.6)]
                : [p(24.6, 6.4), p(31, 11.4), p(31.4, 16.4), p(25, 17), p(15, 12.6), p(5, 11), p(-7, 11), p(-15, 14.6), p(-21, 19.6), p(-27.4, 20.4), p(-29.6, 16), p(-25.4, 9), p(-22, 1), p(-15, -4), p(-6, -5)]
            sticker(pen, [outline(front + legs + [p(0.6, -9), p(1, -15)]),
                          odd ? limb(at(-15, -3), at(-22, -6), at(-26, -14), at(-25, -25), 7, 2.8) : limb(at(-20, 2), at(-29, 1), at(-35, -6), at(-37, -17), 7, 2.8)])
            sideFace(pen, .open, 4.4, 2.8)
        case .down:
            // Comes towards the viewer: the tail stands up behind the head, the body gets narrow below.
            let up: CGFloat = 3.4
            func foot(_ s: CGFloat, _ lifted: Bool) -> [Point] { let y = lifted ? up : 0; let r = [p(s * 10.4, 11), p(s * 10.6, 18 - y), p(s * 7, 22.6 - y), p(s * 2.4, 20.8 - y)]; return s > 0 ? r : r.reversed() }
            let top: [Point] = [p(0, -19.6), p(5, -20), p(12.8, -29.4, true), p(14.4, -14), p(14.6, -4), p(11.6, 4)]
            sticker(pen, [limb(at(0, -12), at(5, -22), at(-2, -30), at(3, -39), 6.4, 2.8),
                          outline(top + foot(1, odd) + [p(0, 15.4)] + foot(-1, !odd) + top.dropFirst().reversed().map { (-$0.x, $0.y, $0.corner) })])
            faceOn(pen, .open, -4.6)
        case .up, .climb:
            // From behind. Climbing, its front paws go up in turn: that is scrolling.
            let climbs = pose == .climb
            sticker(pen, [outline(even([p(0, -20), p(4.4, -20.4), p(12, -29.4, true), p(13, -15), p(11.8, -7), p(9.6, -2.6), p(11.4, 5), p(11.8, 14), p(9.4, 21.4), p(4, 22), p(0, 17.4)])),
                          limb(at(5, 12), at(16, 15), at(21, 9), at(odd ? 17 : 20, -3), 6.4, 2.8)]
                    + (climbs ? [limb(at(-8, 3), at(-15, 1), at(-17, -8), at(-16, odd ? -24 : -15), 7.6, 6.8), limb(at(8, 3), at(15, 1), at(17, -8), at(16, odd ? -15 : -24), 7.6, 6.8)] : []))
            arc(pen, grey, 0.8, at(0, -11), 9.6, 0.3 * .pi, 0.7 * .pi)
        case .sit, .wait:
            sticker(pen, [limb(at(6, 18), at(18, 20), at(24, 12), at(19, -1), 6.4, 2.8),
                          outline(even([p(0, -19.6), p(5, -20), p(12.8, -29.4, true), p(14.4, -14), p(14.4, -5), p(10.6, 2), p(11.4, 9), p(13.6, 16), p(11.4, 21.6), p(5, 22.4), p(0, 21.4)]))])
            stroke(pen, grey, 0.8, [at(0, 13.6), at(0, 20)])
            for s: CGFloat in [-1, 1] { stroke(pen, grey, 0.8, [at(s * 7.2, 17), at(s * 7.2, 20.6)]) }
            faceOn(pen, pose == .wait ? .turning(CGFloat(frame) / CGFloat(pose.frames) * 2 * .pi) : .open, -5.4)
        case .carry:
            // Head down with something in its mouth, pulling.
            sticker(pen, [outline([p(-3.6, -16, true), p(3, -10.6), p(7.6, -10.6), p(15, -20.4, true), p(19.4, -8.6), p(22.6, 0), p(21.6, 7), p(17, 11), p(16.8, 17), p(13.6, 21.8), p(8, 21.4), p(6, 16.4), p(1, 13.4), p(-4, 14),
                                   p(-5.6, 19.4), p(-10, 22), p(-16, 20.6), p(-17.4, 12), p(-18.4, 2), p(-17, -6), p(-12, -9), p(-6.4, -7.4), p(-3.6, -8.6)]),
                          limb(at(-15, -4), at(-19, -11), at(-18, -20), at(-23, -30), 7, 2.8)])
            sideFace(pen, .open, 3.2, 10)
        case .sleep:
            sticker(pen, [outline([p(-0.4, -7.6, true), p(5.6, -1.6), p(9, -1.6), p(16.4, -10.4, true), p(20, 1), p(22.4, 9), p(20.4, 17), p(13, 21), p(0, 22), p(-13, 21.4), p(-20.4, 16), p(-20.6, 7), p(-14.4, -0.6), p(-6, -2.4), p(-1, 0)])])
            arc(pen, grey, 0.8, at(-7, 9), 9, -0.3 * .pi, 0.36 * .pi)
            arc(pen, grey, 0.8, at(-9, 9.6), 8.4, 0.45 * .pi, 0.95 * .pi)   // the tail round itself
            eyes(pen, .shut, at(8.6, 9.4), 2.6); eyes(pen, .shut, at(16.4, 9.2), 2.4, narrow: 0.8)
        }
    }
    private static func faceOn(_ pen: BuddyPen, _ kind: Eyes, _ y: CGFloat) { for x: CGFloat in [-5.4, 5.4] { eyes(pen, kind, at(x, y), 2.9) } }
}
