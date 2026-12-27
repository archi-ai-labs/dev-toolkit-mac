import CoreGraphics
import Foundation

/// The colours, and the small pictures that come and go beside the cat; the cat itself is drawn alive (Creature.metal).
/// Points, y down, the middle of the picture at 0,0.
enum CreatureArt {
    static let side: CGFloat = 60
    static let black = 0x121114, white = 0xFFFFFF, orange = 0xF5A03C

    /// Beside the cat while it calls, small and without the mark at first, and while it sleeps.
    static func bubble(_ kind: Creature.Kind = .cat, loud: Bool, scale: CGFloat) -> CGImage? { draw(scale) { bubble($0, kind, loud) } }
    static func snore(scale: CGFloat) -> CGImage? { draw(scale) { snore($0) } }
    /// One of those that go round its head when it is dizzy.
    static func star(scale: CGFloat) -> CGImage? {
        draw(scale) { pen in
            let p = CGMutablePath(); p.addLines(between: (0..<10).map { let a = CGFloat($0) * .pi / 5 - .pi / 2, r: CGFloat = $0 % 2 == 0 ? 4.6 : 2.1; return at(cos(a) * r, sin(a) * r) }); p.closeSubpath()
            pen.c.setStrokeColor(BuddyPen.rgb(white)); pen.c.setLineWidth(3); pen.c.addPath(p); pen.c.strokePath(); pen.fill(p, BuddyPen.rgb(orange))
        }
    }
    /// What a click leaves for a moment: a thin ring round the pointer.
    static func mark(scale: CGFloat) -> CGImage? {
        draw(scale) { pen in
            for (ink, w) in [(white, 4), (orange, 2)] as [(Int, CGFloat)] { pen.c.setStrokeColor(BuddyPen.rgb(ink)); pen.c.setLineWidth(w); pen.c.addPath(oval(0, 0, 15, 15)); pen.c.strokePath() }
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
    private static func stroke(_ pen: BuddyPen, _ ink: Int, _ w: CGFloat, _ points: [CGPoint]) { pen.c.setStrokeColor(BuddyPen.rgb(ink)); pen.c.setLineWidth(w); pen.c.addLines(between: points); pen.c.strokePath() }
    /// Lettered by hand, a little uneven.
    private static func bubble(_ pen: BuddyPen, _ kind: Creature.Kind, _ loud: Bool) {
        let x: CGFloat = loud ? 0 : 1.6, y: CGFloat = 0
        for (s, w) in [(oval(0, y, 19, 7.4, -3), 1.3), (oval(3, y + 10, 2.3, 1.7), 1), (oval(5, y + 13.6, 1.3, 1), 0.9)] as [(CGPath, CGFloat)] {
            pen.fill(s, BuddyPen.rgb(white)); pen.c.setStrokeColor(BuddyPen.rgb(black)); pen.c.setLineWidth(w); pen.c.addPath(s); pen.c.strokePath()
        }
        if kind == .robot {
            let beep: [[(CGFloat, CGFloat)]] = [[(-13.4, 3.4), (-13.8, -3.2), (-10.4, -3), (-10.2, -0.6), (-13.4, 0), (-9.8, 0.6), (-9.8, 3), (-13.4, 3.4)], [(-3.2, -3.4), (-6.8, -3), (-6.6, 3.2), (-2.8, 2.8)], [(-6.6, 0), (-3.6, -0.2)],
                                                [(3.6, -3.4), (0, -3.2), (0.4, 3), (4, 2.8)], [(0.2, -0.1), (3.2, -0.3)], [(7.4, 3.2), (6.8, -3.4), (10.6, -3.2), (10.8, -0.2), (7.2, 0.4)], [(14.6, -4), (14.2, 0.4)], [(14.1, 2.6), (14.1, 2.7)]]
            for l in loud ? beep : Array(beep.dropLast(2)) { stroke(pen, black, 1.5, l.map { at(x + $0.0, y + $0.1) }) }
            return
        }
        if kind == .troll {
            let growl: [[(CGFloat, CGFloat)]] = [[(-9.6, -2.6), (-12.4, -3.6), (-14.2, -0.4), (-12.8, 3), (-9.8, 2.8), (-9.6, 0.2), (-11.6, 0.2)], [(-6.8, 3.4), (-7, -3.2), (-3.6, -3), (-3.6, -0.4), (-6.8, 0.2), (-3, 3.4)],
                                                 [(-0.2, 3.4), (-0.4, -3.2), (3, -3), (3, -0.4), (-0.2, 0.2), (3.6, 3.4)], [(6.4, 3.4), (6.2, -3.2), (9.6, -3), (9.6, -0.4), (6.4, 0.2), (10.2, 3.4)], [(14.6, -4), (14.2, 0.4)], [(14.1, 2.6), (14.1, 2.7)]]
            for l in loud ? growl : Array(growl.dropLast(2)) { stroke(pen, black, 1.6, l.map { at(x + $0.0, y + $0.1) }) }
            return
        }
        let letters: [[(CGFloat, CGFloat)]] = [[(-14, 3.6), (-13.2, -2.6), (-10.8, 1.4), (-8.6, -3), (-7.8, 3.2)], [(-1.8, -3.2), (-5.6, -2.8), (-5.2, 3), (-1.4, 2.6)], [(-5.4, 0), (-2.4, -0.2)],
                                               [(5.8, -3.4), (7, 2.6), (8.8, -1), (10.6, 2.4), (11.8, -3.8)], [(14.6, -4), (14.2, 0.4)], [(14.1, 2.6), (14.1, 2.7)]]
        for l in loud ? letters : Array(letters.dropLast(2)) { stroke(pen, black, 1.5, l.map { at(x + $0.0, y + $0.1) }) }
        pen.c.addEllipse(in: CGRect(x: x + 0.2, y: y - 3, width: 4.6, height: 5.8)); pen.c.setLineWidth(1.5); pen.c.strokePath()
    }
    private static func snore(_ pen: BuddyPen) {
        for (ink, w) in [(white, 4.2), (black, 1.8)] as [(Int, CGFloat)] { stroke(pen, ink, w, [at(-3.4, -3.4), at(3.4, -3.4), at(-3.4, 3.4), at(3.4, 3.4)]) }
    }
}
