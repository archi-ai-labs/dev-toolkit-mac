import AppKit

/// The things on the stage of a holiday scene, drawn with paths in the buddy's own style. Each is drawn once as a picture
/// and then only moved, so a scene costs little while it plays.
enum HolidayArt: Hashable {
    /// The buddy's own hand on the scene's side: drawn by its character, not from here.
    case arm
    /// A soft shadow on the floor, this wide; warm light; rays of light going up.
    case ground(Int), glow, rays
    case twinkle(Int), flake(Int)
    /// The present: its box in one of three papers, open inside, the lid, the bow, the ribbon once it is undone.
    case box(Int), boxBack(Int), lid(Int), bow(Int), ribbon(Int)
    /// What was in the box.
    case globe, ginger, teddy, cocoa, mini(BuddyLook)
    case tree, bulb(Int, lit: Bool), star
    /// New Year: a firework fully open, its flash, the stick that throws sparks, the big number counting down, the year's digits.
    case bloom(Int), flash, sparkler, count(Int), digit(Int)
    /// Lunar New Year: a branch in a vase, its buds, blossoms and petals (peach or apricot), a red envelope.
    case vase, branch, bud(Int), blossom(Int), petal(Int), envelope
    /// Mid-Autumn: the moon, its halo, a cloud, a plate of mooncakes, the stick, the star lantern hanging from it, its light.
    case moon, halo, cloud, cakes, stick, lantern(Int, lit: Bool), shine

    /// What the present holds: five things in turn, the last a tiny copy of the buddy itself.
    static func present(_ i: Int, _ look: BuddyLook) -> HolidayArt { [.globe, .teddy, .cocoa, .mini(look), .ginger][((i % 5) + 5) % 5] }

    /// Looks one way, so it is flipped when the scene is.
    var mirrors: Bool { switch self { case .ribbon, .branch, .stick, .cakes: true; default: false } }
    /// Light has no shadow.
    private var shadow: Bool { switch self { case .glow, .rays, .ground, .bulb, .twinkle, .bloom, .flash, .halo, .shine, .lantern(_, lit: true): false; default: true } }

    /// The room it needs around its anchor, in canvas units, y down.
    var box: CGRect {
        switch self {
        case .arm: CGRect(x: -100, y: -80, width: 400, height: 300)
        case .ground(let w): CGRect(x: -CGFloat(w) / 2 - 4, y: -8, width: CGFloat(w) + 8, height: 16)
        case .glow: CGRect(x: -52, y: -52, width: 104, height: 104)
        case .rays: CGRect(x: -48, y: -84, width: 96, height: 88)
        case .twinkle: CGRect(x: -11, y: -11, width: 22, height: 22)
        case .flake: CGRect(x: -8, y: -8, width: 16, height: 16)
        case .box: CGRect(x: -36, y: -52, width: 72, height: 58)
        case .boxBack: CGRect(x: -36, y: -14, width: 72, height: 26)
        case .lid: CGRect(x: -41, y: -20, width: 82, height: 28)
        case .bow: CGRect(x: -26, y: -20, width: 52, height: 40)
        case .ribbon: CGRect(x: -10, y: -10, width: 60, height: 60)
        case .globe, .ginger, .teddy, .cocoa, .mini: CGRect(x: -30, y: -56, width: 60, height: 62)
        case .tree: CGRect(x: -40, y: -104, width: 80, height: 110)
        case .bulb: CGRect(x: -11, y: -11, width: 22, height: 22)
        case .star: CGRect(x: -17, y: -17, width: 34, height: 34)
        case .bloom: CGRect(x: -41, y: -41, width: 82, height: 82)
        case .flash: CGRect(x: -30, y: -30, width: 60, height: 60)
        case .sparkler: CGRect(x: -6, y: -40, width: 12, height: 52)
        case .count: CGRect(x: -36, y: -44, width: 72, height: 88)
        case .digit: CGRect(x: -16, y: -40, width: 32, height: 46)
        case .vase: CGRect(x: -22, y: -42, width: 44, height: 46)
        case .branch: CGRect(x: -44, y: -100, width: 88, height: 112)
        case .bud: CGRect(x: -7, y: -7, width: 14, height: 14)
        case .blossom: CGRect(x: -14, y: -14, width: 28, height: 28)
        case .petal: CGRect(x: -6, y: -6, width: 12, height: 12)
        case .envelope: CGRect(x: -20, y: -52, width: 40, height: 60)
        case .moon: CGRect(x: -36, y: -36, width: 72, height: 72)
        case .halo: CGRect(x: -44, y: -44, width: 88, height: 88)
        case .cloud: CGRect(x: -34, y: -20, width: 68, height: 32)
        case .cakes: CGRect(x: -38, y: -30, width: 76, height: 36)
        case .stick: CGRect(x: -14, y: -46, width: 56, height: 60)
        case .lantern: CGRect(x: -28, y: -3, width: 56, height: 82)
        case .shine: CGRect(x: -38, y: -38, width: 76, height: 76)
        }
    }

    /// `scale`: pixels for one canvas unit.
    func picture(scale: CGFloat) -> CGImage? {
        let b = box
        guard self != .arm, let c = CGContext(data: nil, width: max(1, Int((b.width * scale).rounded(.up))), height: max(1, Int((b.height * scale).rounded(.up))), bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(c.height)); c.scaleBy(x: scale, y: -scale); c.translateBy(x: -b.minX, y: -b.minY)
        if shadow { c.setShadow(offset: CGSize(width: 0, height: -1 * scale), blur: 3 * scale, color: BuddyPen.rgb(0x000000, 0.28)); c.beginTransparencyLayer(auxiliaryInfo: nil) }
        draw(BuddyPen(c: c))
        if shadow { c.endTransparencyLayer() }
        return c.makeImage()
    }

    // MARK: Drawing

    private struct Paper { var top, bottom, print, ribbon, ribbonLow, inside: Int }
    private static let papers = [
        Paper(top: 0xEE5A5C, bottom: 0xB4232F, print: 0xFFC9BE, ribbon: 0xFFE7A8, ribbonLow: 0xE0A02F, inside: 0x6E121C),
        Paper(top: 0x3FB07C, bottom: 0x14694A, print: 0xC8F2D8, ribbon: 0xFFF6E3, ribbonLow: 0xE3BE85, inside: 0x0B3F2D),
        Paper(top: 0x6378E6, bottom: 0x303F9F, print: 0xCFD8FF, ribbon: 0xFFE1E6, ribbonLow: 0xF0859C, inside: 0x1B255F),
    ]
    /// Where the lights hang on the tree, from the middle of its foot; and how tall it is.
    static let bulbs: [CGPoint] = [(-20, -27), (-3, -22), (17, -29), (-12, -47), (9, -45), (-5, -65), (7, -70)].map { CGPoint(x: $0.0, y: $0.1) }
    static let treeTop: CGFloat = 92
    private static let bulbColours = [0xFFC93C, 0xFF6B6B, 0x6CC5FF, 0xFF9DE0]
    /// Where the blossoms sit on the branch, from the mouth of the vase; from the lowest up.
    static let blossoms: [(at: CGPoint, size: CGFloat, turn: CGFloat)] = [(-9, -17, 0.8, 10), (13, -25, 0.95, -20), (-19, -33, 1, 30), (28, -39, 0.85, 5), (0, -42, 1.05, -12), (-31, -47, 0.8, 50), (15, -54, 1, 22), (-13, -61, 0.95, -35), (31, -61, 0.72, 40), (4, -74, 0.95, 8), (-22, -78, 0.72, 0), (19, -80, 0.74, -25)].map { (CGPoint(x: $0.0, y: $0.1), $0.2, $0.3) }
    /// Light, deep, edge, heart, stamen.
    private static let flowers = [(0xFFD3E0, 0xF778A1, 0xC83E72, 0xC2255C, 0xFFD43B), (0xFFF2A6, 0xFFC61A, 0xCC8500, 0xD9730D, 0xE8590C)]
    /// From the hand to the end of the stick, and from there down to the heart of the lantern.
    static let stickTip = CGPoint(x: 34, y: -38), lanternDrop: CGFloat = 34
    /// The cellophane: the points in light and shade, the ring around the heart, the tassel.
    private static let lanterns = [(0xFF5A4F, 0xC81E2B, 0xFFD23F, 0xFFC21A), (0xFFC93C, 0xF08C00, 0xF0443E, 0xE5343F), (0x43C98A, 0x127A4E, 0xFFD23F, 0xFF6B6B)]
    /// From the hand to where a sparkler burns.
    static let sparklerTip: CGFloat = 33
    private static let fires: [(Int, Int, Int)] = [(0xFFB020, 0xE8590C, 0xFFE9A8), (0xFF6FA5, 0xC2255C, 0xFFD6E5), (0x4CC2FF, 0x1C6DD0, 0xD3F1FF), (0x5FD98B, 0x1E8E5A, 0xDDFBD2)]
    static let glints = [0xFFD24A, 0xFFF1B8, 0xFFA94D]

    private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private func hue(_ hex: Int, _ a: CGFloat = 1) -> CGColor { BuddyPen.rgb(hex, a) }
    private func edge(_ pen: BuddyPen, _ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        pen.c.setLineJoin(.round); pen.c.setLineCap(.round); pen.c.setStrokeColor(color); pen.c.setLineWidth(width); pen.c.addPath(path); pen.c.strokePath()
    }
    /// From one colour at the left to another at the right, over what is clipped.
    private func across(_ pen: BuddyPen, _ from: CGFloat, _ to: CGFloat, _ a: CGColor, _ b: CGColor) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [a, b] as CFArray, locations: [0, 1])!
        pen.c.drawLinearGradient(g, start: p(from, 0), end: p(to, 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    static func spark(_ r: CGFloat, waist: CGFloat = 0.2) -> CGPath {
        let s = CGMutablePath(), w = r * waist
        s.move(to: CGPoint(x: 0, y: -r))
        s.addQuadCurve(to: CGPoint(x: r, y: 0), control: CGPoint(x: w, y: -w)); s.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: w, y: w))
        s.addQuadCurve(to: CGPoint(x: -r, y: 0), control: CGPoint(x: -w, y: w)); s.addQuadCurve(to: CGPoint(x: 0, y: -r), control: CGPoint(x: -w, y: -w))
        s.closeSubpath()
        return s
    }
    /// A star with soft corners.
    static func fivePoints(_ outer: CGFloat, _ inner: CGFloat) -> CGPath {
        let s = CGMutablePath()
        let q = (0..<10).map { i -> CGPoint in let a = CGFloat(i) / 10 * 2 * .pi - .pi / 2, r = i % 2 == 0 ? outer : inner; return CGPoint(x: cos(a) * r, y: sin(a) * r) }
        s.move(to: CGPoint(x: (q[9].x + q[0].x) / 2, y: (q[9].y + q[0].y) / 2))
        for i in 0..<10 { s.addArc(tangent1End: q[i], tangent2End: q[(i + 1) % 10], radius: i % 2 == 0 ? outer * 0.13 : outer * 0.05) }
        s.closeSubpath()
        return s
    }

    private func draw(_ pen: BuddyPen) {
        let c = pen.c, white = { (a: CGFloat) in self.hue(0xFFFFFF, a) }
        switch self {
        case .arm: break
        case .ground(let w):
            c.saveGState(); c.scaleBy(x: 1, y: 0.13); pen.glow(0, 0, CGFloat(w) / 2 + 3, hue(0x000000, 0.42)); c.restoreGState()
        case .glow:
            pen.glow(0, 0, 51, hue(0xFFD36B, 0.75)); pen.glow(0, 0, 26, hue(0xFFF6D6, 0.85))
        case .rays:
            for (a, w, h) in [(-34.0, 9.0, 60.0), (-17, 12, 74), (0, 13, 82), (18, 11, 72), (35, 9, 58)] as [(CGFloat, CGFloat, CGFloat)] {
                pen.turned(a, around: 0, 0) {
                    let ray = CGMutablePath(); ray.move(to: p(-3, 0)); ray.addLine(to: p(-w, -h)); ray.addQuadCurve(to: p(w, -h), control: p(0, -h - 5)); ray.addLine(to: p(3, 0)); ray.closeSubpath()
                    pen.fade(ray, hue(0xFFE08A, 0), hue(0xFFE9AE, 0.62), lean: 0)
                }
            }
        case .twinkle(let i):
            let s = Self.spark(9.5)
            edge(pen, s, hue(0xB4690E, 0.55), 1.4)   // shows on a white wallpaper too
            pen.fill(s, hue(Self.glints[i % 3])); pen.fill(Self.spark(4), white(0.95))
        case .flake(let i):
            // Six arms with little branches, or a soft round flake.
            if i == 2 { pen.fill(BuddyPen.oval(0, 0, 3.6, 3.6), hue(0xFFFFFF)); pen.fill(BuddyPen.oval(0.8, 0.9, 2.4, 2.2), hue(0xDCEBFF)); return }
            let arms = CGMutablePath(), r: CGFloat = i == 0 ? 6.2 : 5
            for k in 0..<6 {
                let a = CGFloat(k) * .pi / 3
                func q(_ d: CGFloat, _ off: CGFloat) -> CGPoint { p(cos(a) * d - sin(a) * off, sin(a) * d + cos(a) * off) }
                arms.move(to: .zero); arms.addLine(to: q(r, 0))
                arms.move(to: q(r * 0.8, r * 0.28)); arms.addLine(to: q(r * 0.52, 0)); arms.addLine(to: q(r * 0.8, -r * 0.28))
            }
            edge(pen, arms, hue(0x86B4E8), 2.1); edge(pen, arms, hue(0xFFFFFF), 1.15)

        case .box(let w):
            let k = Self.papers[w % 3], face = BuddyPen.box(-31, -46, 62, 46, 5)
            pen.fade(face, hue(k.top), hue(k.bottom), lean: 0.3)
            pen.inside(face) {
                // The print on the paper: small stars, or dots, or stripes.
                for row in 0..<4 { for col in 0..<6 {
                    let x = CGFloat(col) * 12.4 - 31 + (row % 2 == 0 ? 3 : 9), y = CGFloat(row) * 11.5 - 38
                    c.saveGState(); c.translateBy(x: x, y: y)
                    switch w % 3 {
                    case 0: pen.fill(Self.spark(2.9, waist: 0.3), hue(k.print, 0.5))
                    case 1: pen.fill(BuddyPen.oval(0, 0, 1.5, 1.5), hue(k.print, 0.55))
                    default: pen.fill(Self.fivePoints(2.7, 1.25), hue(k.print, 0.5))
                    }
                    c.restoreGState()
                } }
                across(pen, 0, 34, hue(0x000000, 0), hue(0x000000, 0.24))
                // The shade under the lid.
                pen.fade(BuddyPen.box(-32, -46, 64, 9, 0), hue(0x000000, 0.34), hue(0x000000, 0), lean: 0)
                let band = BuddyPen.box(-6, -47, 12, 48, 0)
                pen.fade(band, hue(k.ribbon), hue(k.ribbonLow), lean: 0)
                pen.fill(BuddyPen.box(-6, -47, 1.3, 48, 0), hue(k.ribbonLow, 0.7)); pen.fill(BuddyPen.box(4.7, -47, 1.3, 48, 0), hue(k.ribbonLow))
                pen.fill(BuddyPen.box(-3, -47, 2, 48, 0), white(0.45))
                pen.fade(BuddyPen.box(-32, -46, 64, 7, 0), hue(0x000000, 0.26), hue(0x000000, 0), lean: 0)
                pen.line(p(-27.5, -35), p(-28, -22), p(-27.5, -7), 2.2, white(0.4), ends: 0.2)
            }
        case .boxBack(let w):
            // The far side of the open box, seen over its front, with the light on it.
            let k = Self.papers[w % 3], back = BuddyPen.box(-30, -8, 60, 16, 4)
            pen.fade(back, hue(k.inside), hue(k.bottom), lean: 0)
            pen.inside(back) { pen.glow(0, 6, 28, hue(0xFFE08A, 0.95)) }
            edge(pen, back, hue(k.top, 0.9), 1.3)
        case .lid(let w):
            let k = Self.papers[w % 3], top = BuddyPen.box(-35, -13, 70, 15, 4.5)
            pen.fade(top, hue(k.top), hue(k.bottom), lean: 0.2)
            pen.inside(top) {
                pen.fill(BuddyPen.box(-36, -13, 72, 4, 0), white(0.2))
                pen.fill(BuddyPen.box(-36, -0.6, 72, 3, 0), hue(0x000000, 0.16))
                pen.fade(BuddyPen.box(-7, -14, 14, 17, 0), hue(k.ribbon), hue(k.ribbonLow), lean: 0)
                pen.fill(BuddyPen.box(-3.4, -14, 2.2, 17, 0), white(0.5))
            }
            pen.line(p(-30, -10.4), p(-20, -11), p(-11, -10.6), 1.7, white(0.65), ends: 0.2)
        case .bow(let w):
            let k = Self.papers[w % 3]
            for s: CGFloat in [-1, 1] {
                // A tail, then the loop with the shade inside it.
                let tail = CGMutablePath(); tail.move(to: p(s * 1, 1)); tail.addQuadCurve(to: p(s * 15, 12), control: p(s * 9, 3)); tail.addLine(to: p(s * 11.5, 11.4)); tail.addLine(to: p(s * 9.5, 15)); tail.addQuadCurve(to: p(-s * 1, 4), control: p(s * 5, 8)); tail.closeSubpath()
                pen.fade(tail, hue(k.ribbon), hue(k.ribbonLow), lean: 0)
                let loop = CGMutablePath(); loop.move(to: p(0, 0)); loop.addCurve(to: p(s * 21, -13), control1: p(s * 5, -11), control2: p(s * 14, -19)); loop.addCurve(to: p(0, 2.5), control1: p(s * 26, -6), control2: p(s * 16, 6)); loop.closeSubpath()
                pen.fade(loop, hue(k.ribbon), hue(k.ribbonLow), lean: 0)
                edge(pen, loop, hue(k.ribbonLow), 0.9)
                let hole = CGMutablePath(); hole.move(to: p(s * 6, -2.5)); hole.addCurve(to: p(s * 17.5, -9.5), control1: p(s * 9, -8), control2: p(s * 14, -11.5)); hole.addCurve(to: p(s * 6, -2.5), control1: p(s * 19, -5), control2: p(s * 12, -1)); hole.closeSubpath()
                pen.fade(hole, hue(k.ribbonLow), hue(k.bottom, 0.55), lean: 0)
                pen.line(p(s * 6, -7.5), p(s * 12, -13), p(s * 18, -13.6), 1.5, white(0.75), ends: 0.2)
            }
            let knot = BuddyPen.box(-5, -5.5, 10, 10, 3.6)
            pen.fade(knot, hue(k.ribbon), hue(k.ribbonLow), lean: 0); edge(pen, knot, hue(k.ribbonLow), 0.8)
            pen.fill(BuddyPen.oval(-1.6, -2.6, 1.7, 1.2), white(0.8))
        case .ribbon(let w):
            // A curl hanging from the hand (its anchor): the back of the ribbon is darker.
            let k = Self.papers[w % 3]
            pen.fill(BuddyPen.stroke(p(18, 13), p(28, 24), p(16, 34), p(26, 42), (5, 5.5, 2)), hue(k.ribbonLow))
            pen.fade(BuddyPen.stroke(p(0, 0), p(4, 14), p(16, 2), p(21, 16), (4.5, 6, 5)), hue(k.ribbon), hue(k.ribbonLow), lean: 0)
            pen.fade(BuddyPen.stroke(p(24, 31), p(18, 39), p(32, 38), p(38, 44), (5, 5, 2)), hue(k.ribbon), hue(k.ribbonLow), lean: 0)

        case .globe:
            // A snow globe: a pine and a red-roofed house under the snow.
            let glass = BuddyPen.oval(0, -28, 19.5, 19.5)
            pen.fade(glass, hue(0x5B8DE0), hue(0xD5E9FF), lean: 0.1)
            pen.inside(glass) {
                pen.fill(BuddyPen.oval(0, -8, 24, 9), hue(0xFFFFFF)); pen.fill(BuddyPen.oval(9, -11.5, 13, 5), hue(0xEDF5FF))
                pen.fill(BuddyPen.box(3, -22.5, 10, 9, 0.8), hue(0xFFE9C7)); pen.fill(BuddyPen.box(6.2, -18.5, 3.4, 5, 0.6), hue(0xFFB53C))
                let roof = CGMutablePath(); roof.addLines(between: [p(1, -21.6), p(8, -29), p(15, -21.6)]); roof.closeSubpath(); pen.fill(roof, hue(0xE04A4F))
                for (y, h, r) in [(-14.0, 11.0, 8.5), (-20, 10, 6.8), (-26, 9.5, 5)] as [(CGFloat, CGFloat, CGFloat)] {
                    let tier = CGMutablePath(); tier.move(to: p(-7, y - h)); tier.addLine(to: p(-7 + r, y)); tier.addQuadCurve(to: p(-7 - r, y), control: p(-7, y + 2)); tier.closeSubpath()
                    pen.fade(tier, hue(0x4CB57F), hue(0x1B7450), lean: 0)
                }
                for (x, y, r) in [(-12.0, -40.0, 1.3), (-2, -43, 1.1), (7, -37, 1.4), (13, -31, 1.1), (-15, -30, 1.2), (1, -34, 1.0), (15, -22, 1.1), (-13, -20, 1.0)] as [(CGFloat, CGFloat, CGFloat)] { pen.fill(BuddyPen.oval(x, y, r, r), hue(0xFFFFFF)) }
                pen.line(p(-15, -25), p(-14.5, -38), p(-4, -43.8), 2.6, white(0.8), ends: 0.2)
            }
            edge(pen, glass, white(0.9), 1.3)
            let stand = CGMutablePath(); stand.move(to: p(-14, -11)); stand.addLine(to: p(14, -11)); stand.addQuadCurve(to: p(18, 0), control: p(15, -4)); stand.addLine(to: p(-18, 0)); stand.addQuadCurve(to: p(-14, -11), control: p(-15, -4)); stand.closeSubpath()
            pen.fade(stand, hue(0xB9713F), hue(0x74401F)); pen.fill(BuddyPen.box(-15.4, -12.4, 30.8, 3.4, 1.7), hue(0xF0C15C)); pen.fill(BuddyPen.box(-5, -7.4, 10, 4.4, 1.4), hue(0xF0C15C))

        case .ginger:
            // A gingerbread man with white icing.
            var man = BuddyPen.oval(0, -38, 11.5, 11) as CGPath
            for q in [BuddyPen.stroke(p(-17, -23), p(-8, -25), p(8, -25), p(17, -23), (9.5, 10, 9.5)), BuddyPen.stroke(p(0, -28), p(0, -22), p(0, -18), p(0, -14), (15, 17, 15)),
                      BuddyPen.stroke(p(-2, -14), p(-5, -10), p(-7, -8), p(-9, -5), (11, 11, 10)), BuddyPen.stroke(p(2, -14), p(5, -10), p(7, -8), p(9, -5), (11, 11, 10))] { man = man.union(q) }
            pen.fade(man, hue(0xD99150), hue(0xA85C26)); edge(pen, man, hue(0x8A4519), 1.1)
            for s: CGFloat in [-1, 1] {
                for (a, m, b) in [(p(s * 16.5, -27), p(s * 14.2, -23), p(s * 16.5, -19)), (p(s * 5, -5), p(s * 9.4, -7.4), p(s * 13, -3))] { pen.line(a, m, b, 1.8, white(0.95), ends: 0.8) }
                pen.fill(BuddyPen.oval(s * 4.2, -39.5, 1.7, 2.1), hue(0x3B1E10)); pen.fill(BuddyPen.oval(s * 7.4, -35.4, 2, 1.3), hue(0xFF8F8F, 0.85))
            }
            pen.line(p(-4.2, -34.6), p(0, -31.4), p(4.2, -34.6), 1.7, white(0.95), ends: 0.8)
            for (y, h) in [(-24.0, 0xE5484D), (-17.5, 0x3FB07C)] as [(CGFloat, Int)] { pen.fill(BuddyPen.oval(0, y, 2.2, 2.2), hue(h)); pen.fill(BuddyPen.oval(-0.7, y - 0.7, 0.8, 0.6), white(0.8)) }
            pen.line(p(-7, -45), p(-1, -48), p(5, -46.6), 1.7, white(0.5), ends: 0.2)

        case .teddy:
            // A teddy bear sitting down, in a red scarf.
            for s: CGFloat in [-1, 1] {
                pen.fade(BuddyPen.oval(s * 10.5, -43.5, 5.6, 5.6), hue(0xC98A55), hue(0x9B5F31)); pen.fill(BuddyPen.oval(s * 10.5, -43, 3, 3), hue(0xF3CDA3))
                pen.fade(BuddyPen.oval(s * 13, -15, 4.8, 8, turn: s * 28), hue(0xC58450), hue(0x925629))
            }
            pen.fade(BuddyPen.oval(0, -12.5, 13, 13), hue(0xCB8B55), hue(0x9B5F31)); pen.fill(BuddyPen.oval(0, -10.5, 7.6, 8), hue(0xF3CDA3))
            for s: CGFloat in [-1, 1] { pen.fade(BuddyPen.oval(s * 11, -4.6, 7, 6.2), hue(0xD69A64), hue(0x9B5F31)); pen.fill(BuddyPen.oval(s * 11.6, -4, 3.9, 3.5), hue(0xF3CDA3)) }
            pen.fade(BuddyPen.oval(0, -33, 15, 13), hue(0xDDA26C), hue(0xB0713F))
            pen.fill(BuddyPen.oval(0, -28.6, 6.8, 5), hue(0xFBE3C5)); pen.fill(BuddyPen.oval(0, -31, 2.5, 1.8), hue(0x4A2A18)); pen.line(p(-2.8, -27.4), p(0, -25.6), p(2.8, -27.4), 1.2, hue(0x4A2A18), ends: 0.7)
            for s: CGFloat in [-1, 1] { pen.fill(BuddyPen.oval(s * 6.4, -34.5, 1.8, 2.1), hue(0x3B2114)); pen.fill(BuddyPen.oval(s * 6.4 - 0.6, -35.3, 0.7, 0.7), white(0.95)); pen.fill(BuddyPen.oval(s * 9.8, -30, 2.4, 1.5), hue(0xFF8F8F, 0.6)) }
            let tail = BuddyPen.stroke(p(6, -20), p(9, -16), p(8, -12), p(9.5, -8), (6, 6, 6)); pen.fade(tail, hue(0xEE5A5C), hue(0xB4232F))
            pen.fade(BuddyPen.stroke(p(-11, -22.6), p(-5, -18), p(5, -18), p(11, -22.6), (5, 6.4, 5)), hue(0xF26A6A), hue(0xC42F39)); pen.line(p(-8, -21), p(0, -19), p(8, -21), 1.2, white(0.55), ends: 0.4)
            pen.line(p(-9, -39), p(-5, -43), p(1, -43.8), 2, white(0.4), ends: 0.2)

        case .cocoa:
            // A mug of cocoa with marshmallows, a candy cane and steam.
            for (x, lean) in [(-7.0, -3.0), (3, 3)] as [(CGFloat, CGFloat)] {
                let s = BuddyPen.stroke(p(x, -34), p(x - 4, -40), p(x + 5 + lean, -45), p(x + lean, -52), (1.2, 3, 0.8)); edge(pen, s, hue(0x9CB3CC, 0.55), 1); pen.fill(s, white(0.9))
            }
            let hook = CGMutablePath(); hook.move(to: p(8, -24)); hook.addLine(to: p(12.4, -41)); hook.addCurve(to: p(23, -38), control1: p(14, -50), control2: p(25, -47))
            edge(pen, hook, hue(0xC42F39, 0.8), 5.6); edge(pen, hook, hue(0xFFFFFF), 4.4)
            c.saveGState(); c.addPath(hook.copy(strokingWithWidth: 4.4, lineCap: .round, lineJoin: .round, miterLimit: 4)); c.clip()
            for i in 0..<9 { let y = -24 - CGFloat(i) * 4.6; let b = CGMutablePath(); b.addLines(between: [p(4, y + 3), p(28, y - 5), p(28, y - 2.7), p(4, y + 5.3)]); b.closeSubpath(); pen.fill(b, hue(0xE5484D)) }
            c.restoreGState()
            let handle = CGMutablePath(); handle.addEllipse(in: CGRect(x: -26, y: -23.5, width: 15, height: 15)); edge(pen, handle, hue(0xA81F2B), 5); edge(pen, handle, hue(0xE5484D), 3.6)
            let mug = CGMutablePath(); mug.move(to: p(-17, -28)); mug.addLine(to: p(17, -28)); mug.addLine(to: p(15.6, -5)); mug.addQuadCurve(to: p(9, 0), control: p(15, 0)); mug.addLine(to: p(-9, 0)); mug.addQuadCurve(to: p(-15.6, -5), control: p(-15, 0)); mug.closeSubpath()
            pen.fade(mug, hue(0xF2696A), hue(0xB4232F))
            pen.inside(mug) {
                pen.fill(BuddyPen.box(-20, -17.5, 40, 9, 0), hue(0xFFF6EC))
                for i in 0..<5 { c.saveGState(); c.translateBy(x: CGFloat(i) * 8.2 - 16.4, y: -13); pen.fill(Self.spark(3, waist: 0.3), hue(0xD23A44)); c.restoreGState() }
                pen.line(p(-12.6, -24), p(-12, -14), p(-11, -4), 2.2, white(0.45), ends: 0.2)
            }
            pen.fill(BuddyPen.oval(0, -28, 17, 4.6), hue(0xFFF6EC)); pen.fill(BuddyPen.oval(0, -27.8, 14.8, 3.5), hue(0x6E3F25))
            for (x, y, a) in [(-7.0, -30.5, -12.0), (1, -29, 8), (-2.4, -33.4, 18)] as [(CGFloat, CGFloat, CGFloat)] { pen.turned(a, around: x, y) { pen.fade(BuddyPen.box(x - 3.8, y - 3, 7.6, 6, 2.1), hue(0xFFFFFF), hue(0xF1DDE0)) } }

        case .mini(let look):
            // A tiny copy of whoever opened it.
            guard let image = BuddyArt.portrait(look, .happy, scale: 3) else { return }
            let h: CGFloat = 54, w = h * BuddyArt.size.width / BuddyArt.size.height
            c.saveGState(); c.translateBy(x: -w / 2, y: 4); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); c.restoreGState()

        case .tree:
            // A small pine in a red pot: four tiers, snow along their edges, a garland.
            pen.fade(BuddyPen.box(-5, -18, 10, 14, 2), hue(0x9A6238), hue(0x6B3F20))
            let pot = CGMutablePath(); pot.move(to: p(-13, -12)); pot.addLine(to: p(13, -12)); pot.addLine(to: p(10, -1)); pot.addQuadCurve(to: p(-10, -1), control: p(0, 1.5)); pot.closeSubpath()
            pen.fade(pot, hue(0xEE5A5C), hue(0xA81F2B)); pen.fade(BuddyPen.box(-15, -14.5, 30, 5.4, 2.2), hue(0xFFE7A8), hue(0xE0A02F))
            for (y, h, r, dark) in [(-16.0, 32.0, 33.0, 0.0), (-34, 30, 27, 1), (-53, 27, 20.5, 2), (-70, 24, 13.5, 3)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                let tier = CGMutablePath()
                tier.move(to: p(0, y - h)); tier.addCurve(to: p(r, y - 1), control1: p(r * 0.22, y - h * 0.55), control2: p(r * 0.62, y - h * 0.2))
                // A scalloped lower edge.
                let n = 4, step = 2 * r / CGFloat(n)
                for i in 0..<n { let a = r - CGFloat(i) * step; tier.addQuadCurve(to: p(a - step, y - 1), control: p(a - step / 2, y + 6.5)) }
                tier.addCurve(to: p(0, y - h), control1: p(-r * 0.62, y - h * 0.2), control2: p(-r * 0.22, y - h * 0.55)); tier.closeSubpath()
                pen.fade(tier, hue(0x55C08A), hue(0x1A7550), lean: 0.2)
                pen.inside(tier) {
                    pen.fade(BuddyPen.box(-40, y - h, 80, h * 0.4, 0), hue(0x0A3B28, dark == 3 ? 0 : 0.5), hue(0x0A3B28, 0), lean: 0)   // the shade of the tier above
                    across(pen, 0, r, hue(0x0A3B28, 0), hue(0x0A3B28, 0.32))
                }
                // Snow lying on the left shoulder of each tier.
                pen.line(p(-r * 0.9, y - 3), p(-r * 0.55, y - h * 0.3), p(-r * 0.2, y - h * 0.62), 3.4, white(0.92), ends: 0.25)
            }
        case .bulb(let i, let lit):
            let h = Self.bulbColours[i % 4]
            if lit { pen.glow(0, 0, 10.5, hue(h, 0.85)); pen.fill(BuddyPen.oval(0, 0, 3.4, 3.4), hue(h)); pen.fill(BuddyPen.oval(0, 0, 1.9, 1.9), white(0.9)) }
            else { pen.fill(BuddyPen.oval(0, 0, 3.4, 3.4), hue(h)); pen.fill(BuddyPen.oval(0.6, 0.8, 2.6, 2.4), hue(0x000000, 0.14)); pen.fill(BuddyPen.oval(-1.1, -1.2, 1, 0.8), white(0.85)) }
        case .star:
            let s = Self.fivePoints(14, 6.4)
            pen.fade(s, hue(0xFFE88A), hue(0xF5A623)); edge(pen, s, hue(0xC97A10, 0.75), 1)
            pen.fill(Self.fivePoints(6.5, 3), hue(0xFFF7D1, 0.9))

        case .bloom(let i):
            // Two rings of streaks, thin at the heart and round at the tip, with a spark beyond every other one.
            let k = Self.fires[i % 4]
            func ring(_ n: Int, _ from: CGFloat, _ to: CGFloat, _ width: CGFloat, _ off: CGFloat, _ low: CGColor, _ high: CGColor) {
                for j in 0..<n { pen.turned(CGFloat(j) / CGFloat(n) * 360 + off, around: 0, 0) {
                    let long = to * (j % 2 == 0 ? 1 : 0.86)
                    pen.fade(BuddyPen.stroke(p(0, -long), p(0, -long * 0.8), p(0, -from * 1.6), p(0, -from), (width, width * 0.72, 0.5)), high, low, lean: 0)
                } }
            }
            ring(16, 11, 33, 3.4, 0, hue(k.1, 0.12), hue(k.1)); ring(16, 13, 32.4, 2, 0, hue(k.0, 0.3), hue(k.0))
            ring(10, 5, 18, 2.6, 18, hue(k.0, 0.1), hue(k.0))
            for j in 0..<16 { let a = CGFloat(j) / 16 * 2 * .pi - .pi / 2, r: CGFloat = j % 2 == 0 ? 32.4 : 27.8; pen.fill(BuddyPen.oval(cos(a) * r, sin(a) * r, 1.25, 1.25), hue(k.2)) }
            for j in 0..<8 { let a = (CGFloat(j) + 0.5) / 8 * 2 * .pi - .pi / 2; c.saveGState(); c.translateBy(x: cos(a) * 36.5, y: sin(a) * 36.5); pen.fill(Self.spark(3.4), hue(k.0)); c.restoreGState() }
        case .flash:
            pen.glow(0, 0, 29, hue(0xFFC94D, 0.7)); pen.glow(0, 0, 12, hue(0xFFFBEA, 0.95))
        case .sparkler:
            pen.fill(BuddyPen.stroke(p(0, 9), p(0, 2), p(0, -4), p(0, -14), (2.2, 2.2, 2)), hue(0x8D95A5))
            pen.fade(BuddyPen.stroke(p(0, -10), p(0, -18), p(0, -26), p(0, -33), (3.6, 4, 3.2)), hue(0xFFC857), hue(0x6D6470), lean: 0)
        case .count(let n): number(pen, n, 74, middle: true, hue(0xFF8A5C), hue(0xD6336C), hue(0x8E1F4B))
        case .vase:
            // White and blue, with a gold rim.
            let v = CGMutablePath(); v.move(to: p(-7, -34)); v.addCurve(to: p(-16, -15), control1: p(-7, -26), control2: p(-16, -25)); v.addCurve(to: p(-9, 0), control1: p(-16, -7), control2: p(-12, -2))
            v.addLine(to: p(9, 0)); v.addCurve(to: p(16, -15), control1: p(12, -2), control2: p(16, -7)); v.addCurve(to: p(7, -34), control1: p(16, -25), control2: p(7, -26)); v.closeSubpath()
            pen.fade(v, hue(0xFFFFFF), hue(0xD5E2F3), lean: 0.3)
            pen.inside(v) {
                let blue = hue(0x2F62B8)
                pen.line(p(-17, -23), p(0, -20.5), p(17, -23), 1.3, blue, ends: 1); pen.line(p(-17, -5), p(0, -2.5), p(17, -5), 1.3, blue, ends: 1)
                for i in -2...2 { c.saveGState(); c.translateBy(x: CGFloat(i) * 9, y: -12.6 + CGFloat(abs(i)) * -0.5)
                    if i % 2 == 0 { for j in 0..<5 { let a = CGFloat(j) / 5 * 2 * .pi - .pi / 2; pen.fill(BuddyPen.oval(cos(a) * 2.6, sin(a) * 2.6, 1.8, 1.8), blue) }; pen.fill(BuddyPen.oval(0, 0, 1.3, 1.3), hue(0xFFFFFF)) }
                    else { pen.fill(Self.spark(2.6, waist: 0.35), hue(0x6C97DB)) }
                    c.restoreGState() }
                across(pen, 2, 18, hue(0x1D3C73, 0), hue(0x1D3C73, 0.3))
                pen.line(p(-7.5, -27), p(-12.5, -21), p(-12, -12), 2.2, white(0.95), ends: 0.2)
            }
            edge(pen, v, hue(0x7F9CC9, 0.8), 0.8)
            pen.fade(BuddyPen.box(-9, -37, 18, 4.6, 2.3), hue(0xFFE08A), hue(0xD9930F), lean: 0)
        case .branch:
            // Dark twigs that turn at every knot, a few young leaves.
            func twig(_ q: [(CGFloat, CGFloat)], _ from: CGFloat, _ to: CGFloat) {
                for i in 0..<(q.count - 1) {
                    let k0 = CGFloat(i) / CGFloat(q.count - 1), k1 = CGFloat(i + 1) / CGFloat(q.count - 1), a = p(q[i].0, q[i].1), b = p(q[i + 1].0, q[i + 1].1)
                    let w0 = from + (to - from) * k0, w1 = from + (to - from) * k1, bend = CGFloat(i % 2 == 0 ? 1.6 : -1.6)
                    pen.fade(BuddyPen.stroke(a, p(a.x + (b.x - a.x) * 0.33 + bend, a.y + (b.y - a.y) * 0.33), p(a.x + (b.x - a.x) * 0.66 + bend, a.y + (b.y - a.y) * 0.66), b, (w0, (w0 + w1) / 2, w1)), hue(0x8A5A3C), hue(0x54321F))
                }
            }
            twig([(1, 8), (0, -14), (-4, -30), (0, -46), (-1, -62), (5, -76), (3, -88)], 5, 1.4)
            twig([(0, -10), (10, -22), (15, -34), (28, -40), (35, -50)], 3.4, 1.1); twig([(-3, -27), (-15, -32), (-23, -42), (-33, -48)], 3, 1.1)
            twig([(0, -46), (11, -52), (18, -60), (31, -63)], 2.6, 1); twig([(17, -58), (17, -70), (21, -84)], 1.9, 0.9)
            twig([(-1, -56), (-11, -61), (-16, -72), (-25, -82)], 2.4, 0.9); twig([(0, -8), (-7, -14), (-13, -18)], 2.4, 1)
            for (x, y, a) in [(35.0, -51.0, 35.0), (-34, -49, -55), (3, -89, 5), (21, -85, 25), (-26, -83, -40), (8, -33, 60), (-9, -52, -70)] as [(CGFloat, CGFloat, CGFloat)] { pen.turned(a, around: x, y) {
                let leaf = CGMutablePath(); leaf.move(to: p(x, y)); leaf.addQuadCurve(to: p(x, y - 9.5), control: p(x + 4.6, y - 4)); leaf.addQuadCurve(to: p(x, y), control: p(x - 4.6, y - 4)); leaf.closeSubpath()
                pen.fade(leaf, hue(0xA8E063), hue(0x4E9A2E))
            } }
        case .bud(let i):
            let k = Self.flowers[i % 2]
            pen.fade(BuddyPen.oval(0, -0.6, 3.7, 4.4), hue(k.0), hue(k.1)); pen.fill(BuddyPen.path("M -3.4 1 Q 0 5.6 3.4 1 Q 1.6 3 0 0.6 Q -1.6 3 -3.4 1 Z"), hue(0x5E9B3A)); pen.fill(BuddyPen.oval(-1.2, -2.2, 0.9, 1.3), white(0.7))
        case .blossom(let i):
            // Five round petals, each deeper toward the heart, and stamens.
            let k = Self.flowers[i % 2]
            for j in 0..<5 { pen.turned(CGFloat(j) * 72, around: 0, 0) {
                let q = CGMutablePath(); q.move(to: p(0, 0.5)); q.addCurve(to: p(0, -11), control1: p(-7.6, -3), control2: p(-6.6, -11.8)); q.addCurve(to: p(0, 0.5), control1: p(6.6, -11.8), control2: p(7.6, -3)); q.closeSubpath()
                pen.fade(q, hue(k.0), hue(k.1), lean: 0); edge(pen, q, hue(k.2, 0.45), 0.6)
                pen.fill(BuddyPen.oval(-1.8, -8.4, 1.5, 1), white(0.5))
            } }
            for j in 0..<10 { let a = CGFloat(j) / 10 * 2 * .pi + 0.3, r: CGFloat = j % 2 == 0 ? 4.9 : 3.6; pen.line(p(0, 0), p(cos(a) * r * 0.5, sin(a) * r * 0.5), p(cos(a) * r, sin(a) * r), 0.55, hue(k.3), ends: 1); pen.fill(BuddyPen.oval(cos(a) * r, sin(a) * r, 0.85, 0.85), hue(k.4)) }
            pen.fill(BuddyPen.oval(0, 0, 1.6, 1.6), hue(k.3))
        case .petal(let i):
            let k = Self.flowers[i % 2], q = CGMutablePath(); q.move(to: p(0, 4)); q.addCurve(to: p(0, -3.6), control1: p(-5, 1), control2: p(-3.6, -5)); q.addCurve(to: p(0, 4), control1: p(3.6, -5), control2: p(5, 1)); q.closeSubpath()
            pen.fade(q, hue(k.0), hue(k.1)); edge(pen, q, hue(k.2, 0.5), 0.5)
        case .envelope:
            // Red paper with a gold edge, its flap, and a gold blossom on a round seal.
            let e = BuddyPen.box(-16, -46, 32, 47, 3.6)
            pen.fade(e, hue(0xF24A4A), hue(0xB3121F), lean: 0.4)
            pen.inside(e) {
                for y in 0..<8 { for x in 0..<5 { c.saveGState(); c.translateBy(x: CGFloat(x) * 8 - 16 + (y % 2 == 0 ? 0 : 4), y: CGFloat(y) * 6.6 - 45); pen.fill(Self.spark(1.7, waist: 0.35), hue(0xFFB36B, 0.4)); c.restoreGState() } }
                let flap = CGMutablePath(); flap.move(to: p(-17, -47)); flap.addLine(to: p(17, -47)); flap.addLine(to: p(17, -39)); flap.addQuadCurve(to: p(-17, -39), control: p(0, -25)); flap.closeSubpath()
                pen.fill(BuddyPen.path("M -17 -38 Q 0 -23.6 17 -38 L 17 -35.6 Q 0 -21 -17 -35.6 Z"), hue(0x5C0710, 0.4))
                pen.fade(flap, hue(0xFF6A5E), hue(0xCF2230)); pen.line(p(-17, -39), p(0, -25), p(17, -39), 1.2, hue(0xFFD36B), ends: 1)
            }
            edge(pen, BuddyPen.box(-14.4, -44.4, 28.8, 43.8, 2.4), hue(0xFFD36B, 0.95), 0.9)
            pen.fade(BuddyPen.oval(0, -19, 8.8, 8.8), hue(0xFFEDB0), hue(0xE69A13)); edge(pen, BuddyPen.oval(0, -19, 8.8, 8.8), hue(0xA86A08), 0.7)
            for j in 0..<5 { let a = CGFloat(j) / 5 * 2 * .pi - .pi / 2; pen.fill(BuddyPen.oval(cos(a) * 3.5, -19 + sin(a) * 3.5, 2.3, 2.3), hue(0xD3212E)) }
            pen.fill(BuddyPen.oval(0, -19, 1.6, 1.6), hue(0xFFEDB0))
            pen.line(p(-12.4, -36), p(-12.8, -24), p(-12.4, -10), 1.6, white(0.35), ends: 0.2)
        case .moon:
            let m = BuddyPen.oval(0, 0, 32, 32)
            pen.fade(m, hue(0xFFF6CF), hue(0xFFD25E), lean: 0.3)
            pen.inside(m) {
                for (x, y, rx, ry, a) in [(-11.0, -9.0, 8.5, 7.0, 0.3), (9, 4, 10.5, 8, 0.26), (-9, 14, 6.5, 5, 0.26), (14, -14, 5, 4.2, 0.24), (-21, 4, 3.6, 3.2, 0.24), (4, 22, 4.4, 3, 0.22), (1, -21, 3.2, 2.4, 0.2)] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] { pen.fill(BuddyPen.oval(x, y, rx, ry, turn: 18), hue(0xE5A92F, a)) }
                pen.glow(-14, -16, 24, white(0.55)); across(pen, 6, 34, hue(0xD98A0B, 0), hue(0xD98A0B, 0.28))
            }
            edge(pen, m, hue(0xE09A1A, 0.6), 0.9)
        case .halo:
            pen.glow(0, 0, 43, hue(0xFFD86B, 0.8))
        case .cloud:
            var puff = BuddyPen.box(-29, -5, 58, 12, 6) as CGPath
            for (x, y, r) in [(-14.0, -4.0, 8.5), (0, -8, 10.5), (14, -4, 8)] as [(CGFloat, CGFloat, CGFloat)] { puff = puff.union(BuddyPen.oval(x, y, r, r)) }
            pen.fade(puff, hue(0xFFFFFF), hue(0xCBDCF6)); edge(pen, puff, hue(0x9DB6DE, 0.6), 0.8)
            pen.line(p(-7, -13), p(-1, -17), p(6, -14.6), 1.7, white(0.95), ends: 0.2)
        case .cakes:
            // Two whole ones and one with a slice cut out, its yolk like a small moon, on a blue-rimmed plate.
            func cake(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
                let h = w * 0.42, side = CGMutablePath(); side.move(to: p(x - w / 2, y - h)); side.addLine(to: p(x - w / 2, y - 3)); side.addQuadCurve(to: p(x + w / 2, y - 3), control: p(x, y + 3.6)); side.addLine(to: p(x + w / 2, y - h)); side.closeSubpath()
                pen.fade(side, hue(0xE09A45), hue(0x9A5518))
                pen.inside(side) { for i in 0..<7 { let u = x - w / 2 + CGFloat(i) * w / 6; pen.line(p(u, y - h), p(u, y - h / 2), p(u, y + 2), 1.1, hue(0x7A3F0F, 0.5), ends: 1) } }
                let top = BuddyPen.oval(x, y - h, w / 2, w * 0.19)
                pen.fade(top, hue(0xFFCF85), hue(0xDD9440)); edge(pen, top, hue(0x9A5518, 0.8), 0.7)
                for j in 0..<6 { let a = CGFloat(j) / 6 * 2 * .pi; pen.fill(BuddyPen.oval(x + cos(a) * w * 0.24, y - h + sin(a) * w * 0.09, w * 0.09, w * 0.038), hue(0xB56A20, 0.75)) }
                pen.fill(BuddyPen.oval(x, y - h, w * 0.1, w * 0.045), hue(0xB56A20, 0.8))
            }
            cake(-1, -10.5, 24)
            let plate = CGMutablePath(); plate.move(to: p(-34, -6)); plate.addQuadCurve(to: p(-14, 0.5), control: p(-28, 0.5)); plate.addLine(to: p(14, 0.5)); plate.addQuadCurve(to: p(34, -6), control: p(28, 0.5)); plate.closeSubpath()
            pen.fade(plate, hue(0xFFFFFF), hue(0xC9D8EC)); let rim = BuddyPen.oval(0, -6, 34, 4.2); pen.fade(rim, hue(0xF3F8FF), hue(0xDCE7F5)); edge(pen, rim, hue(0x2F62B8), 1.1)
            cake(-15, -4.5, 25)
            // The slice, seen from its cut side.
            let cut = BuddyPen.box(4, -15, 22, 11, 2.2)
            pen.fade(cut, hue(0xE2A25A), hue(0xA9641F)); pen.fade(BuddyPen.box(5.8, -13, 18.4, 7.6, 1.8), hue(0x8A4B26), hue(0x5E2E14))
            pen.fade(BuddyPen.oval(15, -9.2, 4, 3.6), hue(0xFFD25E), hue(0xF08C00)); pen.fill(BuddyPen.oval(13.8, -10.3, 1.2, 0.8), white(0.7)); edge(pen, cut, hue(0x8A4A14, 0.8), 0.7)
        case .stick:
            pen.fade(BuddyPen.stroke(p(-8, 9), p(6, -7), p(20, -24), p(34, -38), (3.6, 3.2, 2.2)), hue(0xD9A066), hue(0x8F5B2E))
            pen.fill(BuddyPen.oval(34, -38, 1.9, 1.9), hue(0x8F5B2E))
        case .lantern(let i, let lit):
            // A five-pointed star of cellophane on a bamboo frame inside a ring, hung on a thread, with a tassel.
            let k = Self.lanterns[i % 3], y: CGFloat = 34, r: CGFloat = 20.5, inner = r * 0.44
            func q(_ j: Int, _ d: CGFloat) -> CGPoint { let a = CGFloat(j) / 10 * 2 * .pi - .pi / 2; return p(cos(a) * d, y + sin(a) * d) }
            if !lit {
                pen.line(p(0, 0), p(0.5, 6), p(0, y - r), 1, hue(0x7A5A3A), ends: 1)
                pen.fill(BuddyPen.stroke(p(0, y + r - 5), p(0, y + r), p(0, y + r + 3), p(0, y + r + 6), (1.2, 1.2, 1.2)), hue(k.3))
                pen.fill(BuddyPen.oval(0, y + r + 5.4, 2.7, 2.5), hue(k.2))
                for s in -2...2 { let d = CGFloat(s); pen.fill(BuddyPen.stroke(p(d * 0.8, y + r + 7), p(d * 1.1, y + r + 11), p(d * 1.6, y + r + 14), p(d * 1.8, y + r + 19 - abs(d)), (1.4, 1.5, 0.9)), hue(s % 2 == 0 ? k.3 : k.1)) }
                edge(pen, BuddyPen.oval(0, y, r, r), hue(k.1), 2.6); edge(pen, BuddyPen.oval(0, y, r, r), hue(k.2), 1.6)
            }
            for j in 0..<5 {
                // Each point has a light and a dark side: the paper is folded over the frame.
                for (s, h) in [(-1, k.0), (1, lit ? k.0 : k.1)] {
                    let half = CGMutablePath(); half.addLines(between: [p(0, y), q(j * 2, r), q((j * 2 + s + 10) % 10, inner)]); half.closeSubpath()
                    pen.fill(half, hue(h, lit && s > 0 ? 0.75 : 1))
                }
            }
            if lit {
                // The flame shows through the paper: brightest at the heart, the points keep their colour.
                let star = CGMutablePath(); star.addLines(between: (0..<10).map { q($0, $0 % 2 == 0 ? r : inner) }); star.closeSubpath()
                pen.inside(star) { pen.glow(0, y, 17, hue(0xFFE27A, 0.85)) }
                edge(pen, star, hue(0xFFF3C4), 1.3); pen.glow(0, y, 7.5, hue(0xFFFBE6, 0.95)); return
            }
            let star = CGMutablePath(); star.addLines(between: (0..<10).map { q($0, $0 % 2 == 0 ? r : inner) }); star.closeSubpath()
            edge(pen, star, hue(0xFFE7A8), 1.3)
            for j in 0..<5 { pen.line(p(0, y), q(j * 2, r * 0.5), q(j * 2, r), 0.7, hue(0xFFE7A8, 0.8), ends: 1) }
            pen.fade(BuddyPen.oval(0, y, 4.4, 4.4), hue(0xFFF0B0), hue(k.3)); edge(pen, BuddyPen.oval(0, y, 4.4, 4.4), hue(k.1, 0.7), 0.7)
        case .shine:
            pen.glow(0, 0, 37, hue(0xFFB347, 0.75)); pen.glow(0, 0, 20, hue(0xFFE9A8, 0.6))
        case .digit(let n): number(pen, n, 37, middle: false, hue(0xFFE48A), hue(0xF08C00), hue(0xA85B00))
        }
    }
    /// A plump number with a light upper edge. `middle`: around its anchor, else standing on it.
    private func number(_ pen: BuddyPen, _ n: Int, _ size: CGFloat, middle: Bool, _ top: CGColor, _ bottom: CGColor, _ line: CGColor) {
        let base = NSFont.systemFont(ofSize: size, weight: .black), font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        var ch = Array(String(n % 10).utf16), glyph: [CGGlyph] = [0]
        guard CTFontGetGlyphsForCharacters(font, &ch, &glyph, 1), let raw = CTFontCreatePathForGlyph(font, glyph[0], nil) else { return }
        let b = raw.boundingBoxOfPath
        var t = CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: -b.midX, y: middle ? -b.midY : -b.minY)
        guard let path = raw.copy(using: &t) else { return }
        edge(pen, path, line, size * 0.075); edge(pen, path, hue(0xFFFFFF), size * 0.03)
        pen.fade(path, top, bottom, lean: 0.1)
        pen.inside(path) {
            // Light along its upper left edges: the shape itself, pushed down and right, covers the rest.
            var shift = CGAffineTransform(translationX: size * 0.035, y: size * 0.045)
            guard let lower = path.copy(using: &shift) else { return }
            pen.fill(path.subtracting(lower), hue(0xFFFFFF, 0.6))
        }
    }
}

extension HolidayFrame {
    /// The buddy and the whole scene in one picture: for the tests and the design sheets. `size`: points, the buddy's window
    /// standing at `at` (its lower left corner, y up); `zoom` as in `BuddySize`.
    func picture(_ look: BuddyLook, side: CGFloat, size: CGSize, at: CGPoint, zoom: CGFloat, scale: CGFloat, day: BuddyDay? = nil, back: CGColor? = nil, buddy: Bool = true) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.interpolationQuality = .high
        if let back { c.setFillColor(back); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height)) }
        c.scaleBy(x: scale, y: scale); c.translateBy(x: at.x, y: at.y); c.scaleBy(x: zoom, y: zoom)
        let who = look.character, whole = CGRect(origin: .zero, size: BuddyArt.size)
        if buddy {
            var p = who.face(mood); p.taken = reach > 0.02 ? Double(side) : 0
            if reach > 0.02 { p.stretch = 0 }
            let body = BuddyArt.picture(scale: scale * zoom, look, shadow: true) { pen in
                who.drawBehind(pen); who.drawBody(pen, p); who.drawFace(pen, mood, p, [self.look, self.look], 0)
            }
            if let body { c.draw(body, in: whole) }
            if let day, let hat = BuddyArt.hat(day, BuddyArt.hatSize, scale: scale * zoom * 1.3) {
                let s = who.hat, at = BuddyArt.place(s.at)
                c.saveGState(); c.translateBy(x: at.x, y: at.y); c.rotate(by: -s.tilt * .pi / 180); c.scaleBy(x: s.scale, y: s.scale)
                c.draw(hat, in: CGRect(x: -BuddyArt.hatBrim.x, y: -BuddyArt.hatBrim.y, width: BuddyArt.hatSize.width, height: BuddyArt.hatSize.height)); c.restoreGState()
            }
        }
        for s in sprites {
            if s.art == .arm {
                if reach > 0.02, let arm = HolidayArt.arm(look, side: side, hand, reach, scale: scale * zoom) { c.draw(arm, in: HolidayArt.armFrame) }
                continue
            }
            guard let image = s.art.picture(scale: scale * zoom * BuddyArt.zoom) else { continue }
            let b = s.art.box, o = BuddyArt.place(CGPoint(x: s.x, y: s.y))
            c.saveGState(); c.setAlpha(s.alpha); c.translateBy(x: o.x, y: o.y); c.rotate(by: -s.turn * .pi / 180); c.scaleBy(x: s.sx * BuddyArt.zoom, y: s.sy * BuddyArt.zoom)
            c.draw(image, in: CGRect(x: b.minX, y: -b.maxY, width: b.width, height: b.height)); c.restoreGState()
        }
        return c.makeImage()
    }
}

extension HolidayArt {
    /// The piece the arm is drawn in, in window points: the window, and the room the hand reaches into on both sides.
    static let armFrame = CGRect(x: -64, y: 0, width: 292, height: 176)
    static func arm(_ look: BuddyLook, side: CGFloat, _ hand: CGPoint, _ reach: Double, scale: CGFloat) -> CGImage? {
        BuddyArt.picture(scale: scale, look, shadow: true, part: armFrame) { look.character.drawStageArm($0, side, to: hand, CGFloat(reach)) }
    }
}
