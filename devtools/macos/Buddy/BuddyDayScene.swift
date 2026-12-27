import SwiftUI

/// The landscape at the top of the card of today: a lake under mountains, in the light of the hour and the weather outside.
/// The day runs from left to right: the sun rises and sets on its path, then the moon takes it on, and what is to do hangs
/// on that path at its time. All of it is drawn; nothing moves by itself. The light and the path are in BuddyDayLight.swift.
struct DayScene: View {
    var minute: Int, code: Int?, beads: [(at: Int, done: Bool)]
    /// The next thing to do: its bead is the big one.
    var next: Int?
    var look: BuddyLook? = nil

    /// How much of the sky is under clouds, and what falls from them.
    private var cover: Double { switch code { case nil, 0: 0.12; case 1: 0.25; case 2: 0.5; default: 1 } }
    private var rains: Bool { code.map { (51...67).contains($0) || (80...82).contains($0) || $0 >= 95 } ?? false }
    private var snows: Bool { code.map { (71...77).contains($0) || $0 == 85 || $0 == 86 } ?? false }

    var body: some View {
        let cover = cover, rains = rains, snows = snows, fog = code == 45 || code == 48, minute = minute, beads = DayPath.beads(beads), next = next
        Canvas { c, s in
            c.scaleBy(x: s.width / DayPath.size.width, y: s.height / DayPath.size.height)
            let grey = cover >= 1 ? 1.0 : 0, l = DayLight(minute: minute, cloudy: grey)
            Self.sky(&c, l, minute, cover: cover)
            Self.clouds(&c, l, cover)
            Self.land(&c, l, minute, clear: 1 - grey, fog: fog)
            if rains { Self.rain(&c, l) }
            if snows { Self.snow(&c) }
            Self.path(&c, l, minute, beads, next)
        }
        .frame(width: DayPath.size.width, height: DayPath.size.height)
        .overlay(alignment: .topLeading) {
            if let look {   // the buddy itself, on the bank, in the light there is
                let l = DayLight(minute: minute, cloudy: cover >= 1 ? 1 : 0), x: CGFloat = 170, y = Self.browY(x) + 5, w: CGFloat = 30, h = w * BuddyArt.size.height / BuddyArt.size.width
                ZStack(alignment: .bottom) {
                    Ellipse().fill(l.ground.color(0.55)).frame(width: w * 0.72, height: 4).blur(radius: 1).offset(y: 1)
                    Portrait(look: look, width: w).colorMultiply(DayLight.Tint(0xFFFFFF).to(l.near.to(.init(0xFFFFFF), 0.3), 0.62 * l.night + 0.1).color())
                }
                .offset(x: x - w / 2, y: y - h)
            }
        }
    }

    // MARK: The layers, from the back

    private typealias Tint = DayLight.Tint
    /// The same "random" numbers every time.
    private nonisolated static func chance(_ i: Int, _ k: Int) -> CGFloat { let v = sin(Double(i) * 12.9898 + Double(k) * 78.233) * 43758.5453; return CGFloat(v - v.rounded(.down)) }
    private nonisolated static func down(_ colors: [(Color, CGFloat)], _ a: CGFloat, _ b: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: colors.map { .init(color: $0.0, location: $0.1) }), startPoint: CGPoint(x: 0, y: a), endPoint: CGPoint(x: 0, y: b))
    }
    private nonisolated static func glow(_ c: inout GraphicsContext, _ at: CGPoint, _ r: CGFloat, _ color: Color, _ alpha: Double) {
        c.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)),
               with: .radialGradient(Gradient(stops: [.init(color: color.opacity(alpha), location: 0), .init(color: color.opacity(alpha * 0.35), location: 0.35), .init(color: color.opacity(0), location: 1)]), center: at, startRadius: 0, endRadius: r))
    }

    private nonisolated static func sky(_ c: inout GraphicsContext, _ l: DayLight, _ minute: Int, cover: Double) {
        let w = DayPath.size.width, shore = DayPath.shore
        c.fill(Path(CGRect(origin: .zero, size: DayPath.size)), with: down([(l.top.color(), 0), (l.top.to(l.mid, 0.55).color(), 0.38), (l.mid.color(), 0.66), (l.low.color(), 1)], 0, shore))
        let clear = cover >= 1 ? 0.0 : 1.0, night = max(0, (l.night - 0.3) / 0.7) * clear
        if night > 0 {
            c.drawLayer { g in   // the Milky Way
                g.addFilter(.blur(radius: 7)); g.rotate(by: .degrees(-24))
                g.fill(Path(ellipseIn: CGRect(x: -10, y: 52, width: 210, height: 17)), with: .color(Color(red: 0.72, green: 0.72, blue: 1).opacity(0.2 * night)))
                g.fill(Path(ellipseIn: CGRect(x: 40, y: 56, width: 110, height: 7)), with: .color(Color(red: 1, green: 0.85, blue: 0.95).opacity(0.17 * night)))
            }
            for i in 0..<95 {
                let x = chance(i, 1) * w, y = pow(chance(i, 2), 1.25) * 68, k = chance(i, 3), r = k > 0.94 ? 0.95 : k > 0.75 ? 0.6 : 0.36
                c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color((chance(i, 4) > 0.8 ? Color(red: 1, green: 0.88, blue: 0.7) : .white).opacity((0.45 + 0.55 * k) * night)))
                if k > 0.94 { glow(&c, CGPoint(x: x, y: y), 3.4, .white, 0.4 * night) }
            }
        }
        let at = DayPath.point(minute), low = Double(max(0, 1 - (shore - at.y) / 46))
        if minute >= 345 && minute < 1092 {
            let warm = Tint(0xFFF6D8).to(Tint(0xFF8A3C), low), soft = clear > 0 ? 1.0 : 0.3
            c.drawLayer { g in
                g.blendMode = .screen
                glow(&g, at, 92, warm.color(), 0.5 * soft); glow(&g, at, 40, warm.color(), 0.6 * soft)
                // The light lies along the horizon when the sun is low.
                g.addFilter(.blur(radius: 8)); g.fill(Path(ellipseIn: CGRect(x: at.x - 90, y: shore - 16, width: 180, height: 18)), with: .color(Tint(0xFFB066).color(0.55 * low * soft)))
            }
            let r: CGFloat = 8.5 + 2 * low, box = CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)
            c.fill(Path(ellipseIn: box), with: .radialGradient(Gradient(colors: [.white.opacity(clear > 0 ? 1 : 0.65), Tint(0xFFE58A).to(Tint(0xFFC25E), low).color(clear > 0 ? 1 : 0.4)]), center: CGPoint(x: at.x - 1.5, y: at.y - 2), startRadius: 1, endRadius: r * 1.15))
        } else {
            c.drawLayer { g in g.blendMode = .screen; glow(&g, at, 58, Tint(0xAFC2FF).color(), 0.42 * max(clear, 0.35)); glow(&g, at, 22, Tint(0xE8EDFF).color(), 0.5 * max(clear, 0.3)) }
            let r: CGFloat = 8.5, disc = Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2))
            c.drawLayer { g in
                g.opacity = max(clear, 0.5); g.clip(to: disc)
                g.fill(disc, with: .radialGradient(Gradient(colors: [Tint(0xFFFDF2).color(), Tint(0xF1EBD8).color(), Tint(0xB9BBD0).color()]), center: CGPoint(x: at.x - 3, y: at.y - 3), startRadius: 1, endRadius: 15))
                for (x, y, k) in [(-3.4, -2.2, 2.3), (2.6, -3.8, 1.3), (1.6, 2.4, 2.7), (-3.2, 4.4, 1.2), (5.2, 0.8, 1.1)] as [(CGFloat, CGFloat, CGFloat)] {
                    g.fill(Path(ellipseIn: CGRect(x: at.x + x - k, y: at.y + y - k, width: k * 2, height: k * 2)), with: .color(Tint(0x9A9AB8).color(0.3)))
                }
            }
        }
    }

    /// One cloud: puffs in one shape, lit from above, with a shaded belly.
    private nonisolated static func cloud(_ c: inout GraphicsContext, _ l: DayLight, _ x: CGFloat, _ y: CGFloat, _ k: CGFloat, _ alpha: Double, _ seed: Int) {
        let n = 7
        var body = Path(), crown = Path()
        for i in 0..<n {
            let t = CGFloat(i) / CGFloat(n - 1), r = (3.2 + 6.4 * sin(t * .pi) + 2.2 * chance(seed, i)) * k, px = x + (t - 0.5) * 40 * k
            body.addEllipse(in: CGRect(x: px - r * 1.12, y: y - r * 1.3, width: r * 2.24, height: r * 1.95))
            crown.addEllipse(in: CGRect(x: px - r * 0.95, y: y - r * 1.38, width: r * 1.5, height: r * 1.15))
        }
        body.addRoundedRect(in: CGRect(x: x - 22 * k, y: y - 2.5 * k, width: 44 * k, height: 5.5 * k), cornerSize: CGSize(width: 2.7 * k, height: 2.7 * k))
        c.drawLayer { g in
            g.opacity = alpha; g.addFilter(.blur(radius: 0.7 * k))
            g.drawLayer { h in
                h.fill(body, with: down([(l.lit.color(), 0), (l.lit.to(l.shade, 0.45).color(), 0.55), (l.shade.color(), 1)], y - 11 * k, y + 5 * k))
                h.addFilter(.blur(radius: 1.6 * k)); h.fill(crown, with: .color(l.lit.color(0.75)))
            }
        }
    }
    private nonisolated static func clouds(_ c: inout GraphicsContext, _ l: DayLight, _ cover: Double) {
        c.drawLayer { g in   // high, thin ones
            g.addFilter(.blur(radius: 1.6))
            for (x, y, w, a) in [(118, 15, 74, 0.32), (150, 19, 58, 0.26), (30, 52, 70, 0.3), (176, 50, 66, 0.34), (92, 60, 80, 0.3)] as [(CGFloat, CGFloat, CGFloat, Double)] {
                g.fill(Path(ellipseIn: CGRect(x: x - w / 2, y: y, width: w, height: 1.9)), with: .color(l.lit.color(a)))
            }
        }
        let many: [(CGFloat, CGFloat, CGFloat)] = [(188, 60, 0.62), (38, 62, 0.5), (112, 34, 0.55), (160, 40, 0.8), (70, 24, 0.7), (205, 26, 0.85), (20, 34, 0.9), (118, 14, 1), (166, 10, 0.9), (56, 6, 1), (100, 54, 0.6)]
        let n = cover >= 1 ? many.count : cover >= 0.5 ? 4 : 2
        for (i, m) in many.prefix(n).enumerated() { cloud(&c, l, m.0, m.1, m.2, cover >= 1 ? 0.8 : 0.92 - 0.25 * l.night, i + 3) }
    }

    /// A ridge as points across the picture.
    private nonisolated static func ridge(_ p: [(CGFloat, CGFloat)], rough: CGFloat, seed: Int) -> [CGPoint] {
        var out: [CGPoint] = []
        for (a, b) in zip(p, p.dropFirst()) {
            let n = max(2, Int((b.0 - a.0) / 3.2))
            for i in 0..<n { let t = CGFloat(i) / CGFloat(n); out.append(CGPoint(x: a.0 + (b.0 - a.0) * t, y: a.1 + (b.1 - a.1) * t + (i == 0 ? 0 : (chance(seed + Int(a.0), i) - 0.5) * rough))) }
        }
        return out + [CGPoint(x: p.last!.0, y: p.last!.1)]
    }
    private nonisolated static func filled(_ r: [CGPoint], to y: CGFloat) -> Path {
        var p = Path(); p.move(to: CGPoint(x: r[0].x, y: y)); r.forEach { p.addLine(to: $0) }; p.addLine(to: CGPoint(x: r.last!.x, y: y)); p.closeSubpath(); return p
    }
    /// The side of a peak that is away from the light, with a broken edge down from the top.
    private nonisolated static func flank(_ x: CGFloat, _ y: CGFloat, _ base: CGFloat, _ reach: CGFloat, right: Bool, seed: Int) -> Path {
        var p = Path(); p.move(to: CGPoint(x: x, y: y)); let s: CGFloat = right ? 1 : -1
        for i in 1...6 { let t = CGFloat(i) / 6; p.addLine(to: CGPoint(x: x + s * (t * reach * 0.18 + (chance(seed, i) - 0.5) * 6 * t), y: y + (base - y) * t)) }
        p.addLine(to: CGPoint(x: x + s * reach, y: base)); p.closeSubpath(); return p
    }

    private nonisolated static func pine(_ c: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ h: CGFloat, _ color: Tint, _ edge: Tint, light right: Bool) {
        var p = Path(), side = Path(); let tiers = 5
        p.addRect(CGRect(x: x - h * 0.025, y: y - h * 0.15, width: h * 0.05, height: h * 0.15))
        for i in 0..<tiers {
            let t = CGFloat(i) / CGFloat(tiers), top = y - h + h * 0.8 * t, w = h * (0.085 + 0.17 * t), b = top + h * 0.29
            p.move(to: CGPoint(x: x, y: top)); p.addQuadCurve(to: CGPoint(x: x + w, y: b), control: CGPoint(x: x + w * 0.3, y: b - h * 0.08))
            p.addQuadCurve(to: CGPoint(x: x - w, y: b), control: CGPoint(x: x, y: b - h * 0.06)); p.addQuadCurve(to: CGPoint(x: x, y: top), control: CGPoint(x: x - w * 0.3, y: b - h * 0.08))
            let s: CGFloat = right ? 1 : -1
            side.move(to: CGPoint(x: x, y: top)); side.addQuadCurve(to: CGPoint(x: x + s * w, y: b), control: CGPoint(x: x + s * w * 0.3, y: b - h * 0.08))
            side.addQuadCurve(to: CGPoint(x: x + s * w * 0.35, y: b - h * 0.07), control: CGPoint(x: x + s * w * 0.6, y: b - h * 0.05)); side.closeSubpath()
        }
        c.fill(p, with: .color(color.color())); c.fill(side, with: .color(edge.color(0.55)))
    }

    private nonisolated static func land(_ c: inout GraphicsContext, _ l: DayLight, _ minute: Int, clear: Double, fog: Bool) {
        let w = DayPath.size.width, h = DayPath.size.height, shore = DayPath.shore, sun = DayPath.point(minute)
        // Three ranges, each nearer one darker and clearer; mist lies between them.
        let back = ridge([(-4, 66), (22, 52), (38, 59), (66, 43), (84, 55), (104, 47), (126, 60), (152, 41), (176, 57), (200, 48), (224, 60)], rough: 2.6, seed: 5)
        let front = ridge([(-4, 62), (16, 57), (44, 70), (74, 60), (98, 72), (128, 66), (150, 72), (184, 55), (206, 64), (224, 58)], rough: 2.2, seed: 11)
        func ranges(_ g: inout GraphicsContext) {
            g.fill(filled(back, to: shore), with: down([(l.far.color(), 0), (l.far.to(l.low, 0.75).color(), 1)], 42, shore))
            for (i, p) in [(22, 52, 18), (66, 43, 25), (104, 47, 20), (152, 41, 26), (200, 48, 22)].enumerated() {
                let x = CGFloat(p.0), y = CGFloat(p.1), right = sun.x < x
                g.drawLayer { k in
                    k.clip(to: filled(back, to: shore))
                    k.fill(flank(x, y, shore, CGFloat(p.2), right: right, seed: i + 20), with: down([(l.near.color(0.62), 0), (l.near.color(0), 1)], y, shore - 6))
                    // Snow on the tops, in the colour of the light.
                    var s = Path(); s.move(to: CGPoint(x: x, y: y - 2)); s.addLine(to: CGPoint(x: x + 7.5, y: y + 7)); s.addLine(to: CGPoint(x: x + 4, y: y + 5.6)); s.addLine(to: CGPoint(x: x + 1.5, y: y + 9)); s.addLine(to: CGPoint(x: x - 1.6, y: y + 5.8)); s.addLine(to: CGPoint(x: x - 4.2, y: y + 8.6)); s.addLine(to: CGPoint(x: x - 8, y: y + 7)); s.closeSubpath()
                    k.fill(s, with: .linearGradient(Gradient(colors: right ? [l.lit.color(0.95), l.shade.color(0.55)] : [l.shade.color(0.55), l.lit.color(0.95)]), startPoint: CGPoint(x: x - 2, y: y), endPoint: CGPoint(x: x + 3, y: y)))
                }
            }
            g.fill(Path(CGRect(x: 0, y: 56, width: w, height: shore - 56)), with: down([(l.low.color(0), 0), (l.low.color(fog ? 0.85 : 0.42), 1)], 56, shore))
            g.fill(filled(front, to: shore), with: down([(l.near.color(), 0), (l.near.to(l.low, 0.4).color(), 1)], 55, shore + 3))
            for (i, p) in [(16, 57, 20), (74, 60, 22), (184, 55, 24)].enumerated() {
                let x = CGFloat(p.0), y = CGFloat(p.1)
                g.drawLayer { k in k.clip(to: filled(front, to: shore)); k.fill(flank(x, y, shore, CGFloat(p.2), right: sun.x < x, seed: i + 40), with: down([(l.hill.color(0.5), 0), (l.hill.color(0), 1)], y, shore)) }
            }
            // The wood on the far shore.
            var wood = Path()
            for i in 0..<74 {
                let x = CGFloat(i) * 3.05 - 2, t = 3.2 + 4.6 * chance(i, 9) + 2.6 * abs(sin(CGFloat(i) * 0.17))
                wood.move(to: CGPoint(x: x - 1.9, y: shore + 0.6)); wood.addLine(to: CGPoint(x: x, y: shore - t)); wood.addLine(to: CGPoint(x: x + 1.9, y: shore + 0.6)); wood.closeSubpath()
            }
            g.fill(wood, with: down([(l.hill.to(l.near, 0.35).color(), 0), (l.hill.color(), 1)], shore - 9, shore))
            // A house by the water; its windows are lit in the evening.
            let x: CGFloat = 57, y = shore + 0.6
            g.fill(Path(CGRect(x: x, y: y - 5.6, width: 9.5, height: 5.6)), with: .color(Tint(0xE9D8C3).to(l.hill, 0.18 + 0.62 * l.night).color()))
            g.fill(Path(CGRect(x: x + 6.4, y: y - 5.6, width: 3.1, height: 5.6)), with: .color(l.ground.color(0.28)))
            var roof = Path(); roof.addLines([CGPoint(x: x - 1.3, y: y - 5.2), CGPoint(x: x + 1.8, y: y - 9.6), CGPoint(x: x + 8.4, y: y - 9.6), CGPoint(x: x + 10.8, y: y - 5.2)]); roof.closeSubpath()
            g.fill(roof, with: .color(Tint(0xB4533A).to(l.ground, 0.15 + 0.6 * l.night).color()))
            let lamp = max(l.night, clear < 1 ? 0.6 : 0), glass = l.near.to(Tint(0xFFD27A), lamp > 0.1 ? 1 : 0)
            for k in [1.4, 4.2] as [CGFloat] { g.fill(Path(CGRect(x: x + k, y: y - 4.1, width: 1.6, height: 1.9)), with: .color(glass.color())) }
            if lamp > 0.1 { g.blendMode = .screen; glow(&g, CGPoint(x: x + 3.6, y: y - 3), 11, Tint(0xFFB347).color(), 0.6 * lamp); g.blendMode = .normal }
        }
        c.drawLayer { ranges(&$0) }

        // The lake holds the sky and the hills upside down, a little darker.
        let water = Path(CGRect(x: 0, y: shore, width: w, height: h - shore))
        c.fill(water, with: down([(l.low.to(l.near, 0.18).color(), 0), (l.mid.to(l.near, 0.3).color(), 0.4), (l.top.to(l.ground, 0.3).color(), 1)], shore, h))
        c.drawLayer { g in
            g.clip(to: water); g.opacity = 0.6; g.addFilter(.blur(radius: 0.9))
            g.translateBy(x: 0, y: shore * 1.72); g.scaleBy(x: 1, y: -0.72); ranges(&g)
        }
        c.drawLayer { g in
            g.clip(to: water)
            for i in 0..<34 {   // ripples, wider as they come nearer
                let t = chance(i, 14), y = shore + 2 + t * 30, long = (6 + 20 * chance(i, 15)) * (0.5 + t)
                g.fill(Path(ellipseIn: CGRect(x: chance(i, 16) * w - long / 2, y: y, width: long, height: 0.35 + 0.4 * t)), with: .color((i % 3 == 0 ? l.ground : l.lit).color(i % 3 == 0 ? 0.16 : 0.3)))
            }
            let day = minute >= 345 && minute < 1092, gold = day ? Tint(0xFFF0C0).to(Tint(0xFFB45C), Double(max(0, 1 - (shore - sun.y) / 46))) : Tint(0xDCE4FF)
            g.blendMode = .screen
            for i in 0..<26 {   // the light on the water, under the sun or the moon
                let t = CGFloat(i) / 25, long = (3 + 13 * chance(i, 21)) * (0.55 + 0.75 * t)
                g.fill(Path(ellipseIn: CGRect(x: sun.x - long / 2 + (chance(i, 22) - 0.5) * 9 * (0.4 + t), y: shore + 0.8 + t * 32, width: long, height: 0.7 + 0.7 * t)), with: .color(gold.color((day ? 0.85 : 0.7) * Double(1 - t * 0.55) * max(clear, 0.15))))
            }
            if l.night > 0.4 { for i in 0..<6 { g.fill(Path(ellipseIn: CGRect(x: 59 - CGFloat(i % 2), y: shore + 1.5 + CGFloat(i) * 2, width: 4, height: 0.8)), with: .color(Tint(0xFFC060).color(0.6 * l.night * (1 - Double(i) / 7)))) } }
        }
        c.drawLayer { g in g.addFilter(.blur(radius: 2)); g.fill(Path(ellipseIn: CGRect(x: -20, y: shore - 2.4, width: 260, height: 4.6)), with: .color(l.low.color(fog ? 0.9 : 0.42))) }

        // This side of the water: two banks, pines on the left, room to sit on the right.
        let edge = l.hill.to(l.lit, 0.22), leaf = l.ground.to(l.hill, 0.25)
        var left = Path(); left.move(to: CGPoint(x: 0, y: 101)); left.addCurve(to: CGPoint(x: 112, y: h), control1: CGPoint(x: 34, y: 98), control2: CGPoint(x: 62, y: 121)); left.addLine(to: CGPoint(x: 0, y: h)); left.closeSubpath()
        c.fill(left, with: down([(l.hill.to(l.ground, 0.4).color(), 0), (l.ground.color(), 1)], 99, h))
        for (x, y, t) in [(30, 107, 25), (6, 106, 37), (43, 112, 17), (18, 112, 31)] as [(CGFloat, CGFloat, CGFloat)] { pine(&c, x, y, t, leaf, edge, light: sun.x > x) }
        let bank = Self.bank
        c.fill(bank, with: down([(l.hill.to(l.lit, 0.12).color(), 0), (l.hill.to(l.ground, 0.55).color(), 0.35), (l.ground.color(), 1)], 104, h))
        c.stroke(Self.brow, with: .color(l.lit.color(0.5 - 0.25 * l.night)), lineWidth: 0.7)
        for i in 0..<46 {   // grass on the brow, flowers further down
            let x = 100 + CGFloat(i) * 2.7, y = Self.browY(x), t = 1.6 + 2.6 * chance(i, 31), lean = (chance(i, 32) - 0.5) * 2.4
            var p = Path(); p.move(to: CGPoint(x: x, y: y + 1)); p.addQuadCurve(to: CGPoint(x: x + lean, y: y - t), control: CGPoint(x: x, y: y - t * 0.6))
            c.stroke(p, with: .color((i % 2 == 0 ? edge : leaf).color(0.9)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
            if i % 4 == 1 {
                let f = CGPoint(x: x, y: min(h - 2, y + 4 + 9 * chance(i, 33))), petal = [Tint(0xFFF3E0), Tint(0xF7C04A), Tint(0xF08A7A)][i / 4 % 3].to(l.ground, 0.72 * l.night)
                for a in 0..<5 { let u = Double(a) * 1.2566; c.fill(Path(ellipseIn: CGRect(x: f.x + cos(u) * 0.95 - 0.6, y: f.y + sin(u) * 0.95 - 0.6, width: 1.2, height: 1.2)), with: .color(petal.color())) }
                c.fill(Path(ellipseIn: CGRect(x: f.x - 0.5, y: f.y - 0.5, width: 1, height: 1)), with: .color(Tint(0xC98A1E).to(l.ground, 0.6 * l.night).color()))
            }
        }
    }
    /// The brow of the right bank: where the character sits.
    nonisolated static func browY(_ x: CGFloat) -> CGFloat { let t = min(max((x - 92) / 128, 0), 1); return 128 - 23 * sin(t * .pi * 0.56) }
    private nonisolated static let brow: Path = { var p = Path(); p.move(to: CGPoint(x: 92, y: 128)); for x in stride(from: 94.0, through: 222, by: 2) { p.addLine(to: CGPoint(x: x, y: browY(x))) }; return p }()
    private nonisolated static let bank: Path = { var p = brow; p.addLine(to: CGPoint(x: 222, y: 130)); p.closeSubpath(); return p }()

    private nonisolated static func rain(_ c: inout GraphicsContext, _ l: DayLight) {
        for i in 0..<80 {
            let near = chance(i, 43), x = chance(i, 41) * 236 - 4, y = chance(i, 42) * 118, t = 3 + 5 * near
            var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - t * 0.24, y: y + t))
            c.stroke(p, with: .color(.white.opacity(0.18 + 0.3 * near)), style: StrokeStyle(lineWidth: 0.4 + 0.4 * near, lineCap: .round))
        }
        for i in 0..<14 { let x = chance(i, 45) * 220, y = 84 + chance(i, 46) * 18; c.stroke(Path(ellipseIn: CGRect(x: x, y: y, width: 5, height: 1.5)), with: .color(.white.opacity(0.4)), lineWidth: 0.4) }
    }
    private nonisolated static func snow(_ c: inout GraphicsContext) {
        for i in 0..<90 { let r = 0.4 + 0.9 * chance(i, 53); c.fill(Path(ellipseIn: CGRect(x: chance(i, 51) * 220, y: chance(i, 52) * 126, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.55 + 0.4 * chance(i, 54)))) }
    }

    /// The way of the day, and what hangs on it.
    private nonisolated static func path(_ c: inout GraphicsContext, _ l: DayLight, _ minute: Int, _ beads: [(at: Int, done: Bool)], _ next: Int?) {
        func line(_ a: Int, _ b: Int) -> Path { var p = Path(); p.move(to: DayPath.point(a)); for m in stride(from: a, through: b, by: 10) { p.addLine(to: DayPath.point(m)) }; return p }
        let now = min(max(minute, DayPath.first), 1440)
        c.stroke(line(DayPath.first, 1440), with: .color(.white.opacity(0.62)), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [0.1, 3.6]))
        c.stroke(line(DayPath.first, now), with: .color(.white.opacity(0.8)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        for b in beads {
            let p = DayPath.point(b.at), big = b.at == next && !b.done, r: CGFloat = big ? 4.8 : 3.4
            func disc(_ k: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - k, y: p.y - k, width: k * 2, height: k * 2)) }
            if big { c.fill(disc(r + 3.2), with: .color(.white.opacity(0.35))) }
            c.drawLayer { g in g.addFilter(.shadow(color: Tint(0x0B1430).color(0.45), radius: 1.4, y: 0.6)); g.fill(disc(r + 0.9), with: .color(.white)) }
            if b.done {
                c.fill(disc(r), with: .color(Tint(0x2F8F57).color()))
                var t = Path(); t.move(to: CGPoint(x: p.x - 1.5, y: p.y + 0.1)); t.addLine(to: CGPoint(x: p.x - 0.4, y: p.y + 1.2)); t.addLine(to: CGPoint(x: p.x + 1.6, y: p.y - 1.2))
                c.stroke(t, with: .color(.white), style: StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round))
            } else if b.at <= minute { c.fill(disc(r), with: .color(Tint(0xE79A1C).color())) }
            else if big { c.fill(disc(r - 1.1), with: .color(Tint(0xC4512A).color())) }
        }
    }
}
