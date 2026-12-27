import CoreGraphics
import Foundation

/// The pointers that go with the animals: a small plain arrow, a hand and one that turns while the Mac is busy, in the animal's
/// colours. The animal itself is alive beside them (Creature.swift), so these stay simple and exact.
/// Drawn in points with y pointing down, the size macOS draws its own at, so every resolution is drawn anew and stays sharp.
/// A dark line and a white rim keep them readable on any background, as on Apple's own pointers.
enum PointerArt {
    /// Unusual on purpose: no pointer of macOS has these sizes, which is how PointerKeeper knows our art from an original.
    static func canvas(_ role: PointerRole) -> CGSize {
        switch role {
        case .arrow: CGSize(width: 29, height: 37)
        case .hand: CGSize(width: 29, height: 33)
        case .busy: CGSize(width: 37, height: 39)
        }
    }
    static func hot(_ role: PointerRole) -> CGPoint {
        switch role { case .arrow, .busy: tip; case .hand: finger }
    }
    private static let tip = CGPoint(x: 5, y: 5), finger = CGPoint(x: 12, y: 5)
    static func frames(_ role: PointerRole) -> Int { role == .busy ? 24 : 1 }
    static let frameSeconds = 0.04
    /// The four that macOS keeps for its arrow. The one that turns has two, or it would take many megabytes.
    static func scales(_ role: PointerRole) -> [CGFloat] { frames(role) > 1 ? [1, 2] : [1, 2, 5, 10] }

    static func pointer(_ role: PointerRole, _ kind: Creature.Kind) -> PointerImage {
        let n = frames(role)
        return PointerImage(size: canvas(role), hot: hot(role), frames: n, seconds: n > 1 ? frameSeconds : 0, images: scales(role).compactMap { picture(role, kind, scale: $0) })
    }
    static func set(_ kind: Creature.Kind) -> [PointerRole: PointerImage] {
        Dictionary(uniqueKeysWithValues: PointerRole.allCases.map { ($0, pointer($0, kind)) })
    }

    static func picture(_ role: PointerRole, _ kind: Creature.Kind, scale: CGFloat) -> CGImage? {
        let size = canvas(role), n = frames(role), w = Int(size.width * scale), h = Int(size.height * scale)
        guard let c = CGContext(data: nil, width: w, height: h * n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h * n)); c.scaleBy(x: scale, y: -scale)
        for i in 0..<n {
            c.saveGState()
            c.translateBy(x: 0, y: size.height * CGFloat(i)); c.clip(to: CGRect(origin: .zero, size: size))
            let pen = BuddyPen(c: c), turn = CGFloat(i) / CGFloat(n)
            switch role {
            case .arrow: arrow(pen, kind, scale)
            case .hand: hand(pen, kind, scale)
            case .busy: arrow(pen, kind, scale); wheel(pen, kind, scale, CGPoint(x: 26, y: 27), 5.8, turn)
            }
            c.restoreGState()
        }
        return c.makeImage()
    }

    // MARK: Shapes

    private struct Coat { var top: Int, bottom: Int, line: Int, light: Int }
    private static func coat(_ kind: Creature.Kind) -> Coat {
        kind == .cat ? Coat(top: 0xFFC98A, bottom: 0xE97F2B, line: 0x4A2410, light: 0xFFF3E2) : Coat(top: 0xC18BF2, bottom: 0x7A3FC4, line: 0x2C1550, light: 0xFFDDF3)
    }
    private static func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    /// A straight left side and a 45° right side that meet exactly at the hot spot.
    private static let shaft: CGPath = {
        let p = CGMutablePath()
        p.move(to: tip)
        p.addArc(tangent1End: at(14.6, 14.6), tangent2End: at(10, 14.8), radius: 0.9)
        p.addQuadCurve(to: at(8.5, 15.4), control: at(9.6, 14.8))
        p.addArc(tangent1End: at(5, 18.4), tangent2End: tip, radius: 0.9)
        p.closeSubpath()
        return p.union(BuddyPen.stroke(at(9, 13.6), at(9.6, 15.2), at(10.4, 17.2), at(11, 19), (2.6, 2.6, 2.8)))
    }()

    private static let mitten: CGPath = {
        let finger = BuddyPen.box(9.7, 5, 4.6, 17, 2.3), palm = BuddyPen.box(9.7, 14.6, 12.6, 11.4, 4.6)
        let knuckles = BuddyPen.box(13.6, 12.6, 4.8, 8, 2.4).union(BuddyPen.box(17.6, 13.6, 4.7, 8, 2.35))
        let thumb = BuddyPen.stroke(at(12, 23), at(9.4, 21.6), at(8, 19.4), at(7.2, 17.6), (4.6, 4, 3.6))
        return finger.union(palm).union(knuckles).union(thumb).union(BuddyPen.box(11.6, 22, 8.8, 5.4, 2.4))
    }()

    /// White rim, dark line and a soft shadow behind the whole shape.
    private static func rim(_ pen: BuddyPen, _ shape: CGPath, _ line: Int, _ scale: CGFloat) {
        let c = pen.c
        c.setLineJoin(.round); c.setLineCap(.round)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -0.8 * scale), blur: 2 * scale, color: BuddyPen.rgb(0, 0.35))   // in pixels
        c.setStrokeColor(BuddyPen.rgb(0xFFFFFF)); c.setLineWidth(3.2); c.addPath(shape); c.strokePath()
        c.restoreGState()
        c.setStrokeColor(BuddyPen.rgb(line)); c.setLineWidth(1.6); c.addPath(shape); c.strokePath()
        pen.fill(shape, BuddyPen.rgb(line))
    }

    private static func arrow(_ pen: BuddyPen, _ kind: Creature.Kind, _ scale: CGFloat) {
        let coat = coat(kind)
        rim(pen, shaft, coat.line, scale)
        pen.fade(shaft, BuddyPen.rgb(coat.top), BuddyPen.rgb(coat.bottom))
    }

    private static func hand(_ pen: BuddyPen, _ kind: Creature.Kind, _ scale: CGFloat) {
        // Drawn a little larger than Apple's hand, so brought down to its size, around the hot spot.
        pen.c.translateBy(x: finger.x, y: finger.y); pen.c.scaleBy(x: 0.88, y: 0.88); pen.c.translateBy(x: -finger.x, y: -finger.y)
        let coat = coat(kind)
        rim(pen, mitten, coat.line, scale)
        pen.fade(mitten, BuddyPen.rgb(coat.top), BuddyPen.rgb(coat.bottom))
        for (x, y) in [(14.1, 14.6), (18.0, 15.0)] as [(CGFloat, CGFloat)] { pen.line(at(x, y), at(x, y + 1), at(x, y + 2.2), 0.8, BuddyPen.rgb(coat.line, 0.75), ends: 0.6) }
        pen.inside(mitten) {
            if kind == .cat {   // a paw: pale fingertip and pads
                pen.fill(BuddyPen.oval(12, 5.4, 3, 3), BuddyPen.rgb(coat.light))
                pen.fill(BuddyPen.oval(16, 22, 2.9, 2.2), BuddyPen.rgb(0xF6A3A0))
                for x: CGFloat in [12.8, 16, 19.2] { pen.fill(BuddyPen.oval(x, 18.6, 1.1, 1.2), BuddyPen.rgb(0xF6A3A0)) }
            } else {            // suckers
                for (i, y) in [7.6, 10.6, 13.8, 17.2, 20.6].enumerated() { let r = 0.95 + CGFloat(i) * 0.12; pen.fill(BuddyPen.oval(12, CGFloat(y), r, r), BuddyPen.rgb(coat.light, 0.9)) }
            }
        }
    }

    /// While the Mac is busy: the cat's tail chases itself, the octopus lets its suckers go round.
    private static func wheel(_ pen: BuddyPen, _ kind: Creature.Kind, _ scale: CGFloat, _ m: CGPoint, _ r: CGFloat, _ turn: CGFloat) {
        let coat = coat(kind), start = turn * 2 * .pi
        func on(_ a: CGFloat) -> CGPoint { at(m.x + cos(a) * r, m.y + sin(a) * r) }
        if kind == .cat {
            let n = 26, sweep: CGFloat = 1.55 * .pi
            let tail = CGMutablePath()
            for i in 0...n { let t = CGFloat(i) / CGFloat(n), p = on(start + t * sweep), w = r * (0.12 + 0.16 * t); tail.addEllipse(in: CGRect(x: p.x - w, y: p.y - w, width: 2 * w, height: 2 * w)) }
            let whole = tail.normalized(using: .winding)
            rim(pen, whole, coat.line, scale)
            pen.fill(whole, BuddyPen.rgb(0xF0953F))
            pen.inside(whole) {
                for i in 1..<6 { let p = on(start + CGFloat(i) / 6.4 * sweep), q = CGVector(dx: (p.x - m.x) / r, dy: (p.y - m.y) / r)
                    pen.line(at(p.x - q.dx * r * 0.3, p.y - q.dy * r * 0.3), p, at(p.x + q.dx * r * 0.3, p.y + q.dy * r * 0.3), r * 0.13, BuddyPen.rgb(0xB9551A), ends: 0.8) }
                let e = on(start + sweep); pen.fill(BuddyPen.oval(e.x, e.y, r * 0.3, r * 0.3), BuddyPen.rgb(coat.light))
            }
        } else {
            let dots = (0..<8).map { i -> (CGPoint, CGFloat) in (on(start + CGFloat(i) / 8 * 2 * .pi), r * (0.1 + 0.018 * CGFloat(i))) }
            let whole = CGMutablePath(); dots.forEach { whole.addPath(BuddyPen.oval($0.0.x, $0.0.y, $0.1, $0.1)) }
            rim(pen, whole, coat.line, scale)
            for (i, d) in dots.enumerated() {
                pen.fade(BuddyPen.oval(d.0.x, d.0.y, d.1, d.1), BuddyPen.rgb(coat.top), BuddyPen.rgb(coat.bottom))
                if i > 3 { pen.fill(BuddyPen.oval(d.0.x - d.1 * 0.3, d.0.y - d.1 * 0.35, d.1 * 0.3, d.1 * 0.25), BuddyPen.rgb(0xFFFFFF, 0.8)) }
            }
        }
    }
}
