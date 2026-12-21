import CoreGraphics
import Foundation

/// A small picture that pops up by the buddy's head to show what it feels. Every one is drawn here with paths, in the
/// buddy's own style: no emoji font, no text.
enum Emote: Equatable, Hashable {
    case heart, sparkle, sweat, question, exclaim, swirl, tear, note, bulb, anger, grawlix, steam, storm, huff, blush
    /// Tears of laughter; the spray of a sneeze; hair on end from a fright; a pillow pulled over the head.
    case giggle, sneeze, jolt, pillow
    /// Snoring in your hand; three dots of a sulk nobody noticed; a hot coffee; a burp; the sun to lie in.
    case snore, dots, coffee, burp, sun
    /// A biscuit with `bites` taken out of it, 0...3; 3 leaves only crumbs.
    case cookie(bites: Int)

    static let all: [Emote] = [.heart, .sparkle, .sweat, .question, .exclaim, .swirl, .tear, .note, .bulb, .anger, .grawlix, .steam, .storm, .huff, .blush,
                               .giggle, .sneeze, .jolt, .pillow, .snore, .dots, .coffee, .burp, .sun,
                               .cookie(bites: 0), .cookie(bites: 1), .cookie(bites: 2), .cookie(bites: 3)]

    /// Where by the head it shows.
    enum Spot { case top, side, cheek, crown }
    var spot: Spot {
        switch self {
        case .swirl, .storm, .steam, .jolt, .snore, .sun: .top
        case .pillow: .crown
        case .tear, .blush: .cheek
        default: .side
        }
    }

    /// How it moves while it shows.
    enum Motion { case rise, fall, pulse, shake, spin, twinkle, bob, jump }
    var motion: Motion {
        switch self {
        case .heart, .note, .steam, .question, .bulb, .sneeze, .snore, .burp: .rise
        case .sweat, .tear: .fall
        case .anger: .pulse
        case .grawlix, .huff, .blush, .giggle: .shake
        case .swirl: .spin
        case .sparkle, .sun: .twinkle
        case .storm, .cookie, .pillow, .dots, .coffee: .bob
        case .exclaim, .jolt: .jump
        }
    }

    /// Stays until it is taken away (the mood it belongs to ends), instead of going after `life` seconds.
    var lasts: Bool { [.swirl, .storm, .pillow, .snore, .dots, .coffee, .sun].contains(self) || { if case .cookie = self { true } else { false } }() }
    static let life = 1.8

    /// Drawn on a 48 × 48 square, y down; shown this many points wide at the large size.
    static let canvas: CGFloat = 48, shown: CGFloat = 34
    /// Points wide at the large size: the pillow is big enough to cover a head.
    var points: CGFloat { self == .pillow ? 98 : Self.shown }

    /// The picture, `points` wide (its own size if nil), at `scale` pixels a point.
    static func picture(_ e: Emote, points: CGFloat? = nil, scale: CGFloat) -> CGImage? {
        let points = points ?? e.points
        let px = Int((points * scale).rounded())
        guard px > 0, let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let k = CGFloat(px) / canvas
        c.translateBy(x: 0, y: CGFloat(px)); c.scaleBy(x: k, y: -k)
        // A soft dark shadow, as under the body and the hat: it shows on a light wallpaper too.
        c.setShadow(offset: CGSize(width: 0, height: -1), blur: 2.5, color: BuddyPen.rgb(0x000000, 0.3))
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(e, BuddyPen(c: c))
        c.endTransparencyLayer()
        return c.makeImage()
    }

    // MARK: Drawing

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    /// A stroke with a white edge around it, so a dark line shows on a dark wallpaper.
    private static func ink(_ pen: BuddyPen, _ path: CGPath, _ width: CGFloat, _ color: Int, edge: CGFloat = 3.5) {
        let c = pen.c
        c.setLineCap(.round); c.setLineJoin(.round)
        for (col, w) in [(BuddyPen.rgb(0xFFFFFF, 0.95), width + edge), (BuddyPen.rgb(color), width)] {
            c.setStrokeColor(col); c.setLineWidth(w); c.addPath(path); c.strokePath()
        }
    }

    /// A filled shape with a white rim.
    private static func blob(_ pen: BuddyPen, _ path: CGPath, _ color: Int, rim: CGFloat = 3) {
        let c = pen.c
        c.setLineJoin(.round); c.setStrokeColor(BuddyPen.rgb(0xFFFFFF, 0.95)); c.setLineWidth(rim); c.addPath(path); c.strokePath()
        pen.fill(path, BuddyPen.rgb(color))
    }

    /// A four-pointed twinkle.
    private static func twinkle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
        let s = CGMutablePath(), w = r * 0.22
        s.move(to: p(x, y - r))
        s.addQuadCurve(to: p(x + r, y), control: p(x + w, y - w)); s.addQuadCurve(to: p(x, y + r), control: p(x + w, y + w))
        s.addQuadCurve(to: p(x - r, y), control: p(x - w, y + w)); s.addQuadCurve(to: p(x, y - r), control: p(x - w, y - w))
        s.closeSubpath()
        return s
    }

    /// A drop of water, pointed at the top.
    private static func drop(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
        let d = CGMutablePath()
        d.move(to: p(x, y - r * 2.1))
        d.addCurve(to: p(x + r, y + r * 0.15), control1: p(x + r * 0.35, y - r * 1.3), control2: p(x + r, y - r * 0.7))
        d.addArc(center: p(x, y + r * 0.15), radius: r, startAngle: 0, endAngle: .pi, clockwise: false)
        d.addCurve(to: p(x, y - r * 2.1), control1: p(x - r, y - r * 0.7), control2: p(x - r * 0.35, y - r * 1.3))
        d.closeSubpath()
        return d
    }

    /// A puffy cloud of a few circles.
    private static func cloud(_ parts: [(CGFloat, CGFloat, CGFloat)]) -> CGPath {
        let m = CGMutablePath()
        for (x, y, r) in parts { m.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        return m
    }

    private static func draw(_ e: Emote, _ pen: BuddyPen) {
        let c = pen.c
        switch e {
        case .heart:
            let h = BuddyPen.path("M24 41C12 32 5 25 5 16.5C5 10 10 5.5 15.5 5.5C19.5 5.5 22.5 8 24 11.5C25.5 8 28.5 5.5 32.5 5.5C38 5.5 43 10 43 16.5C43 25 36 32 24 41Z")
            blob(pen, h, 0xFF4F7B)
            pen.fill(BuddyPen.oval(14, 14, 4.2, 3, turn: -35), BuddyPen.rgb(0xFFFFFF, 0.75))

        case .sparkle:
            for (x, y, r) in [(21.0, 26.0, 16.0), (38.5, 9.5, 7.0), (8.5, 9.0, 4.5)] { blob(pen, twinkle(x, y, r), 0xFFD23F, rim: 2.6) }
            pen.fill(twinkle(21, 26, 6.5), BuddyPen.rgb(0xFFF6C8))

        case .sweat:
            blob(pen, drop(27, 29, 9.5), 0x6EC6FF)
            pen.fill(BuddyPen.oval(23.5, 29, 2.4, 4.2, turn: 15), BuddyPen.rgb(0xFFFFFF, 0.8))

        case .tear:
            blob(pen, drop(22, 27, 10), 0x4FA8FF)
            pen.fill(BuddyPen.oval(18.5, 27, 2.6, 4.4, turn: 15), BuddyPen.rgb(0xFFFFFF, 0.8))
            blob(pen, drop(38, 39, 4.2), 0x4FA8FF, rim: 2)

        case .question:
            let q = CGMutablePath(); q.move(to: p(14.5, 15.5)); q.addCurve(to: p(33.5, 16), control1: p(14.5, 5), control2: p(33.5, 5))
            q.addCurve(to: p(24, 30.5), control1: p(33.5, 23), control2: p(24, 23))
            ink(pen, q, 6.4, 0x7C5CFF)
            blob(pen, BuddyPen.oval(24, 40.5, 3.8, 3.8), 0x7C5CFF, rim: 3.5)

        case .exclaim:
            let bar = BuddyPen.stroke(p(24, 6), p(24, 14), p(24, 22), p(24, 30), (8.5, 7.5, 4.5))
            blob(pen, bar, 0xFF8A00, rim: 3.5)
            blob(pen, BuddyPen.oval(24, 40, 4.4, 4.4), 0xFF8A00, rim: 3.5)

        case .swirl:
            let s = CGMutablePath()
            for i in 0...60 {
                let t = CGFloat(i) / 60, a = t * 4.2 * .pi, r = 1.5 + t * 13.5
                i == 0 ? s.move(to: p(24 + cos(a) * r, 24 + sin(a) * r)) : s.addLine(to: p(24 + cos(a) * r, 24 + sin(a) * r))
            }
            ink(pen, s, 3.4, 0x8E6CFF, edge: 3)
            for k in 0..<3 {
                let a = CGFloat(k) / 3 * 2 * .pi + 0.4
                blob(pen, twinkle(24 + cos(a) * 19, 24 + sin(a) * 19, 5.2), 0xFFD23F, rim: 2.2)
            }

        case .note:
            c.saveGState(); c.translateBy(x: 0, y: 2)
            let beam = CGMutablePath(); beam.addLines(between: [p(18.5, 9), p(38.5, 4), p(38.5, 10), p(18.5, 15)]); beam.closeSubpath()
            let stems = CGMutablePath(); stems.addRect(CGRect(x: 16.6, y: 11, width: 3.6, height: 24)); stems.addRect(CGRect(x: 36.6, y: 6, width: 3.6, height: 24))
            let heads = CGMutablePath(); heads.addPath(BuddyPen.oval(13, 35.5, 6.6, 5, turn: -22)); heads.addPath(BuddyPen.oval(33, 30.5, 6.6, 5, turn: -22))
            let all = CGMutablePath(); all.addPath(beam); all.addPath(stems); all.addPath(heads)
            c.setStrokeColor(BuddyPen.rgb(0xFFFFFF, 0.95)); c.setLineWidth(3.5); c.setLineJoin(.round); c.addPath(all); c.strokePath()
            pen.fill(beam, BuddyPen.rgb(0x5A4BD6)); pen.fill(stems, BuddyPen.rgb(0x5A4BD6)); pen.fill(heads, BuddyPen.rgb(0x5A4BD6))
            c.restoreGState()

        case .bulb:
            for a in stride(from: -150.0, through: -30, by: 30) {
                let r = a * .pi / 180, cx: CGFloat = 24, cy: CGFloat = 19
                let ray = CGMutablePath(); ray.move(to: p(cx + cos(r) * 17, cy + sin(r) * 17)); ray.addLine(to: p(cx + cos(r) * 22, cy + sin(r) * 22))
                ink(pen, ray, 2.6, 0xFFB400, edge: 2.5)
            }
            pen.glow(24, 19, 18, BuddyPen.rgb(0xFFE680, 0.55))
            let glass = CGMutablePath(); glass.addArc(center: p(24, 19), radius: 11.5, startAngle: .pi * 0.78, endAngle: .pi * 0.22, clockwise: false)
            glass.addLine(to: p(29, 33)); glass.addLine(to: p(19, 33)); glass.closeSubpath()
            blob(pen, glass, 0xFFE066)
            pen.fill(BuddyPen.oval(19.5, 15, 3, 4.2, turn: 25), BuddyPen.rgb(0xFFFFFF, 0.8))
            blob(pen, BuddyPen.box(18.5, 33.5, 11, 4.2, 1.6), 0x9AA3AE, rim: 2.4)
            blob(pen, BuddyPen.box(19.5, 38.5, 9, 4, 1.6), 0x7E8794, rim: 2.4)

        case .anger:
            // The cross-shaped vein of comics: four corners bent towards the middle.
            for (dx, dy) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                let corner = CGMutablePath()
                corner.move(to: p(24 + dx * 4, 24 + dy * 17)); corner.addQuadCurve(to: p(24 + dx * 17, 24 + dy * 4), control: p(24 + dx * 5, 24 + dy * 5))
                ink(pen, corner, 5.4, 0xE8283A, edge: 3.5)
            }

        case .grawlix:
            // A spiky burst, and swearing in pictures: a hash, a bolt and a spiral.
            let burst = CGMutablePath()
            for i in 0..<24 {
                let a = CGFloat(i) / 24 * 2 * .pi, r: CGFloat = i % 2 == 0 ? 23 : 17.5
                let q = p(24 + cos(a) * r, 24 + sin(a) * r * 0.86)
                i == 0 ? burst.move(to: q) : burst.addLine(to: q)
            }
            burst.closeSubpath()
            c.setLineJoin(.round); c.setStrokeColor(BuddyPen.rgb(0x2B2B3A)); c.setLineWidth(2.6); c.addPath(burst); c.strokePath()
            pen.fill(burst, BuddyPen.rgb(0xFFFFFF))
            let hash = CGMutablePath()
            for d in [-2.6, 2.6] as [CGFloat] {
                hash.move(to: p(12.5 + d + 1.2, 18.5)); hash.addLine(to: p(12.5 + d - 1.2, 30.5))
                hash.move(to: p(7.5, 24 + d)); hash.addLine(to: p(17.5, 24 + d))
            }
            c.setLineCap(.round); c.setStrokeColor(BuddyPen.rgb(0xE8283A)); c.setLineWidth(2.3); c.addPath(hash); c.strokePath()
            let bolt = CGMutablePath(); bolt.addLines(between: [p(26, 15), p(20.5, 25.5), p(24.5, 25.5), p(21.5, 33), p(28.5, 21.5), p(24.5, 21.5), p(27.5, 15)]); bolt.closeSubpath()
            pen.fill(bolt, BuddyPen.rgb(0x2B2B3A))
            let spiral = CGMutablePath()
            for i in 0...30 {
                let t = CGFloat(i) / 30, a = t * 3.4 * .pi, r = 0.6 + t * 4.6
                i == 0 ? spiral.move(to: p(35.5 + cos(a) * r, 24 + sin(a) * r)) : spiral.addLine(to: p(35.5 + cos(a) * r, 24 + sin(a) * r))
            }
            c.setStrokeColor(BuddyPen.rgb(0x7C5CFF)); c.setLineWidth(2.1); c.addPath(spiral); c.strokePath()

        case .steam:
            for (x, flip) in [(11.0, -1.0), (37.0, 1.0)] as [(CGFloat, CGFloat)] {
                let puff = cloud([(x, 32, 7), (x + flip * 5, 24, 6), (x - flip * 1, 17, 5.2), (x + flip * 3, 10, 3.6)])
                c.setStrokeColor(BuddyPen.rgb(0xA9AEBC)); c.setLineWidth(2.6); c.addPath(puff); c.strokePath()
                pen.fill(puff, BuddyPen.rgb(0xF4F5F9))
            }

        case .storm:
            let bolt = CGMutablePath(); bolt.addLines(between: [p(27, 24), p(19.5, 36), p(25, 36), p(20.5, 46), p(32, 31), p(26.5, 31), p(31, 24)]); bolt.closeSubpath()
            blob(pen, bolt, 0xFFD23F, rim: 2.4)
            let body = cloud([(13, 22, 8), (23, 16, 10.5), (34, 20, 8.5), (24, 25, 8), (39, 25, 5.5), (8, 26, 5)])
            c.setStrokeColor(BuddyPen.rgb(0xFFFFFF, 0.9)); c.setLineWidth(2.8); c.addPath(body); c.strokePath()
            pen.fill(body, BuddyPen.rgb(0x5B6170))
            pen.inside(body) { pen.fill(cloud([(20, 12, 8), (32, 15, 6)]), BuddyPen.rgb(0x7A8192)) }

        case .huff:
            // A snort: a puff of air with lines behind it.
            let puff = cloud([(31, 25, 8), (37.5, 20, 6), (38.5, 29.5, 5.5), (25, 29, 5)])
            c.setStrokeColor(BuddyPen.rgb(0xA9AEBC)); c.setLineWidth(2.6); c.addPath(puff); c.strokePath()
            pen.fill(puff, BuddyPen.rgb(0xF4F5F9))
            for (y, from) in [(16.0, 6.0), (24.0, 3.0), (32.0, 7.0)] as [(CGFloat, CGFloat)] {
                let l = CGMutablePath(); l.move(to: p(from, y)); l.addLine(to: p(from + 11, y + 0.5))
                ink(pen, l, 2.6, 0x8B91A1, edge: 2.4)
            }

        case .blush:
            // The flustered lines of comics, over a pink cheek.
            pen.fill(BuddyPen.oval(24, 30, 15, 8), BuddyPen.rgb(0xFF7FA0, 0.55))
            for i in 0..<3 {
                let x = 13 + CGFloat(i) * 9.5
                let l = CGMutablePath(); l.move(to: p(x + 3.5, 19)); l.addQuadCurve(to: p(x - 2, 35), control: p(x + 2.5, 28))
                ink(pen, l, 3.2, 0xF0456E, edge: 3)
            }

        case .giggle:
            // Tears of laughter flying off both sides, and the shaking lines of a fit of giggles.
            for (x, turn) in [(12.0, -38.0), (36.0, 38.0)] as [(CGFloat, CGFloat)] {
                c.saveGState(); c.translateBy(x: x, y: 27); c.rotate(by: turn * .pi / 180)
                blob(pen, drop(0, 0, 6.2), 0x55B4FF, rim: 2.6)
                pen.fill(BuddyPen.oval(-2, 0, 1.6, 2.6, turn: 15), BuddyPen.rgb(0xFFFFFF, 0.8))
                c.restoreGState()
            }
            for (x, y, a) in [(24.0, 9.0, -90.0), (9.0, 11.0, -130.0), (39.0, 11.0, -50.0)] as [(CGFloat, CGFloat, CGFloat)] {
                let r = a * .pi / 180, l = CGMutablePath()
                l.move(to: p(x - cos(r) * 4, y - sin(r) * 4)); l.addLine(to: p(x + cos(r) * 3, y + sin(r) * 3))
                ink(pen, l, 3, 0xFF9F1C, edge: 2.6)
            }
            let wave = CGMutablePath(); wave.move(to: p(15, 42))
            for i in 0..<4 { let x = 15 + CGFloat(i) * 4.5; wave.addQuadCurve(to: p(x + 4.5, 42), control: p(x + 2.25, i % 2 == 0 ? 37.5 : 46.5)) }
            ink(pen, wave, 2.6, 0xFF9F1C, edge: 2.6)

        case .sneeze:
            // Achoo: a burst of air, and the spray that goes with it.
            let puff = cloud([(19, 26, 9.5), (29, 19, 8), (31.5, 30, 7.5), (11, 31, 6), (23, 35, 6.5)])
            c.setStrokeColor(BuddyPen.rgb(0x9AA9C2)); c.setLineWidth(2.6); c.addPath(puff); c.strokePath()
            pen.fill(puff, BuddyPen.rgb(0xF2F7FF))
            pen.inside(puff) { pen.fill(cloud([(17, 22, 6), (28, 16, 4.5)]), BuddyPen.rgb(0xFFFFFF)) }
            for (x, y, r) in [(41.0, 14.0, 2.6), (43.5, 25.0, 2.2), (39.5, 36.5, 2.4), (35.0, 8.0, 1.7), (45.0, 33.0, 1.5), (8.0, 15.0, 1.8)] as [(CGFloat, CGFloat, CGFloat)] {
                blob(pen, BuddyPen.oval(x, y, r, r), 0x6EC6FF, rim: 1.6)
            }

        case .jolt:
            // Hair on end: three zigzags shooting up, and two sparks of fright.
            for (x, lean) in [(13.0, -7.0), (24.0, 0.0), (35.0, 7.0)] as [(CGFloat, CGFloat)] {
                let z = CGMutablePath(); z.move(to: p(x, 42))
                for k in 1...4 { let t = CGFloat(k) / 4; z.addLine(to: p(x + lean * t + (k % 2 == 0 ? -3.2 : 3.2), 42 - 34 * t)) }
                ink(pen, z, 3, 0x3A3F55, edge: 3)
            }
            for (x, y, r) in [(5.5, 14.0, 4.0), (42.5, 12.0, 4.4)] as [(CGFloat, CGFloat, CGFloat)] { blob(pen, twinkle(x, y, r), 0xFFD23F, rim: 2) }

        case .pillow:
            // A plump pillow, a little crooked, with a blue stripe and its corners pinched.
            c.saveGState(); c.translateBy(x: 24, y: 24); c.rotate(by: -7 * .pi / 180); c.translateBy(x: -24, y: -24)
            let pad = CGMutablePath()
            pad.move(to: p(4, 13)); pad.addQuadCurve(to: p(44, 13), control: p(24, 18))
            pad.addQuadCurve(to: p(44, 36), control: p(40, 24.5)); pad.addQuadCurve(to: p(4, 36), control: p(24, 31))
            pad.addQuadCurve(to: p(4, 13), control: p(8, 24.5)); pad.closeSubpath()
            c.setLineJoin(.round); c.setStrokeColor(BuddyPen.rgb(0x8C95AA)); c.setLineWidth(2.4); c.addPath(pad); c.strokePath()
            pen.fill(pad, BuddyPen.rgb(0xFBF8F1))
            pen.inside(pad) {
                for y in [21.0, 27.5] as [CGFloat] {
                    let band = CGMutablePath(); band.move(to: p(2, y)); band.addQuadCurve(to: p(46, y), control: p(24, y + 2.5))
                    c.setStrokeColor(BuddyPen.rgb(0x8EC5FF, 0.85)); c.setLineWidth(2.6); c.addPath(band); c.strokePath()
                }
                pen.fill(BuddyPen.oval(17, 18.5, 9, 3, turn: -4), BuddyPen.rgb(0xFFFFFF, 0.9))
            }
            for (x, y) in [(4.0, 13.0), (44.0, 13.0), (44.0, 36.0), (4.0, 36.0)] as [(CGFloat, CGFloat)] { pen.fill(BuddyPen.oval(x, y, 2.2, 2.2), BuddyPen.rgb(0x8C95AA)) }
            c.restoreGState()

        case .snore:
            // Three Zs, each smaller and higher, drawn as strokes.
            for (x, y, s) in [(8.0, 30.0, 11.0), (22.0, 18.0, 8.5), (33.0, 8.0, 6.5)] as [(CGFloat, CGFloat, CGFloat)] {
                let z = CGMutablePath(); z.addLines(between: [p(x, y), p(x + s, y), p(x, y + s), p(x + s, y + s)])
                ink(pen, z, s > 9 ? 3.4 : 2.8, 0x5A6FD6, edge: 3)
            }

        case .dots:
            // A sigh nobody heard: three dots, getting fainter.
            for (i, x) in [10.0, 24.0, 38.0].enumerated() {
                blob(pen, BuddyPen.oval(CGFloat(x), 26, 4.4, 4.4), 0x6B7385, rim: 2.6)
                if i > 0 { pen.fill(BuddyPen.oval(CGFloat(x), 26, 4.4, 4.4), BuddyPen.rgb(0xFFFFFF, CGFloat(i) * 0.22)) }
            }

        case .coffee:
            // A mug of coffee with its steam.
            for x in [18.0, 26.0] as [CGFloat] {
                let w = CGMutablePath(); w.move(to: p(x, 17)); w.addCurve(to: p(x, 4), control1: p(x - 5, 13), control2: p(x + 5, 8))
                ink(pen, w, 2.4, 0xB9BFCC, edge: 2.4)
            }
            let handle = CGMutablePath(); handle.addEllipse(in: CGRect(x: 30, y: 24, width: 12, height: 12))
            ink(pen, handle, 3.4, 0xE8664A, edge: 3)
            let mug = CGMutablePath(); mug.move(to: p(9, 20)); mug.addLine(to: p(35, 20)); mug.addLine(to: p(33, 40))
            mug.addQuadCurve(to: p(11, 40), control: p(22, 44)); mug.closeSubpath()
            blob(pen, mug, 0xE8664A)
            pen.fill(BuddyPen.oval(22, 21.5, 12.5, 2.6), BuddyPen.rgb(0x6B3B22))
            pen.fill(BuddyPen.box(14, 26, 3.2, 10, 1.6), BuddyPen.rgb(0xFFFFFF, 0.55))

        case .burp:
            // Bubbles from a full belly, and a little puff.
            let puff = cloud([(16, 31, 7.5), (24, 27, 7), (30, 33, 6)])
            c.setStrokeColor(BuddyPen.rgb(0xB0B6C4)); c.setLineWidth(2.4); c.addPath(puff); c.strokePath()
            pen.fill(puff, BuddyPen.rgb(0xF6F7FB))
            for (x, y, r) in [(33.0, 13.0, 6.0), (20.0, 10.0, 4.2), (40.0, 24.0, 3.4), (11.0, 19.0, 2.8)] as [(CGFloat, CGFloat, CGFloat)] {
                let b = BuddyPen.oval(x, y, r, r)
                c.setStrokeColor(BuddyPen.rgb(0x7FC8F0)); c.setLineWidth(2); c.addPath(b); c.strokePath()
                pen.fill(b, BuddyPen.rgb(0xDDF3FF, 0.7))
                pen.fill(BuddyPen.oval(x - r * 0.35, y - r * 0.35, r * 0.28, r * 0.28), BuddyPen.rgb(0xFFFFFF))
            }

        case .sun:
            // A warm little sun to lie under.
            for i in 0..<8 {
                let a = CGFloat(i) / 8 * 2 * .pi, ray = CGMutablePath()
                ray.move(to: p(24 + cos(a) * 13.5, 24 + sin(a) * 13.5)); ray.addLine(to: p(24 + cos(a) * 20, 24 + sin(a) * 20))
                ink(pen, ray, 3.2, 0xFFA41B, edge: 2.6)
            }
            blob(pen, BuddyPen.oval(24, 24, 10.5, 10.5), 0xFFC93C)
            pen.fill(BuddyPen.oval(20.5, 20.5, 3.4, 2.6, turn: -30), BuddyPen.rgb(0xFFFFFF, 0.6))

        case .cookie(let bites):
            let whole = BuddyPen.oval(24, 25, 16.5, 16.5)
            let gone = CGMutablePath()
            let bites = max(0, min(3, bites))
            if bites < 3 {
                for i in 0..<bites {
                    let a = (-35 + CGFloat(i) * 38) * .pi / 180
                    for (k, r) in [(0.0, 7.0), (-0.28, 5.0), (0.28, 5.0)] as [(CGFloat, CGFloat)] {
                        gone.addEllipse(in: CGRect(x: 24 + cos(a + k) * 16.5 - r, y: 25 + sin(a + k) * 16.5 - r, width: 2 * r, height: 2 * r))
                    }
                }
                // Drawn whole, then the bites are cut out of it.
                c.beginTransparencyLayer(auxiliaryInfo: nil)
                c.setStrokeColor(BuddyPen.rgb(0xFFFFFF, 0.95)); c.setLineWidth(3); c.addPath(whole); c.strokePath()
                pen.fill(whole, BuddyPen.rgb(0xC98B4E))
                pen.fill(BuddyPen.oval(23, 23.5, 13.5, 13.5), BuddyPen.rgb(0xE0A867))
                for (x, y, r) in [(17.0, 18.0, 2.6), (29.0, 16.0, 2.2), (31.0, 29.0, 2.8), (19.0, 31.0, 2.3), (25.0, 24.0, 1.9), (12.5, 25.5, 1.7), (36.0, 21.5, 1.6)] as [(CGFloat, CGFloat, CGFloat)] {
                    pen.fill(BuddyPen.oval(x, y, r, r * 0.85), BuddyPen.rgb(0x5A3418))
                }
                // A darker edge where it was bitten, then the bites themselves.
                pen.inside(whole) { c.setStrokeColor(BuddyPen.rgb(0xA8713A)); c.setLineWidth(3.2); c.addPath(gone); c.strokePath() }
                c.setBlendMode(.clear); c.addPath(gone); c.fillPath(); c.setBlendMode(.normal)
                c.endTransparencyLayer()
            } else {
                for (x, y, r) in [(14.0, 34.0, 3.6), (24.0, 38.0, 2.6), (32.5, 33.0, 3.2), (20.0, 28.5, 2.0), (36.0, 40.0, 2.0), (10.0, 41.0, 1.8), (27.0, 30.0, 1.6)] as [(CGFloat, CGFloat, CGFloat)] {
                    blob(pen, BuddyPen.oval(x, y, r, r * 0.8, turn: x * 7), 0xD69A5A, rim: 1.8)
                }
            }
        }
    }
}
