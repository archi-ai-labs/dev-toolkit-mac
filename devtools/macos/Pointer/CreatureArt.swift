import CoreGraphics
import Foundation

/// The colours, and the small pictures that come and go beside the cat; the cat itself is drawn alive (Creature.metal).
/// Points, y down, the middle of the picture at 0,0.
enum CreatureArt {
    static let side: CGFloat = 60
    static let black = 0x121114, white = 0xFFFFFF, orange = 0xF5A03C

    /// Beside the cat while it calls, small and without the mark at first, and while it sleeps.
    static func bubble(loud: Bool, scale: CGFloat) -> CGImage? { draw(scale) { bubble($0, loud) } }
    static func snore(scale: CGFloat) -> CGImage? { draw(scale) { snore($0) } }
    /// What a click leaves for a moment: the print of a paw, wide enough to be seen round the pointer, and rays about it.
    static func mark(scale: CGFloat) -> CGImage? {
        draw(scale) { pen in
            for (ink, w) in [(white, 6), (orange, 3)] as [(Int, CGFloat)] { for i in 0..<8 {
                let a = (CGFloat(i) + 0.5) * .pi / 4; stroke(pen, ink, w, [at(cos(a) * 20.5, sin(a) * 20.5), at(cos(a) * 25, sin(a) * 25)])
            } }
            var pads = [oval(0, 5.4, 8.4, 6.6)]
            for (x, y) in [(-11, -2.2), (-4.2, -8.4), (4.2, -8.4), (11, -2.2)] as [(CGFloat, CGFloat)] { pads.append(oval(x, y, 3, 3.9)) }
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
    /// One black shape with a white edge round all of it.
    private static func sticker(_ pen: BuddyPen, _ shapes: [CGPath], edge: CGFloat = 2) {
        for (ink, w) in [(white, edge * 2 + 1), (black, 1)] as [(Int, CGFloat)] {   // the second rounds the corners
            pen.c.setStrokeColor(BuddyPen.rgb(ink)); pen.c.setLineWidth(w)
            for s in shapes { pen.c.addPath(s); pen.c.strokePath() }
        }
        for s in shapes { pen.fill(s, BuddyPen.rgb(black)) }
    }
    private static func stroke(_ pen: BuddyPen, _ ink: Int, _ w: CGFloat, _ points: [CGPoint]) { pen.c.setStrokeColor(BuddyPen.rgb(ink)); pen.c.setLineWidth(w); pen.c.addLines(between: points); pen.c.strokePath() }
    /// Lettered by hand, a little uneven.
    private static func bubble(_ pen: BuddyPen, _ loud: Bool) {
        let x: CGFloat = loud ? 0 : 1.6, y: CGFloat = 0
        for (s, w) in [(oval(0, y, 19, 7.4, -3), 1.3), (oval(3, y + 10, 2.3, 1.7), 1), (oval(5, y + 13.6, 1.3, 1), 0.9)] as [(CGPath, CGFloat)] {
            pen.fill(s, BuddyPen.rgb(white)); pen.c.setStrokeColor(BuddyPen.rgb(black)); pen.c.setLineWidth(w); pen.c.addPath(s); pen.c.strokePath()
        }
        let letters: [[(CGFloat, CGFloat)]] = [[(-14, 3.6), (-13.2, -2.6), (-10.8, 1.4), (-8.6, -3), (-7.8, 3.2)], [(-1.8, -3.2), (-5.6, -2.8), (-5.2, 3), (-1.4, 2.6)], [(-5.4, 0), (-2.4, -0.2)],
                                               [(5.8, -3.4), (7, 2.6), (8.8, -1), (10.6, 2.4), (11.8, -3.8)], [(14.6, -4), (14.2, 0.4)], [(14.1, 2.6), (14.1, 2.7)]]
        for l in loud ? letters : Array(letters.dropLast(2)) { stroke(pen, black, 1.5, l.map { at(x + $0.0, y + $0.1) }) }
        pen.c.addEllipse(in: CGRect(x: x + 0.2, y: y - 3, width: 4.6, height: 5.8)); pen.c.setLineWidth(1.5); pen.c.strokePath()
    }
    private static func snore(_ pen: BuddyPen) {
        let x: CGFloat = 0
        for (dx, y, s) in [(0, 6, 2.4), (6, -4, 3.4)] as [(CGFloat, CGFloat, CGFloat)] { for (ink, w) in [(white, 4.2), (black, 1.8)] as [(Int, CGFloat)] {
            stroke(pen, ink, w, [at(x + dx - s, y - s), at(x + dx + s, y - s), at(x + dx - s, y + s), at(x + dx + s, y + s)])
        } }
    }
}
