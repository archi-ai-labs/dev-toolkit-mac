import CoreGraphics
import Foundation

/// The characters the person can pick from. Drawn on BuddyPen's 200 × 200 canvas.
enum BuddyCharacter: String, CaseIterable {
    case screen, planet, sun, fluff, ghost, octopus, mochi, axolotl, cat, cactus, terminal, laptop
    /// The cat again, as a model in three dimensions (Buddy3D.swift). Everything else about it is the cat's.
    case cat3d
    /// Archi, a model as well (BuddyArchi.swift).
    case archi

    var name: String {
        switch self {
        case .screen: L("Screen", "Màn Hình")
        case .planet: L("Saturn", "Sao Thổ")
        case .sun: L("Sun", "Mặt Trời")
        case .fluff: L("Fluff", "Bông Xù")
        case .ghost: L("Ghost", "Ma Lười")
        case .octopus: L("Octopus", "Bạch Tuộc")
        case .mochi: L("Mochi", "Bánh Nếp")
        case .axolotl: L("Axolotl", "Kỳ Nhông")
        case .cat: L("Cat", "Mèo Mướp")
        case .cat3d: L("Cat 3D", "Mèo Mướp 3D")
        case .archi: "Archi"
        case .cactus: L("Cactus", "Xương Rồng")
        case .terminal: L("Terminal", "Cửa Sổ Lệnh")
        case .laptop: L("Laptop", "Máy Tính")
        }
    }

    /// How far round the colour wheel each of its colours is. The first is how it was drawn; the others are picked by eye.
    var turns: [CGFloat] {
        switch self {
        case .screen, .ghost: [0, 90, 180, 270]
        case .planet: [0, 125, 180, 270]
        case .sun: [0, 65, 180, 270]
        case .fluff: [0, 62, 125, 270]
        case .octopus: [0, 90, 180, 310]
        case .mochi: [0, 60, 180, 270]
        case .axolotl: [0, 160, 200, 300]
        case .cat, .cat3d: [0, 30, 200, 280]
        case .archi: [0, 60, 130, 215]
        case .cactus: [0, 40, 180, 300]
        case .terminal: [0, 90, 180, 270]
        case .laptop: [0, 60, 150, 300]
        }
    }

    /// Where the day's hat rests: the middle of its brim on the canvas, how much bigger than drawn, and how far it leans right
    /// (degrees). Chosen by eye for each character, so that it sits on the head, clear of the antenna, the rays and the leaf,
    /// and stays inside the window.
    var hat: (at: CGPoint, scale: CGFloat, tilt: CGFloat) {
        switch self {
        case .screen: (CGPoint(x: 138, y: 31), 1.2, 12)
        case .planet: (CGPoint(x: 96, y: 34), 1.2, 10)
        case .sun: (CGPoint(x: 102, y: 41), 1.2, 8)
        case .fluff: (CGPoint(x: 106, y: 31), 1.2, 10)
        case .ghost: (CGPoint(x: 124, y: 27), 1.2, 18)
        case .octopus: (CGPoint(x: 132, y: 27), 1.2, 18)
        case .mochi: (CGPoint(x: 148, y: 76), 1.2, 26)
        case .axolotl: (CGPoint(x: 112, y: 46), 1.15, 10)
        case .cat, .cat3d: (CGPoint(x: 100, y: 44), 1.05, 6)
        case .archi: (CGPoint(x: 100, y: 29), 1.05, 6)
        case .cactus: (CGPoint(x: 90, y: 30), 1.1, -8)
        case .terminal: (CGPoint(x: 134, y: 38), 1.15, 12)
        case .laptop: (CGPoint(x: 134, y: 38), 1.15, 12)
        }
    }

    /// Where the eyes are, on the canvas.
    var eyes: [CGPoint] {
        func pair(_ x: CGFloat, _ y: CGFloat, _ gap: CGFloat) -> [CGPoint] { [CGPoint(x: x - gap, y: y), CGPoint(x: x + gap, y: y)] }
        return switch self {
        case .screen: pair(100, 78, 27)
        case .planet: pair(100, 86, 21)
        case .sun: pair(100, 92, 21)
        case .fluff: pair(100, 96, 0)
        case .ghost: pair(102, 84, 19)
        case .octopus: pair(100, 88, 21)
        case .mochi: pair(100, 124, 20)
        case .axolotl: pair(100, 90, 27)
        case .cat, .cat3d: pair(100, 92, 28)
        case .archi: pair(100, 66, 16)
        case .cactus: pair(100, 78, 20)
        case .terminal: pair(100, 96, 24)
        case .laptop: pair(100, 78, 24)
        }
    }

    /// The piece of the window, in whole points, that holds eyes, brows, cheeks and mouth while awake.
    var faceFrame: CGRect {
        let y = eyes[0].y, a = BuddyArt.place(CGPoint(x: 43, y: y + 62)), b = BuddyArt.place(CGPoint(x: 157, y: y - 56))
        // On a grid of 4 points, so that it starts and ends on a whole pixel at every size.
        let x = (a.x / 4).rounded(.down) * 4, low = (a.y / 4).rounded(.down) * 4
        return CGRect(x: x, y: low, width: (b.x / 4).rounded(.up) * 4 - x, height: (b.y / 4).rounded(.up) * 4 - low)
    }

    /// The common mood, with this character's own manners.
    func face(_ mood: Mood) -> FaceParams {
        var p = FaceParams.of(mood)
        switch (self, mood) {
        case (.planet, .bored): p.lid = 0.36; p.mouthWidth = 16; p.mouthCurve = 3.5
        case (.sun, .bored): p.mouthWidth = 40; p.mouthCurve = 10
        case (.sun, .working): p.mouthWidth = 30; p.mouthCurve = 6
        case (.sun, .happy): p.mouthWidth = 36; p.mouthOpen = 6
        case (.fluff, .bored): p.lid = 0.2; p.mouthWidth = 24; p.mouthCurve = 3
        case (.fluff, .happy): p.mouthWidth = 32
        case (.ghost, .bored): p.mouthWidth = 9; p.mouthOpen = 2.6; p.mouthCurve = 0
        case (.octopus, .bored): p.lid = 0.46; p.browSkew = 5; p.mouthWidth = 18; p.mouthCurve = 3.5
        case (.octopus, .thinking): p.lid = 0.34
        case (.archi, .carried):   // no fun at all: it scowls and struggles
            p.lid = 0.34; p.lidTilt = -0.24; p.pupil = 0.9; p.browRaise = -4; p.browTilt = -0.36; p.mouthWidth = 19; p.mouthOpen = 1.4; p.mouthCurve = -5.5
        case (.archi, .bored): p.mouthWidth = 17; p.mouthCurve = -3.4; p.lidTilt = 0.16
        default: break
        }
        return p
    }

    // MARK: Body

    private func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private func mix(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k) }

    /// Where the right arm starts, hangs and reaches up to; the left one mirrors it. `arm` false: only hands, floating beside the body.
    private struct Limb {
        var arm = true
        var down: [CGPoint], up: [CGPoint]
        var widths: (CGFloat, CGFloat, CGFloat)
        var left: Int, right: Int
    }
    private var limb: Limb {
        switch self {
        case .screen: Limb(down: [at(168, 108), at(186, 110), at(190, 124), at(185, 143)], up: [at(168, 112), at(188, 112), at(193, 92), at(188, 74)], widths: (11, 11, 13), left: 0xF0673A, right: 0xD9502A)
        case .planet: Limb(arm: false, down: [], up: [], widths: (0, 0, 13), left: 0xFF9A7F, right: 0xF2687A)
        case .sun: Limb(arm: false, down: [], up: [], widths: (0, 0, 13), left: 0xFFD046, right: 0xFFAE27)
        case .fluff: Limb(down: [at(160, 122), at(174, 126), at(178, 138), at(172, 150)], up: [at(160, 116), at(178, 112), at(184, 96), at(182, 80)], widths: (15, 13, 10), left: 0x7B4FE0, right: 0x5F38C4)
        case .ghost: Limb(down: [at(148, 118), at(156, 122), at(156, 130), at(152, 138)], up: [at(148, 112), at(168, 108), at(178, 92), at(178, 72)], widths: (19, 16, 11), left: 0xF3EFFF, right: 0xD9D0F7)
        case .octopus: Limb(down: [at(142, 120), at(164, 146), at(186, 138), at(184, 114)], up: [at(142, 120), at(170, 138), at(194, 112), at(180, 84)], widths: (25, 17, 6), left: 0x1BB3C6, right: 0x14A0B6)
        case .mochi: Limb(down: [at(160, 150), at(168, 152), at(172, 156), at(174, 160)], up: [at(158, 134), at(180, 126), at(188, 112), at(186, 96)], widths: (17, 15, 13), left: 0xFFC1D2, right: 0xF59AB5)
        case .axolotl: Limb(down: [at(128, 136), at(138, 142), at(141, 150), at(139, 158)], up: [at(128, 134), at(146, 124), at(154, 110), at(152, 96)], widths: (12, 11, 10), left: 0xFFE4E7, right: 0xF4BCC4)
        case .cat, .cat3d: Limb(down: [at(130, 132), at(140, 138), at(143, 148), at(140, 158)], up: [at(130, 130), at(148, 120), at(156, 106), at(154, 92)], widths: (13, 12, 11), left: 0xFFC98A, right: 0xF2994A)
        case .archi: Limb(down: [at(130, 107), at(140, 113), at(143, 123), at(140, 134)], up: [at(130, 104), at(148, 100), at(158, 88), at(161, 74)], widths: (15, 14, 12), left: 0x7F99DC, right: 0x5C75BE)
        case .cactus: Limb(down: [at(144, 108), at(160, 108), at(168, 98), at(168, 82)], up: [at(144, 104), at(162, 94), at(170, 76), at(168, 58)], widths: (17, 16, 15), left: 0x86D672, right: 0x4BA95E)
        case .terminal: Limb(down: [at(170, 110), at(186, 114), at(190, 128), at(185, 146)], up: [at(170, 114), at(188, 114), at(193, 94), at(188, 76)], widths: (10, 10, 12), left: 0x6C7896, right: 0x4C5670)
        case .laptop: Limb(arm: false, down: [], up: [], widths: (0, 0, 13), left: 0xC8CED8, right: 0x98A2B0)
        }
    }

    /// Whether this arm is busy, and so drawn in front of the body by `drawProps`.
    static func busy(_ p: FaceParams, left: Bool) -> Bool { p.book > 0.02 || (!left && (p.scratch > 0.02 || p.glass > 0.02)) || p.taken == (left ? -1 : 1) }

    /// The ones that walk on legs; the others hop along.
    var legs: Bool { [.screen, .fluff, .octopus, .axolotl, .cat, .cat3d, .archi, .terminal].contains(self) }

    /// Drawn from a model that turns, not from flat shapes.
    var solid: Bool { self == .cat3d || self == .archi }
    /// The step of its movement, seconds after the mood began (Beat).
    func beat(_ mood: Mood, _ t: Double, quiet: Bool = false) -> Double {
        if self == .archi, !quiet, mood == .bored || mood == .curious { return Beat.idle(t) }
        return solid ? Beat.smooth(mood, t) : Beat.at(mood, t)
    }

    /// What its own little acts do to its face.
    func mannered(_ mood: Mood, _ p: FaceParams, _ gaze: [CGVector], _ beat: Double) -> (FaceParams, [CGVector]) {
        self == .archi ? SolidArchi.manner(mood, p, gaze, beat) : (p, gaze)
    }

    /// Body and face in one: a solid character turns its head, so the two cannot be drawn apart. Without a graphics
    /// processor it falls back to the flat drawing.
    func drawWhole(_ pen: BuddyPen, _ mood: Mood, _ p: FaceParams, _ gaze: [CGVector], _ blink: Double, _ beat: Double = 0) {
        let (p, gaze) = mannered(mood, p, gaze, beat)
        if solid, let model = Buddy3D.model(self), model.draw(pen, self, mood, p, gaze, blink, beat) {
            if p.rest > 0.4 { snore(pen, CGFloat(p.rest)) }
            return
        }
        drawBody(pen, p)
        if p.away < 0.95 { drawFace(pen, mood, p, gaze, blink) }   // its back to you: no face
    }

    /// Where the right hand holds the bar, on the canvas.
    func barHand(_ p: FaceParams) -> CGPoint { at(100 + min(64, abs(limb.up[0].x - 100) - 2), barY - CGFloat(Self.hang(p)) + 1) }

    /// The arms that hang or are raised.
    private func arms(_ pen: BuddyPen, _ p: FaceParams) {
        if p.bar > 0.02 { return grip(pen, p) }
        let l = limb
        for side: CGFloat in [-1, 1] where !Self.busy(p, left: side < 0) {
            let k = CGFloat(max(0, min(1, p.arms + Double(side) * p.flail)))
            guard l.arm else {
                // Floating hands only show themselves when there is something to wave at.
                guard p.held > 0.02 else { continue }
                let c = at(100 + side * 86, 126 - 52 * k), a = CGFloat(min(1, p.held))
                pen.fill(BuddyPen.oval(c.x, c.y, 11.8, 11.8), pen.t(shade, a)); pen.fill(BuddyPen.oval(c.x, c.y, 10, 9.4), pen.t(side < 0 ? l.left : l.right, a))
                continue
            }
            let q = zip(l.down, l.up).map { d, u in let m = mix(d, u, k); return at(100 + side * (m.x - 100), m.y) }
            pen.fill(BuddyPen.stroke(q[0], q[1], q[2], q[3], l.widths), pen.t(side < 0 ? l.left : l.right))
        }
    }

    /// A leg or a foot: kicks around its hip while the buddy is carried, and steps while it walks.
    private func leg(_ pen: BuddyPen, _ p: FaceParams, _ side: CGFloat, hip: CGPoint, _ draw: () -> Void) {
        if p.held <= 0.02, p.walk > 0.02 {
            // One leg swings forward as the other goes back; the one coming forward is lifted off the ground.
            let w = CGFloat(min(1, p.walk)), s = CGFloat(p.stride)
            pen.c.saveGState(); pen.c.translateBy(x: 0, y: -max(0, side * s) * 5 * w)
            pen.turned(side * s * 17 * w, around: hip.x, hip.y, draw)
            pen.c.restoreGState()
            return
        }
        guard p.held > 0.02 else { return draw() }
        let kick = CGFloat(p.kick)
        pen.c.saveGState(); pen.c.translateBy(x: 0, y: -side * kick * 3)
        pen.turned(-side * 5 * CGFloat(p.held) + kick * 13, around: hip.x, hip.y, draw)
        pen.c.restoreGState()
    }

    /// Parts with a life of their own, behind the body.
    func drawBehind(_ pen: BuddyPen) {
        guard self == .sun else { return }
        for k in 0..<12 {
            pen.turned(CGFloat(k) * 30, around: 100, 100) {
                if k % 2 == 0 { pen.fade(BuddyPen.path("M81 50C88 34 93 20 97 11Q100 5 103 11C107 20 112 34 119 50Z"), pen.t(0xFFA62B), pen.t(0xFF7A1A), lean: 0) }
                else { pen.fade(BuddyPen.stroke(at(100, 22), at(100, 30), at(100, 38), at(100, 50), (9, 14, 17)), pen.t(0xFFC93C), pen.t(0xFFA51F), lean: 0) }
            }
        }
    }

    func drawBody(_ pen: BuddyPen, _ p: FaceParams) {
        let k = CGFloat(max(0, min(1, p.arms))), rest = CGFloat(max(0, min(1, p.rest)))
        let t = { (hex: Int) in pen.t(hex) }
        let white = { (a: CGFloat) in BuddyPen.rgb(0xFFFFFF, a) }
        switch self {
        case .screen:
            for x: CGFloat in [58, 120] { leg(pen, p, x < 100 ? -1 : 1, hip: at(x + 11, 156)) { pen.fade(BuddyPen.box(x, 152, 22, 34, 9), t(0xC9441F), t(0xF0673A)) } }
            arms(pen, p)
            pen.line(at(100, 36), at(98, 26), at(102, 18), 5, t(0xA97C4E), ends: 0.9)
            let lamp = BuddyPen.oval(102, 13, 8.5, 8.5)
            pen.fade(lamp, t(0xFF9266), t(0xEE4D20)); pen.fill(BuddyPen.oval(99.4, 10, 2.6, 2), white(0.8))
            pen.fade(BuddyPen.path("M54 34Q100 29 146 34Q170 37 173 60Q177 98 173 138Q170 162 146 165Q100 169 54 165Q30 162 27 138Q23 98 27 60Q30 37 54 34Z"), t(0xDDB88D), t(0xBF9263))
            pen.fade(BuddyPen.path("M54 33Q100 28 146 33Q169 36 172 58Q175 94 172 130Q169 153 146 156Q100 160 54 156Q31 153 28 130Q25 94 28 58Q31 36 54 33Z"), t(0xFFF1DA), t(0xF3D3A7))
            pen.line(at(44, 41), at(100, 34.5), at(140, 39), 3, white(0.85), ends: 0.2)
            // Screen: a soft frame, dark glass with bulging sides, a reflection.
            let glass = BuddyPen.path("M58 49Q100 45 142 49Q157 51 158 66Q160 90 158 112Q157 128 142 130Q100 134 58 130Q43 128 42 112Q40 90 42 66Q43 51 58 49Z")
            pen.c.setStrokeColor(t(0xCDA274)); pen.c.setLineWidth(6); pen.c.addPath(glass); pen.c.strokePath()
            pen.fade(glass, BuddyPen.rgb(0x1D4740), BuddyPen.rgb(0x0C2320))
            pen.inside(glass) {
                pen.glow(100, 88, 66, BuddyPen.rgb(0x3FD693, 0.2))
                pen.fill("M40 44L92 44Q70 84 46 112L38 112Z", white(0.07))
            }
            for (i, hex) in [0x3AA6FF, 0xFF6A3D].enumerated() {
                let x = 124 + CGFloat(i) * 18
                pen.fill(BuddyPen.oval(x, 144.6, 6, 6), t(0xC79B6C)); pen.fill(BuddyPen.oval(x, 143.4, 5.6, 5.6), BuddyPen.rgb(hex)); pen.fill(BuddyPen.oval(x - 1.6, 141.4, 2, 1.5), white(0.75))
            }
            for (y, w) in [(140.0, 34.0), (147.5, 24.0)] { pen.fill(BuddyPen.box(46, y, w, 3.4, 2), t(0xD2AA7C)) }

        case .planet:
            let ball = BuddyPen.oval(100, 102, 66, 66)
            func ring(_ front: Bool) {
                pen.turned(-15, around: 100, 108) {
                    pen.c.saveGState()
                    pen.c.clip(to: front ? CGRect(x: -20, y: 108, width: 240, height: 80) : CGRect(x: -20, y: 40, width: 240, height: 68.4))
                    let hole = CGMutablePath(); hole.addPath(BuddyPen.oval(100, 108, 95, 29)); hole.addPath(BuddyPen.oval(100, 107, 77, 19))
                    pen.c.addPath(hole); pen.c.clip(using: .evenOdd)
                    pen.fade(BuddyPen.oval(100, 108, 95, 29), t(front ? 0xFFE39A : 0xD9A03C), t(front ? 0xF2AF3F : 0xE8B655), lean: 0.4)
                    let groove = CGMutablePath(); groove.addPath(BuddyPen.oval(100, 107.6, 87, 24.6)); groove.addPath(BuddyPen.oval(100, 107.4, 84.5, 23))
                    pen.c.addPath(groove); pen.c.setFillColor(t(0xC98527)); pen.c.setAlpha(0.65); pen.c.fillPath(using: .evenOdd)
                    pen.c.restoreGState()
                }
            }
            ring(false)
            pen.fade(ball, t(0xFFA483), t(0xF0576B))
            pen.inside(ball) {
                pen.turned(-15, around: 100, 102) {
                    pen.fill("M20 66Q100 84 180 66L180 54Q100 70 20 54Z", t(0xFFBE9B))
                    pen.fill("M20 144Q100 166 180 144L180 190L20 190Z", t(0xD63F63))
                    pen.fill("M20 134Q100 156 180 134L180 139Q100 161 20 139Z", pen.t(0xFF9A84, 0.75))
                    // The ring's shadow on the ball.
                    pen.fill("M20 118Q100 152 180 118L180 126Q100 162 20 126Z", pen.t(0xA82A50, 0.35))
                }
                pen.fill("M140 30C176 70 176 140 120 172L190 180L190 30Z", pen.t(0xA82A50, 0.2))
            }
            pen.fill(BuddyPen.oval(66, 56, 13, 6.5, turn: -38), white(0.6)); pen.fill(BuddyPen.oval(52, 73, 3.4, 2.6, turn: -50), white(0.5))
            ring(true)
            arms(pen, p)

        case .sun:
            let ball = BuddyPen.oval(100, 100, 61, 61)
            pen.fade(ball, t(0xFFE15A), t(0xFFB224))
            pen.inside(ball) {
                pen.fill("M34 112C48 158 140 172 166 92L176 170L30 176Z", pen.t(0xFF9A1F, 0.35))
                pen.line(at(50, 84), at(58, 54), at(88, 45.5), 5, white(0.75), ends: 0.2)
            }
            pen.fill(BuddyPen.oval(98, 44.6, 3, 2.2), white(0.75))
            arms(pen, p)

        case .fluff:
            for side: CGFloat in [-1, 1] {
                leg(pen, p, side, hip: at(100 + side * 22, 158)) {
                    pen.fill(BuddyPen.stroke(at(100 + side * 22, 158), at(100 + side * 22, 168), at(100 + side * 23, 174), at(100 + side * 24, 182), (13, 12, 11)), t(0x4A2A9E))
                    pen.fade(BuddyPen.oval(100 + side * 29, 185, 15, 8), t(0x6B45CC), t(0x43248F))
                }
                // Horns with two grooves.
                let horn = BuddyPen.stroke(at(100 + side * 30, 56), at(100 + side * 37, 42), at(100 + side * 48, 34), at(100 + side * 45, 17), (21, 15, 3))
                pen.fade(horn, t(0xFFE9AE), t(0xF2AE3C), lean: 0)
                pen.inside(horn) { for y: CGFloat in [33, 42] { pen.line(at(100 + side * 20, y + 5), at(100 + side * 42, y + 7), at(100 + side * 60, y - 4), 2.4, t(0xD98E22)) } }
            }
            pen.fade(Self.fur(inner: 60, outer: 81, tufts: 19, phase: 0), t(0x7B4FE0), t(0x4E2BAE), lean: 0)
            pen.fade(Self.fur(inner: 54, outer: 69, tufts: 16, phase: 0.2), t(0x9C74F7), t(0x6C43D6), lean: 0)
            pen.fade(BuddyPen.oval(100, 104, 53, 53), t(0xB190FF), t(0x7F56E6))
            for (x, y, s) in [(62.0, 126.0, 1.0), (138, 128, -1), (74, 142, 1), (126, 144, -1), (100, 150, 1)] {
                pen.line(at(x - 6 * s, y - 3), at(x - 1 * s, y + 6), at(x + 7 * s, y + 3), 3, t(0x6C43D6), ends: 0.15)
            }
            pen.line(at(66, 70), at(76, 57), at(92, 54), 4, white(0.4), ends: 0.2)
            arms(pen, p)

        case .ghost:
            let raised = k
            let sheet = BuddyPen.path("M44 100C42 48 70 18 104 18C142 18 162 50 160 94C159 126 168 148 188 158C172 172 154 168 144 158C140 178 120 184 109 166C100 184 79 183 73 164C62 175 46 168 45 150C44 132 44 118 44 100Z")
            if raised > 0.02 || p.bar > 0.02 { arms(pen, p) }   // behind the sheet; on the bar the hands show above it
            pen.fade(sheet, t(0xFFFFFF), t(0xD8CEF8))
            pen.inside(sheet) {
                pen.fill("M134 16C158 66 138 128 154 190L210 200L210 10Z", pen.t(0xB9ABEE, 0.45))
                pen.line(at(73, 168), at(82, 146), at(78, 126), 4, pen.t(0xB9ABEE, 0.7), ends: 0.2); pen.line(at(109, 170), at(116, 150), at(112, 134), 4, pen.t(0xB9ABEE, 0.7), ends: 0.2)
                pen.line(at(57, 74), at(62, 42), at(88, 31), 5.5, white(1), ends: 0.2)
            }
            if raised < 0.98 {
                pen.c.saveGState(); pen.c.setAlpha(1 - raised)
                if !Self.busy(p, left: true) { pen.fill(BuddyPen.stroke(at(64, 120), at(58, 124), at(56, 132), at(60, 139), (14, 13, 11)), t(0xE3DBFB)) }
                if !Self.busy(p, left: false) { pen.fill(BuddyPen.stroke(at(142, 120), at(149, 124), at(150, 132), at(146, 139), (14, 13, 11)), t(0xC6B9F1)) }
                pen.c.restoreGState()
            }

        case .octopus:
            // Six tapering arms: back pair, middle pair, front pair that lifts.
            for side: CGFloat in [-1, 1] {
                func m(_ x: CGFloat, _ y: CGFloat) -> CGPoint { at(100 + side * x, y) }
                pen.fill(BuddyPen.stroke(m(30, 134), m(40, 178), m(74, 178), m(72, 152), (25, 16, 6)), t(0x0B7C95))
                leg(pen, p, side, hip: at(100 + side * 15, 142)) {
                    let low = BuddyPen.stroke(m(15, 140), m(16, 186), m(44, 196), m(52, 178), (26, 17, 6))
                    pen.fade(low, t(0x1BB3C6), t(0x0E8DA5))
                    for (x, y, r) in [(24.0, 176.0, 2.6), (32, 183.5, 2.3), (41, 185, 1.9)] { pen.fill(BuddyPen.oval(100 + side * x, y, r, r), t(0xA6F1F0)) }
                }
            }
            arms(pen, p)
            let head = BuddyPen.path("M100 13C148 13 168 50 160 88C155 110 150 126 143 140C136 154 64 154 57 140C50 126 45 110 40 88C32 50 52 13 100 13Z")
            pen.fade(head, t(0x4FE0E2), t(0x14A2BA))
            pen.inside(head) {
                pen.fill("M132 12C164 60 152 118 118 156L190 160L190 10Z", pen.t(0x0B7C95, 0.3))
                for (x, y, r) in [(144.0, 56.0, 5.0), (136, 41, 3.2), (149, 70, 2.6), (56, 108, 3.4), (62, 119, 2.2)] { pen.fill(BuddyPen.oval(x, y, r, r * 0.9), pen.t(0xA6F1F0, 0.65)) }
                pen.line(at(51, 66), at(56, 35), at(84, 24), 6, white(0.6), ends: 0.2)
            }
            pen.fill(BuddyPen.oval(94, 22.5, 3.2, 2.4), white(0.6))

        case .mochi:
            let s = rest
            func y(_ up: CGFloat, _ down: CGFloat) -> CGFloat { up + (down - up) * s }
            let top = y(60, 104), cheek = 22 - 8 * s
            let dough = CGMutablePath()
            dough.move(to: at(100, top))
            dough.addCurve(to: at(200 - cheek, y(142, 160)), control1: at(y(146, 158), top), control2: at(y(174, 186), y(94, 124)))
            dough.addCurve(to: at(100, 185), control1: at(y(181, 188), 178), control2: at(146, 185))
            dough.addCurve(to: at(cheek, y(142, 160)), control1: at(54, 185), control2: at(y(19, 12), 178))
            dough.addCurve(to: at(100, top), control1: at(y(26, 14), y(94, 124)), control2: at(y(54, 42), top))
            arms(pen, p)
            pen.fade(dough, t(0xFFD7E2), t(0xF991B0))
            pen.inside(dough) {
                pen.fill("M8 168Q100 196 182 140L200 200L0 200Z", pen.t(0xE3648C, 0.3))
                pen.line(at(36 - 8 * s, y(112, 142)), at(y(44, 40), y(80, 118)), at(74, y(70, 111)), 6, white(0.75), ends: 0.2)
            }
            pen.fill(BuddyPen.oval(84, y(66.5, 109), 3.2, 2.4), white(0.75))
            // Two leaves with a vein, sitting on top.
            pen.c.saveGState(); pen.c.translateBy(x: 0, y: top - 60)
            let l1 = BuddyPen.path("M100 63C90 40 68 35 52 47C62 64 84 70 100 63Z"), l2 = BuddyPen.path("M99 63C102 34 130 20 151 33C146 56 120 70 99 63Z")
            pen.fade(l1, BuddyPen.rgb(0x6CC870), BuddyPen.rgb(0x37934A)); pen.fade(l2, BuddyPen.rgb(0x9BE08F), BuddyPen.rgb(0x4DAF5A))
            pen.line(at(96, 61), at(80, 50), at(62, 48), 1.8, BuddyPen.rgb(0x2B7A3C, 0.7), ends: 0.3); pen.line(at(104, 60), at(120, 46), at(142, 36), 1.8, BuddyPen.rgb(0x2B7A3C, 0.6), ends: 0.3)
            pen.c.restoreGState()

        case .axolotl:
            // Drawn after the Buyback salamander: a wide head over a small body, an upturned tail and three coral gills a side.
            let tail = BuddyPen.path("M126 160C150 164 168 150 174 124C176 112 186 108 188 120C192 150 170 176 136 176Z")
            pen.fade(tail, t(0xFFE4E7), t(0xF4B9C2), lean: 0)
            pen.inside(tail) { pen.fill("M150 170C170 160 180 140 182 118L200 110L200 190L150 190Z", pen.t(0xF59AA6, 0.55)) }
            for side: CGFloat in [-1, 1] {
                leg(pen, p, side, hip: at(100 + side * 17, 166)) {
                    pen.fill(BuddyPen.stroke(at(100 + side * 17, 164), at(100 + side * 18, 172), at(100 + side * 19, 178), at(100 + side * 20, 182), (18, 17, 15)), t(0xF7CBD1))
                    pen.fade(BuddyPen.oval(100 + side * 21, 184, 12, 6.5), t(0xFFE4E7), t(0xEFB0BA))
                }
            }
            arms(pen, p)
            let body = BuddyPen.path("M70 124C66 150 70 176 100 178C130 176 134 150 130 124Z")
            pen.fade(body, t(0xFFEAED), t(0xF6C4CB))
            pen.inside(body) { pen.fill(BuddyPen.oval(100, 158, 20, 16), pen.t(0xFFF6F7, 0.7)) }
            // Gills behind the head: smooth fingers, pale at the root.
            for side: CGFloat in [-1, 1] {
                for (root, bend, tip) in [(at(56, 66), at(42, 50), at(36, 30)), (at(54, 82), at(34, 74), at(18, 62)), (at(56, 98), at(36, 98), at(18, 92))] {
                    func m(_ q: CGPoint) -> CGPoint { at(100 + side * (100 - q.x), q.y) }
                    let finger = BuddyPen.stroke(m(root), m(mix(root, bend, 0.6)), m(bend), m(tip), (22, 19, 14))
                    pen.fade(finger, t(0xFF8E8C), t(0xEC5A63), lean: 0)
                    pen.inside(finger) { pen.fill(BuddyPen.oval(m(root).x, m(root).y, 18, 16), pen.t(0xFFD5D6, 0.85)) }
                    pen.fill(BuddyPen.oval(m(tip).x, m(tip).y, 7, 6.8), t(0xEC5A63))
                }
            }
            let head = BuddyPen.path("M100 40C140 40 166 58 166 88C166 116 140 132 100 132C60 132 34 116 34 88C34 58 60 40 100 40Z")
            pen.fade(head, t(0xFFEFF1), t(0xF8CBD2))
            pen.inside(head) {
                pen.fill("M36 104C56 140 150 142 166 96L180 150L20 150Z", pen.t(0xEFA0AC, 0.3))
                pen.glow(74, 56, 44, white(0.5))
                pen.line(at(50, 72), at(58, 54), at(82, 47), 5, white(0.85), ends: 0.2)
            }
            pen.fill(BuddyPen.oval(92, 47, 3, 2.2), white(0.85))

        case .archi:
            // Flat only where there is no graphics processor (Buddy3D): the same figure in few shapes.
            let hide = (t(0x7F99DC), t(0x5C75BE)), leather = (t(0x74503F), t(0x54382F)), bronze = BuddyPen.rgb(0xA5844F)
            pen.fade(BuddyPen.stroke(at(88, 144), at(58, 152), at(48, 172), at(66, 184), (14, 11, 4)), hide.0, hide.1)
            for side: CGFloat in [-1, 1] { leg(pen, p, side, hip: at(100 + side * 12, 142)) {
                let x = 100 + side * 18
                pen.fade(BuddyPen.box(x - 9, 138, 18, 34, 8), hide.0, hide.1)
                pen.fill(BuddyPen.box(x - 10, 178, 20, 12, 4), BuddyPen.rgb(0x5B4F55)); pen.line(at(x, 181), at(x, 186), at(x, 190), 1.6, BuddyPen.rgb(0x2E2630))
                pen.fade(BuddyPen.box(x - 11, 165, 22, 16, 4), leather.0, leather.1); for y: CGFloat in [166, 180] { pen.line(at(x - 10, y), at(x, y + 1), at(x + 10, y), 2.6, bronze) }
                pen.fill(BuddyPen.oval(x, 156, 7, 7.5), bronze); for e: CGFloat in [-2.6, 2.6] { pen.fill(BuddyPen.oval(x + e, 156, 1.7, 1.7), BuddyPen.rgb(0x2E1C12)) }
            } }
            arms(pen, p)
            pen.fade(BuddyPen.path("M70 102Q100 94 130 102Q130 118 122 132L78 132Q70 118 70 102Z"), hide.0, hide.1)
            for side: CGFloat in [-1, 1] { pen.line(at(100 + side * 3, 115), at(100 + side * 14, 121), at(100 + side * 23, 113), 1.8, t(0x4A5FAA)) }
            pen.fade(BuddyPen.path("M76 128L124 128L130 150L112 147L100 158L88 147L70 150Z"), leather.0, leather.1)
            pen.line(at(76, 129), at(100, 131), at(124, 129), 4, bronze); pen.fill(BuddyPen.oval(100, 132, 8, 8), bronze); for e: CGFloat in [-3, 3] { pen.fill(BuddyPen.oval(100 + e, 132, 2, 2), BuddyPen.rgb(0x2E1C12)) }
            for side: CGFloat in [-1, 1] {
                pen.fade(BuddyPen.oval(100 + side * 34, 102, 13, 12), BuddyPen.rgb(0xB8935A), BuddyPen.rgb(0x7E5C36)); pen.line(at(100 + side * 28, 104), at(100 + side * 36, 95), at(100 + side * 38, 105), 3, BuddyPen.rgb(0xD9BB82), ends: 0.5)
                func m(_ x: CGFloat, _ y: CGFloat) -> CGPoint { at(100 + side * x, y) }
                let ear = CGMutablePath(); ear.move(to: m(28, 58)); ear.addQuadCurve(to: m(53, 43), control: m(43, 58)); ear.addQuadCurve(to: m(28, 78), control: m(50, 72)); ear.closeSubpath()
                pen.fade(ear, hide.0, hide.1); pen.line(m(33, 67), m(42, 63), m(48, 52), 5, t(0x9276BC), ends: 0.3)
            }
            pen.fade(BuddyPen.path("M66 34L73 23L100 9L127 23L134 34L132 84Q130 100 100 100Q70 100 68 84Z"), t(0x8AA4E4), t(0x6780C6))
            pen.fill("M100 57L83 31L100 15L117 31Z", t(0x93ACEA)); pen.fill("M100 57L117 31L100 15Z", t(0x7690D4))
            for side: CGFloat in [-1, 1] {
                pen.fill(BuddyPen.stroke(at(100 + side * 18, 88), at(100 + side * 19, 98), at(100 + side * 17, 108), at(100 + side * 22, 118), (7, 7, 2)), t(0x6078BE)); pen.line(at(100 + side * 15, 101), at(100 + side * 18, 102), at(100 + side * 21, 101), 4, bronze)
            }
            pen.line(at(100, 62), at(100, 68), at(100, 74), 6, t(0x7690D4), ends: 0.7)
        case .cat, .cat3d:
            // A ginger cat: the tail curls up behind, ears with pink insides, a cream muzzle and whiskers.
            pen.fade(BuddyPen.stroke(at(126, 166), at(166, 160), at(180, 128), at(168, 100), (15, 13, 11)), t(0xFFB866), t(0xE5822E), lean: 0)
            for (y, w) in [(126.0, 2.0), (112, 2.0)] { pen.line(at(172, y - 4), at(180, y), at(184, y + 6), 3, pen.t(0xC9641E, 0.6 * w / 2), ends: 0.4) }
            for side: CGFloat in [-1, 1] { leg(pen, p, side, hip: at(100 + side * 20, 166)) { pen.fade(BuddyPen.oval(100 + side * 22, 180, 15, 8.5), t(0xFFD9A6), t(0xEFA05C)) } }
            arms(pen, p)
            let body = BuddyPen.path("M68 122C62 150 66 178 100 178C134 178 138 150 132 122Z")
            pen.fade(body, t(0xFFC98A), t(0xF0923F))
            pen.inside(body) { pen.fill(BuddyPen.oval(100, 158, 20, 17), pen.t(0xFFF1DC, 0.9)) }
            for side: CGFloat in [-1, 1] {
                func m(_ x: CGFloat, _ y: CGFloat) -> CGPoint { at(100 + side * (100 - x), y) }
                let ear = CGMutablePath(); ear.move(to: m(40, 80)); ear.addQuadCurve(to: m(50, 22), control: m(36, 44)); ear.addQuadCurve(to: m(92, 50), control: m(68, 30)); ear.closeSubpath()
                pen.fade(ear, t(0xFFC98A), t(0xF0923F), lean: 0)
                let inner = CGMutablePath(); inner.move(to: m(50, 66)); inner.addQuadCurve(to: m(54, 34), control: m(46, 46)); inner.addQuadCurve(to: m(80, 52), control: m(66, 38)); inner.closeSubpath()
                pen.fill(inner, t(0xFFA3A8))
            }
            let head = BuddyPen.path("M100 40C144 40 166 62 166 92C166 122 140 138 100 138C60 138 34 122 34 92C34 62 56 40 100 40Z")
            pen.fade(head, t(0xFFD39C), t(0xF39C4C))
            pen.inside(head) {
                pen.fill("M36 108C56 146 150 148 166 100L180 150L20 150Z", pen.t(0xD9712A, 0.25))
                for (x, h) in [(88.0, 14.0), (100, 18), (112, 14)] { pen.line(at(x, 41), at(x, 41 + h * 0.6), at(x, 41 + h), 4, pen.t(0xD9712A, 0.75), ends: 0.8) }
                pen.fill(BuddyPen.oval(100, 116, 26, 16), pen.t(0xFFF3E2, 0.95))
                pen.glow(70, 60, 44, white(0.4))
                pen.line(at(48, 78), at(56, 58), at(78, 50), 5, white(0.7), ends: 0.2)
            }
            pen.fill(BuddyPen.oval(100, 108, 4.5, 3.2), t(0xF27A8A))
            for side: CGFloat in [-1, 1] { for dy: CGFloat in [-4, 4] { pen.line(at(100 + side * 30, 112 + dy), at(100 + side * 46, 110 + dy * 1.6), at(100 + side * 60, 108 + dy * 2.4), 1.8, pen.t(0x7A4A2A, 0.55), ends: 0.4) } }

        case .cactus:
            // A cactus in a clay pot: the arms are its branches, with a pink flower on top.
            arms(pen, p)
            let stem = BuddyPen.path("M100 30C132 30 144 52 144 80L144 146L56 146L56 80C56 52 68 30 100 30Z")
            pen.fade(stem, t(0x9BE283), t(0x3E9F57))
            pen.inside(stem) {
                for x: CGFloat in [74, 100, 126] { pen.line(at(x, 40), at(x + (x - 100) * 0.1, 94), at(x + (x - 100) * 0.12, 146), 3, pen.t(0x2F8A48, 0.35), ends: 0) }
                pen.fill("M124 30C150 70 146 120 128 150L160 150L160 30Z", pen.t(0x2F7F45, 0.25))
                pen.line(at(66, 90), at(66, 58), at(84, 40), 5, white(0.55), ends: 0.2)
            }
            for (x, y) in [(66.0, 112.0), (86, 126), (114, 122), (134, 108), (128, 64), (72, 66)] {
                pen.line(at(x - 3, y - 3), at(x, y), at(x + 3, y - 3), 1.8, pen.t(0xF4FFE8, 0.9), ends: 0.5)
            }
            for k in 0..<5 {
                pen.turned(CGFloat(k) * 72, around: 114, 30) { pen.fade(BuddyPen.oval(114, 21, 6, 9), t(0xFF9CBE), t(0xF25C8E), lean: 0) }
            }
            pen.fill(BuddyPen.oval(114, 30, 5, 5), BuddyPen.rgb(0xFFD54A))
            let pot = BuddyPen.path("M60 152L140 152L132 186Q100 190 68 186Z")
            pen.fade(pot, t(0xEE8A5C), t(0xB9532E))
            pen.inside(pot) { pen.fill("M118 150L144 150L136 190L112 190Z", pen.t(0x8E3A1E, 0.25)) }
            pen.fade(BuddyPen.box(52, 140, 96, 16, 5), t(0xF6A27A), t(0xD5683E))
            pen.line(at(60, 145), at(100, 144), at(140, 145), 2.4, white(0.45), ends: 0.2)

        case .terminal:
            // A terminal window: a title bar with three lights, dark glass, a prompt and a cursor.
            for x: CGFloat in [62, 116] { leg(pen, p, x < 100 ? -1 : 1, hip: at(x + 11, 164)) { pen.fade(BuddyPen.box(x, 160, 22, 26, 8), t(0x4C5670), t(0x2A3042)) } }
            arms(pen, p)
            let frame = BuddyPen.box(24, 36, 152, 128, 14)
            pen.fade(frame, t(0x5A6A9C), t(0x34406A))
            let glass = BuddyPen.box(30, 58, 140, 100, 8)
            pen.fade(glass, BuddyPen.rgb(0x1E2632), BuddyPen.rgb(0x0E1218))
            pen.inside(glass) { pen.glow(100, 100, 70, BuddyPen.rgb(0x3FD693, 0.12)); pen.fill("M30 58L90 58Q70 100 40 158L30 158Z", white(0.05)) }
            for (i, hex) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() { pen.fill(BuddyPen.oval(42 + CGFloat(i) * 14, 47, 4.6, 4.6), BuddyPen.rgb(hex)) }
            pen.line(at(40, 40), at(100, 38.5), at(160, 40), 2.2, white(0.35), ends: 0.2)
            let green = BuddyPen.rgb(0x7DFFB5)
            pen.c.saveGState(); pen.c.setStrokeColor(green); pen.c.setLineWidth(3.4); pen.c.setLineCap(.round); pen.c.setLineJoin(.round)
            pen.c.addLines(between: [at(40, 136), at(47, 142), at(40, 148)]); pen.c.strokePath(); pen.c.restoreGState()
            pen.fill(BuddyPen.box(52, 146, 12, 3.6, 1), green)

        case .laptop:
            // An open laptop; the face is on its screen.
            arms(pen, p)
            let deck = BuddyPen.path("M30 134L170 134L184 156Q186 162 178 162L22 162Q14 162 16 156Z")
            pen.fade(deck, BuddyPen.rgb(0xE2E6EC), BuddyPen.rgb(0xA8B0BC))
            for (y, l, r) in [(140.0, 40.0, 160.0), (146, 34, 166), (152, 28, 172)] as [(CGFloat, CGFloat, CGFloat)] {
                var x = l; while x < r - 6 { pen.fill(BuddyPen.box(x, y, 8, 4, 1), BuddyPen.rgb(0x8A93A2)); x += 11 }
            }
            pen.fill(BuddyPen.box(84, 156, 32, 4, 1.5), BuddyPen.rgb(0x9AA3B0))
            let lid = BuddyPen.box(34, 34, 132, 102, 10)
            pen.fade(lid, BuddyPen.rgb(0x3A3F4A), BuddyPen.rgb(0x22262E))
            let display = BuddyPen.box(42, 42, 116, 86, 5)
            pen.fade(display, t(0x3A6CF0), t(0x16307A))
            pen.inside(display) { pen.glow(100, 84, 60, white(0.12)); pen.fill("M42 42L100 42Q80 86 52 128L42 128Z", white(0.07)) }
            pen.fill(BuddyPen.oval(100, 38, 1.8, 1.8), BuddyPen.rgb(0x6A7080))

        }
    }

    /// Comma-shaped tufts around a circle, long and short in turn.
    private static func fur(inner: CGFloat, outer: CGFloat, tufts: Int, phase: CGFloat) -> CGPath {
        let p = CGMutablePath(), step = 2 * CGFloat.pi / CGFloat(tufts)
        func spot(_ r: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: 100 + r * cos(a), y: 105 + r * sin(a)) }
        p.move(to: spot(inner, phase))
        for i in 0..<tufts {
            let a = phase + CGFloat(i) * step, r = outer - [0, 6, 2.5, 8, 4][i % 5]
            p.addCurve(to: spot(r, a + step * 1.02), control1: spot(inner + (r - inner) * 0.75, a + step * 0.06), control2: spot(r * 0.985, a + step * 0.45))
            p.addQuadCurve(to: spot(inner, a + step), control: spot(inner + (r - inner) * 0.42, a + step * 0.78))
        }
        p.closeSubpath()
        return p
    }

    // MARK: Book and scratching hand, in front of everything

    /// Where the hand scratches: the top of the head, then the side of it.
    private var itch: (head: CGPoint, ear: CGPoint) {
        switch self {
        case .screen: (at(150, 35), at(174, 76))
        case .planet: (at(144, 52), at(166, 86))
        case .sun: (at(139, 53), at(160, 88))
        case .fluff: (at(162, 62), at(172, 98))
        case .ghost: (at(142, 33), at(161, 82))
        case .octopus: (at(141, 31), at(163, 78))
        case .mochi: (at(142, 78), at(172, 122))
        case .axolotl: (at(138, 48), at(162, 84))
        case .cat, .cat3d: (at(128, 46), at(160, 88))
        case .archi: (at(128, 36), at(141, 66))
        case .cactus: (at(128, 42), at(148, 72))
        case .terminal: (at(150, 42), at(172, 86))
        case .laptop: (at(150, 42), at(170, 82))
        }
    }
    /// The body's colour, darker: the rim of a hand in front of it.
    private var shade: Int {
        switch self {
        case .screen: 0xA83A1B
        case .planet: 0xB8344F
        case .sun: 0xDB7A0C
        case .fluff: 0x43248F
        case .ghost: 0xA99AE0
        case .octopus: 0x0A7188
        case .mochi: 0xDB6A8E
        case .axolotl: 0xD98593
        case .cat, .cat3d: 0xC9702A
        case .archi: 0x3B4C88
        case .cactus: 0x2F7F45
        case .terminal: 0x2A3042
        case .laptop: 0x6A7484
        }
    }
    /// The top of the open book: under the eyes.
    private var shelf: CGFloat {
        switch self {
        case .screen: 136
        case .mochi: 148
        case .axolotl: 124
        case .cat, .cat3d: 128
        case .archi: 110
        case .cactus: 116
        case .fluff: 140
        case .terminal: 132
        case .laptop: 116
        default: 134
        }
    }

    func drawProps(_ pen: BuddyPen, _ p: FaceParams, _ beat: Double) {
        // A solid character holds solid things (Buddy3D); only the marks of the scratching are drawn.
        if solid, Buddy3D.model(self) != nil {
            if p.scratch > 0.85 { itching(pen, self == .archi ? mix(at(138, 42), at(146, 56), CGFloat(p.ear)) : mix(at(158, 78), at(170, 88), CGFloat(p.ear)), out: sin(beat * 2 * .pi * 2.5) > 0 ? 1 : 0, away: 1) }
            return
        }
        if p.glass > 0.02 { drawGlass(pen, p) }
        var book = CGFloat(max(0, min(1, p.book))), hand = CGFloat(max(0, min(1, p.scratch)))
        guard book > 0.02 || hand > 0.02 else { return }
        if book + hand > 1 { let sum = book + hand; book /= sum; hand /= sum }   // going from one to the other
        let l = limb, shown = CGFloat(min(1, p.book)), top = shelf + (1 - shown) * 12
        let swing = CGFloat(sin(beat * 2 * .pi * 2.5)), spot = mix(itch.head, itch.ear, CGFloat(p.ear))
        // Back and forth across the top of the head, up and down at the ear.
        let target = at(spot.x + swing * 4.5 * CGFloat(1 - p.ear), spot.y + swing * (1.5 + 4 * CGFloat(p.ear)))
        let grip = at(149, top + 21), rim = pen.t(shade), palm = l.arm ? max(5, l.widths.2 * 0.62) : 10
        var palms: [(CGPoint, CGFloat)] = []
        for side: CGFloat in [-1, 1] where Self.busy(p, left: side < 0) {
            let h = side < 0 ? 0 : hand
            func flip(_ q: CGPoint) -> CGPoint { at(100 + side * (q.x - 100), q.y) }
            guard l.arm else {
                // Floating hands fade in beside the body.
                let home = at(184, 128), w = min(1, book + h), q = at(home.x * (1 - w) + grip.x * book + target.x * h, home.y * (1 - w) + grip.y * book + target.y * h)
                palms.append((flip(q), side)); continue
            }
            let d = l.down, s = d[0], w = max(0, 1 - book - h)
            let holds = [s, at(s.x + 16, s.y + 14), at(max(grip.x + 20, s.x + 8), grip.y + 10), grip]
            let scratches = [s, at(min(s.x + 32, 196), s.y + 2), at(min(target.x + 36, 198), target.y + 20), target]
            let q = (0..<4).map { i in flip(at(d[i].x * w + holds[i].x * book + scratches[i].x * h, d[i].y * w + holds[i].y * book + scratches[i].y * h)) }
            // A dark rim: the arm has the body's colour and would sink into it.
            pen.fill(BuddyPen.stroke(q[0], q[1], q[2], q[3], (l.widths.0 + 1, l.widths.1 + 3.6, l.widths.2 + 3.6)), rim)
            pen.fill(BuddyPen.oval(q[3].x, q[3].y, palm + 1.8, palm * 0.94 + 1.8), rim)
            pen.fade(BuddyPen.stroke(q[0], q[1], q[2], q[3], l.widths), pen.t(l.left), pen.t(side < 0 ? l.left : l.right))
            palms.append((q[3], side))
        }
        if shown > 0.02 { drawBook(pen, top, shown, beat) }
        for (q, side) in palms {
            let a = l.arm ? 1 : CGFloat(min(1, max(p.book, p.scratch)))
            pen.c.saveGState(); pen.c.setAlpha(a)
            if !l.arm { pen.fill(BuddyPen.oval(q.x, q.y, palm + 1.8, palm + 1.8), rim) }
            pen.fade(BuddyPen.oval(q.x, q.y, palm, palm * 0.94), pen.t(l.left), pen.t(side < 0 ? l.left : l.right))
            pen.c.restoreGState()
        }
        if p.scratch > 0.85 {
            itching(pen, target, out: swing > 0 ? 1 : 0, away: p.ear > 0.5 ? 1 : 0)
        }
    }
    /// Two small marks that jump with the hand. A light edge first: they have to show on any wallpaper.
    private func itching(_ pen: BuddyPen, _ target: CGPoint, out: CGFloat, away: CGFloat) {
        for i in 0...1 {
            let x = target.x + (away > 0 ? 15 + out * 2 : -15 - CGFloat(i) * 7), y = target.y + (away > 0 ? -9 + CGFloat(i) * 9 : -7 + CGFloat(i) * 2 - out * 2)
            let b = away > 0 ? at(x + 6, y - 2 + CGFloat(i) * 3) : at(x - 3, y - 6)
            for (color, w) in [(BuddyPen.rgb(0xFFFFFF, 0.9), 5.4), (BuddyPen.rgb(0x4A3B52), 2.8)] as [(CGColor, CGFloat)] { pen.line(at(x, y), at((x + b.x) / 2, (y + b.y) / 2), b, w, color, ends: 0.8) }
        }
    }

    // MARK: Pull-ups and a glass of water

    /// The bar's height on the canvas: a little above the head, inside the window.
    var barY: CGFloat {
        switch self {
        case .screen: 8
        case .planet: 20
        case .sun: 24
        case .fluff: 14
        case .ghost: 8
        case .octopus: 4
        case .mochi: 30
        case .axolotl: 14
        case .cat, .cat3d, .archi: 10
        case .cactus: 6
        case .terminal: 22
        case .laptop: 22
        }
    }
    /// Where the mouth is, for the glass.
    private var mouthAt: CGPoint {
        switch self {
        case .screen: at(100, 112)
        case .planet: at(101, 113)
        case .sun: at(100, 117)
        case .fluff: at(100, 137)
        case .ghost: at(102, 108)
        case .octopus: at(101, 120)
        case .mochi: at(100, 137)
        case .axolotl: at(100, 108)
        case .cat, .cat3d: at(100, 114)
        case .archi: at(100, 84)
        case .cactus: at(100, 100)
        case .terminal: at(100, 124)
        case .laptop: at(100, 104)
        }
    }

    /// An arm from the shoulder to `hand` through two bends, with the dark rim that keeps it apart from the body.
    private func reach(_ pen: BuddyPen, _ q: [CGPoint], _ side: CGFloat) {
        let l = limb
        pen.fill(BuddyPen.stroke(q[0], q[1], q[2], q[3], (l.widths.0 + 1, l.widths.1 + 3.6, l.widths.2 + 3.6)), pen.t(shade))
        pen.fade(BuddyPen.stroke(q[0], q[1], q[2], q[3], l.widths), pen.t(l.left), pen.t(side < 0 ? l.left : l.right))
    }
    private func palm(_ pen: BuddyPen, _ c: CGPoint, _ side: CGFloat) {
        let l = limb, r = l.arm ? max(5, l.widths.2 * 0.62) : 10
        pen.fill(BuddyPen.oval(c.x, c.y, r + 1.8, r * 0.94 + 1.8), pen.t(shade))
        pen.fade(BuddyPen.oval(c.x, c.y, r, r * 0.94), pen.t(l.left), pen.t(side < 0 ? l.left : l.right))
    }

    // MARK: The hand a holiday scene borrows (BuddyHoliday)

    /// Where the hand is when it holds something up beside the head. On the right; the scene mirrors it.
    var lifted: CGPoint { limb.arm ? at(max(196, limb.up[3].x + 8), limb.up[3].y + 4) : at(198, 82) }
    /// Where the hand is on its way from hanging (0) to `target` (1). `target` is on the canvas, on either side.
    func stageHand(_ target: CGPoint, _ k: CGFloat) -> CGPoint { mix(limb.arm ? limb.down[3] : at(184, 128), target, k) }
    /// That arm, in front of the body: it starts out exactly where the body's own arm hangs.
    func drawStageArm(_ pen: BuddyPen, _ side: CGFloat, to target: CGPoint, _ k: CGFloat) {
        func flip(_ q: CGPoint) -> CGPoint { at(100 + side * (q.x - 100), q.y) }
        let l = limb, to = flip(target), hand = stageHand(to, k)
        if solid, let model = Buddy3D.model(self), model.drawArm(pen, side, to: target, k) { return }
        pen.c.saveGState(); pen.c.setAlpha(l.arm && self != .ghost ? 1 : min(1, k * 4)); pen.c.beginTransparencyLayer(auxiliaryInfo: nil)
        if l.arm {
            let s = l.down[0], dx = to.x - s.x, dy = to.y - s.y, sag = min(12, hypot(dx, dy) * 0.14)
            let out = [s, at(s.x + dx * 0.34, s.y + dy * 0.24 + sag), at(s.x + dx * 0.78, s.y + dy * 0.66 + sag), to]
            reach(pen, zip(l.down, out).map { flip(mix($0, $1, k)) }, side)
        }
        palm(pen, flip(hand), side)
        pen.c.endTransparencyLayer(); pen.c.restoreGState()
    }

    /// The bar, in a layer of its own that stays put while the body goes up and down (BuddyArt.Layers).
    func drawBar(_ pen: BuddyPen, _ p: FaceParams) {
        let y = barY
        pen.c.saveGState(); pen.c.setAlpha(CGFloat(min(1, p.bar))); pen.c.beginTransparencyLayer(auxiliaryInfo: nil)
        // A steel bar with dark ends: it has to show on a light wallpaper and on a dark one.
        pen.fill(BuddyPen.box(31, y - 5, 138, 10, 5), BuddyPen.rgb(0x39414D))
        pen.fade(BuddyPen.box(34, y - 3.5, 132, 7, 3.5), BuddyPen.rgb(0xE3E8EE), BuddyPen.rgb(0x9AA4B1))
        for x: CGFloat in [31, 157] { pen.fill(BuddyPen.box(x, y - 7, 12, 14, 4), BuddyPen.rgb(0x4A5563)) }
        pen.c.endTransparencyLayer(); pen.c.restoreGState()
    }

    /// How far below where it stands the body is drawn, in canvas units: it hangs from the bar and pulls itself up.
    static func hang(_ p: FaceParams) -> Double { Workout.drop * min(1, p.bar) * (1 - p.lift) }

    /// Both hands on the bar, straight above the shoulders, the arms going up behind the head. The body is drawn `hang`
    /// lower, so the hands reach that much higher to stay on the bar.
    private func grip(_ pen: BuddyPen, _ p: FaceParams) {
        let y = barY - CGFloat(Self.hang(p)), l = limb, k = CGFloat(min(1, p.bar))
        pen.c.saveGState(); pen.c.setAlpha(k); pen.c.beginTransparencyLayer(auxiliaryInfo: nil)
        for side: CGFloat in [-1, 1] {
            let s0 = l.arm ? l.up[0] : at(150, 110), s = at(100 + side * (s0.x - 100), s0.y)
            let hand = at(100 + side * min(64, abs(s.x - 100) - 2), y + 1)
            if l.arm {
                // Straight while it hangs; the elbows go out as it pulls itself up, never past the window.
                let bend = min(20 * CGFloat(p.lift), 96 - abs(s.x - 100))
                let a = mix(s, hand, 0.33), b = mix(s, hand, 0.66)
                reach(pen, [s, at(a.x + side * bend, a.y), at(b.x + side * bend * 0.8, b.y), hand], side)
            }
            palm(pen, hand, side)
        }
        pen.c.endTransparencyLayer(); pen.c.restoreGState()
    }

    /// A glass of water in the right hand, tipped to the mouth by `sip`.
    private func drawGlass(_ pen: BuddyPen, _ p: FaceParams) {
        let k = CGFloat(min(1, p.glass)), tip = CGFloat(p.sip), m = mouthAt, l = limb
        // The glass stands beside the mouth and leans into it as it is tipped; the hand holds its lower half.
        let c = at(m.x + 24 - 6 * tip, m.y - 4 - 3 * tip)
        let hand = at(c.x + 9, c.y + 7)
        pen.c.saveGState(); pen.c.setAlpha(k); pen.c.beginTransparencyLayer(auxiliaryInfo: nil)
        if l.arm {
            let s = l.down[0]
            reach(pen, [s, at(s.x + 14, s.y + 12), at(hand.x + 26, hand.y + 22), hand], 1)
        }
        pen.turned(-(12 + 58 * tip), around: c.x, c.y) {
            let w: CGFloat = 21, h: CGFloat = 28, top = c.y - h / 2
            let cup = CGMutablePath()
            cup.move(to: at(c.x - w / 2, top)); cup.addLine(to: at(c.x + w / 2, top))
            cup.addLine(to: at(c.x + w * 0.4, top + h)); cup.addLine(to: at(c.x - w * 0.4, top + h)); cup.closeSubpath()
            pen.fill(cup, BuddyPen.rgb(0xFFFFFF, 0.5))
            // Water, level as the glass is held: it stays level while the glass turns.
            pen.inside(cup) {
                pen.turned(12 + 58 * tip, around: c.x, c.y) {
                    pen.fade(BuddyPen.box(c.x - w * 1.5, c.y - h * 0.08, w * 3, h * 1.5, 0), BuddyPen.rgb(0x7CC8F5), BuddyPen.rgb(0x2E8FD8))
                }
            }
            pen.c.addPath(cup); pen.c.setStrokeColor(BuddyPen.rgb(0x41607A)); pen.c.setLineWidth(1.8); pen.c.setLineJoin(.round); pen.c.strokePath()
            pen.line(at(c.x - w * 0.3, top + 4), at(c.x - w * 0.32, top + 11), at(c.x - w * 0.3, top + 18), 2, BuddyPen.rgb(0xFFFFFF, 0.8), ends: 0.6)
        }
        palm(pen, hand, 1)
        pen.c.endTransparencyLayer(); pen.c.restoreGState()
    }

    /// An open book, seen from above its far edge, with a page that turns now and then.
    private func drawBook(_ pen: BuddyPen, _ y: CGFloat, _ shown: CGFloat, _ beat: Double) {
        let x: CGFloat = 100, w: CGFloat = 45, h: CGFloat = 35
        pen.c.saveGState(); defer { pen.c.restoreGState() }
        pen.c.setAlpha(shown); pen.c.beginTransparencyLayer(auxiliaryInfo: nil); defer { pen.c.endTransparencyLayer() }
        /// One leaf from the spine to `edge`; `lift` raises its free side.
        func leaf(_ edge: CGFloat, _ lift: CGFloat, _ grow: CGFloat) -> CGPath {
            let far = x + edge + (edge < 0 ? -grow : grow), half = x + edge * 0.5, up = y + 3 - lift, p = CGMutablePath()
            p.move(to: at(x, y + 7 - grow)); p.addQuadCurve(to: at(far, up - grow), control: at(half, y - 5 - lift * 0.9 - grow))
            p.addLine(to: at(far, up + h + grow)); p.addQuadCurve(to: at(x, y + h + 6 + grow), control: at(half, y + h - 6 - lift * 0.9 + grow)); p.closeSubpath()
            return p
        }
        for side: CGFloat in [-1, 1] { pen.fade(leaf(side * w, 0, 3.6), BuddyPen.rgb(0x4B74D9), BuddyPen.rgb(0x2B4AA3)) }
        for side: CGFloat in [-1, 1] {
            let page = leaf(side * w, 0, 0)
            pen.fade(page, BuddyPen.rgb(0xFFFDF5), BuddyPen.rgb(0xF1E6CF))
            pen.inside(page) {
                for i in 0..<4 {
                    let ly = y + 8.5 + CGFloat(i) * 6.6, short: CGFloat = i == 3 ? 14 : 0
                    if side < 0, i < 2 { continue }   // room for the picture
                    pen.line(at(x + side * 7, ly + 2.4), at(x + side * 22, ly - 2.2), at(x + side * (w - 7 - short), ly - 1.4), 2, BuddyPen.rgb(0xA99A86), ends: 0.8)
                }
                if side < 0 { pen.turned(-4, around: x - 25, y + 10) { pen.fill(BuddyPen.box(x - 37, y + 3.5, 24, 12, 2.5), BuddyPen.rgb(0xF7B84B)); pen.fill(BuddyPen.oval(x - 25, y + 9.5, 3.6, 3.6), BuddyPen.rgb(0xE4572E)) } }
                pen.spine(x, y, side)
            }
        }
        let turn = CGFloat(beat.truncatingRemainder(dividingBy: 1))
        if turn > 0.01 {
            let angle = turn * .pi, page = leaf(cos(angle) * w * 0.98, sin(angle) * 15, 0)
            pen.fade(page, BuddyPen.rgb(0xFFFFFF), BuddyPen.rgb(0xE6D9BF))
            pen.c.setStrokeColor(BuddyPen.rgb(0xB9A88D)); pen.c.setLineWidth(1); pen.c.addPath(page); pen.c.strokePath()
        }
    }

    /// Reading glasses; the fluff ball needs only one.
    private func glasses(_ pen: BuddyPen, _ a: CGFloat) {
        let r: CGFloat = switch self { case .screen: 20; case .planet: 17.5; case .fluff: 37; case .octopus: 19; case .archi: 12.5; default: 15.5 }
        let rim = self == .screen ? BuddyPen.rgb(0xFFC857, a) : BuddyPen.rgb(0x3B2A33, a), eyes = self == .fluff ? [eyes[0]] : eyes
        pen.c.setStrokeColor(rim); pen.c.setLineWidth(3)
        for e in eyes {
            pen.fill(BuddyPen.oval(e.x, e.y, r, r), BuddyPen.rgb(0xFFFFFF, 0.1 * a))
            pen.c.addPath(BuddyPen.oval(e.x, e.y, r, r)); pen.c.strokePath()
            pen.line(at(e.x - r * 0.62, e.y - r * 0.2), at(e.x - r * 0.55, e.y - r * 0.55), at(e.x - r * 0.15, e.y - r * 0.66), 2, BuddyPen.rgb(0xFFFFFF, 0.75 * a))
        }
        if eyes.count == 2 { pen.line(at(eyes[0].x + r, eyes[0].y - 2), at((eyes[0].x + eyes[1].x) / 2, eyes[0].y - 6), at(eyes[1].x - r, eyes[1].y - 2), 3, rim, ends: 0.9) }
    }

    // MARK: Face

    private var ink: CGColor {
        let hex = switch self {
        case .screen: 0x7DFFB5
        case .planet: 0x45123F
        case .sun: 0x5A2600
        case .fluff: 0x26104E
        case .ghost: 0x2A2A4E
        case .octopus: 0x062B40
        case .mochi: 0x54283C
        case .axolotl: 0x231829
        case .cat, .cat3d: 0x3A2214
        case .archi: 0x263063
        case .cactus: 0x173A22
        case .terminal: 0x7DFFB5
        case .laptop: 0xBFEAFF
        }
        return BuddyPen.rgb(hex)
    }

    func drawFace(_ pen: BuddyPen, _ mood: Mood, _ p: FaceParams, _ gaze: [CGVector], _ blink: Double) {
        defer { if p.book > 0.02, self != .archi || Buddy3D.model(self) == nil { glasses(pen, CGFloat(min(1, p.book))) } }
        if self == .screen { return drawPixels(pen, mood, p, gaze[0], blink) }
        let look = gaze.map { CGVector(dx: $0.dx, dy: -$0.dy) }, ink = ink
        pen.c.saveGState(); defer { pen.c.restoreGState() }
        if self == .mochi { pen.c.translateBy(x: 0, y: 26 * CGFloat(max(0, min(1, p.rest)))) }

        // Cheeks: always a little on the soft ones, full when happy.
        let blush: (gap: CGFloat, y: CGFloat, w: CGFloat, always: CGFloat, color: Int)? = switch self {
        case .planet: (38, 106, 8, 0, 0xE5325F)
        case .sun: (41, 113, 9, 0.6, 0xFF6A3D)
        case .ghost: (35, 102, 9, 0.7, 0xFF86B0)
        case .octopus: (36, 111, 8, 0, 0xFF7FA6)
        case .mochi: (42, 138, 10.5, 0.75, 0xFF5A88)
        case .axolotl: (40, 104, 8.5, 0.8, 0xFF7A88)
        case .cat, .cat3d: (44, 110, 8, 0.6, 0xFF8A7A)
        case .cactus: (32, 94, 8, 0.7, 0xFF7F9A)
        case .terminal: (40, 116, 8, 0.35, 0xFF8FA8)
        case .laptop: (40, 96, 8, 0.3, 0xFF8FA8)
        case .archi: (24, 78, 6, 0, 0xE884B8)
        case .fluff, .screen: nil
        }
        if let b = blush {
            let a = max(b.always, CGFloat(p.blush)) * 0.75, x = eyes.map(\.x).reduce(0, +) / 2
            if a > 0.01 { for side: CGFloat in [-1, 1] { pen.fill(BuddyPen.oval(x + side * b.gap, b.y, b.w, b.w * 0.6), BuddyPen.rgb(b.color, a)) } }
        }

        switch self {
        case .fluff:
            bigEye(pen, p, look[0], blink)
            fangs(pen, p)
        case .archi:
            for i in 0...1 { ember(pen, eyes[i], i == 0 ? -1 : 1, p, look[i], blink, ire: mood == .annoyed ? p.ire : 0) }
            if p.mouthOpen < 2.2 {
                // Pressed lips: one thin line, down at the ends unless it is pleased.
                let m = mouthAt, w = max(5, CGFloat(p.mouthWidth) * 0.46), c = CGFloat(p.mouthCurve) * 0.7
                pen.line(at(100 - w, m.y - c * 0.5), at(100, m.y + c), at(100 + w, m.y - c * 0.5), 2.1, ink, ends: 0.45)
            } else { mouth(pen, mouthAt, p, 0.72) }
        case .planet, .octopus:
            let (lid, s, m): (Int, CGSize, CGPoint) = switch self {
            case .planet: (0xF98A78, CGSize(width: 12.5, height: 14), at(101, 113))
            case .octopus: (0x23B9C8, CGSize(width: 15.5, height: 16), at(101, 120))
            default: (0x8FDDBB, CGSize(width: 18, height: 19.5), at(100, 131))
            }
            for i in 0...1 { lidded(pen, eyes[i], i == 0 ? -1 : 1, s, pen.t(lid), p, look[i], blink) }
            mouth(pen, m, p, 1.25)
        default:
            let s: CGSize = switch self { case .sun: CGSize(width: 8, height: 12.5); case .ghost: CGSize(width: 8.5, height: 13); case .axolotl: CGSize(width: 8.5, height: 10); case .cat, .cat3d: CGSize(width: 8.5, height: 10.5); case .cactus: CGSize(width: 8, height: 9.5); case .terminal, .laptop: CGSize(width: 9, height: 11); default: CGSize(width: 7, height: 7.8) }
            for i in 0...1 { dot(pen, eyes[i], i == 0 ? -1 : 1, s, p, look[i], blink) }
            let m: (CGPoint, CGFloat) = switch self { case .sun: (at(100, 117), 1.45); case .ghost: (at(102, 108), 1.15); case .axolotl: (at(100, 108), 1.2); case .cat, .cat3d: (at(100, 114), 1.1); case .cactus: (at(100, 100), 1.1); case .terminal: (at(100, 124), 1.1); case .laptop: (at(100, 104), 1.1); default: (at(100, 137), 1.05) }
            if self == .mochi || self == .cat || self == .cat3d, p.mouthOpen < 2.2, p.mouthCurve > 0, mood != .happy {
                // Two small curves, like a cat's.
                let w = CGFloat(p.mouthWidth) * 0.62
                pen.line(at(100 - w, m.0.y - 1), at(100 - w * 0.5, m.0.y + 7), at(100, m.0.y), 3.6, ink, ends: 0.6); pen.line(at(100, m.0.y), at(100 + w * 0.5, m.0.y + 7), at(100 + w, m.0.y - 1), 3.6, ink, ends: 0.6)
            } else { mouth(pen, m.0, p, m.1) }
        }
        if p.rest > 0.4 { snore(pen, CGFloat(p.rest)) }
    }

    /// Shut, for a blink or for sleep.
    private func closed(_ p: FaceParams, _ blink: Double) -> Double { max(p.lid, blink) }
    private func laughing(_ p: FaceParams) -> Bool { p.lowerLid > 0.28 }

    private func arc(_ pen: BuddyPen, _ c: CGPoint, _ w: CGFloat, up: Bool, _ width: CGFloat) {
        let h = w * (up ? 1.25 : 0.95)
        pen.line(at(c.x - w, c.y + (up ? h * 0.36 : -h * 0.2)), at(c.x, c.y + (up ? -h * 0.95 : h * 0.85)), at(c.x + w, c.y + (up ? h * 0.36 : -h * 0.2)), width, ink)
    }

    private func brow(_ pen: BuddyPen, _ c: CGPoint, _ side: CGFloat, _ w: CGFloat, _ p: FaceParams) {
        let lift = CGFloat(p.browRaise + (side < 0 ? 0 : p.browSkew)) * 0.9
        let wanted = max(abs(p.browTilt) * 6 - 0.4, p.browSkew * 0.5 - 0.8, 0), a = CGFloat(max(0, min(1, wanted)))
        guard a > 0.02 else { return }
        pen.turned(CGFloat(p.browTilt) * side * 57, around: c.x, c.y - lift) {
            pen.line(at(c.x - w, c.y - lift + 1.5), at(c.x, c.y - lift - 4), at(c.x + w, c.y - lift + 1.5), 4.4, ink.copy(alpha: a)!, ends: 0.3)
        }
    }

    /// A dark, shiny eye without a white.
    private func dot(_ pen: BuddyPen, _ c: CGPoint, _ side: CGFloat, _ s: CGSize, _ p: FaceParams, _ g: CGVector, _ blink: Double) {
        brow(pen, at(c.x, c.y - s.height - 7), side, s.width * 1.05, p)
        if p.whirl > 0.5 { return spiral(pen, c, max(s.width, s.height) * 1.05, side, p.roll) }
        if laughing(p), blink < 0.5 { return arc(pen, c, s.width * 1.3, up: true, 5.6) }
        let shut = closed(p, blink)
        if shut > 0.68 { return arc(pen, at(c.x, c.y + 2), s.width * 1.3, up: false, 5) }
        let w = s.width * CGFloat(p.pupil), h = s.height * CGFloat(p.pupil) * CGFloat(min(1, 1.14 - shut)), x = c.x + g.dx * 0.62, y = c.y + g.dy * 0.62
        let eye = BuddyPen.oval(x, y, w, h)
        pen.c.saveGState()
        if abs(p.lidTilt) > 0.05 {
            // The lid cuts the top at a slant: cross or worried.
            let drop = CGFloat(abs(p.lidTilt)) * 2.2, tilt = CGFloat(p.lidTilt) * side * 1.7, edge = y - h * (1 - drop)
            let cut = CGMutablePath(); cut.addLines(between: [at(x - 30, edge - 30 * tilt), at(x + 30, edge + 30 * tilt), at(x + 30, y + 40), at(x - 30, y + 40)])
            pen.c.addPath(cut); pen.c.clip()
        }
        pen.fill(eye, ink)
        pen.inside(eye) { pen.glow(x, y + h * 0.9, w * 1.2, BuddyPen.rgb(0xFFFFFF, 0.22)) }
        pen.fill(BuddyPen.oval(x - w * 0.28 + g.dx * 0.12, y - h * 0.38, w * 0.38, min(h, w * 1.25) * 0.36), BuddyPen.rgb(0xFFFFFF))
        pen.fill(BuddyPen.oval(x + w * 0.36, y + h * 0.36, w * 0.17, w * 0.17), BuddyPen.rgb(0xFFFFFF, 0.85))
        pen.c.restoreGState()
    }

    /// Archi's: no pupil, a green light that is brightest where it looks. Its brows are solid.
    private func ember(_ pen: BuddyPen, _ c: CGPoint, _ side: CGFloat, _ p: FaceParams, _ g: CGVector, _ blink: Double, ire: Double) {
        if Buddy3D.model(self) == nil {
            // Flat: the brows are drawn, and stern.
            let y = c.y - 13 - CGFloat(p.browRaise) * 0.6, in_ = laughing(p) ? -1 : 4 + CGFloat(p.lidTilt) * 5
            pen.line(at(c.x - side * 12, y + in_), at(c.x, y - 1), at(c.x + side * 12, y), 5.5, pen.t(0x4A5FAA), ends: 0.6)
        }
        if p.whirl > 0.5 { return spiral(pen, c, 9, side, p.roll) }
        if laughing(p), blink < 0.5 { return arc(pen, at(c.x, c.y + 1), 8, up: true, 3.6) }
        let shut = closed(p, blink)
        if shut > 0.68 { return arc(pen, at(c.x, c.y + 2), 8, up: false, 3.4) }
        let k = CGFloat(0.55 + 0.45 * p.pupil), w = 8.8 * k, h = 8.3 * k * CGFloat(min(1, 1.14 - shut)), x = c.x + g.dx * 0.2, y = c.y + g.dy * 0.2
        let e = BuddyPen.oval(x, y, w, h)
        pen.c.saveGState()
        if abs(p.lidTilt) > 0.05 {
            // The lid cuts the top at a slant: cross or worried.
            let drop = CGFloat(abs(p.lidTilt)) * 1.5, tilt = CGFloat(p.lidTilt) * side * 1.5, edge = y - h * (1 - drop)
            let cut = CGMutablePath(); cut.addLines(between: [at(x - 30, edge - 30 * tilt), at(x + 30, edge + 30 * tilt), at(x + 30, y + 40), at(x - 30, y + 40)])
            pen.c.addPath(cut); pen.c.clip()
        }
        let red = CGFloat(min(1, ire))
        func tone(_ calm: Int, _ cross: Int) -> CGColor { let a = BuddyPen.rgb(calm).components!, b = BuddyPen.rgb(cross).components!; return CGColor(srgbRed: a[0] + (b[0] - a[0]) * red, green: a[1] + (b[1] - a[1]) * red, blue: a[2] + (b[2] - a[2]) * red, alpha: 1) }
        pen.glow(x, y, 15 + 9 * CGFloat(max(0, ire - 1)), tone(0x9DFF6E, 0xFF4038).copy(alpha: 0.5 + 0.3 * red)!)
        pen.fill(e, tone(0x6BEA3A, 0xF0202A))
        pen.inside(e) { pen.glow(x + g.dx * 0.6, y + g.dy * 0.6, 9.5, tone(0xD6FF9E, 0xFFC9A8)) }
        pen.c.addPath(e); pen.c.setStrokeColor(pen.t(0x32437F, 0.9)); pen.c.setLineWidth(1.1); pen.c.strokePath()
        pen.c.restoreGState()
    }

    /// A white eye under a lid in the body's colour.
    private func lidded(_ pen: BuddyPen, _ c: CGPoint, _ side: CGFloat, _ s: CGSize, _ lid: CGColor, _ p: FaceParams, _ g: CGVector, _ blink: Double) {
        brow(pen, at(c.x, c.y - s.height - 7), side, s.width * 0.85, p)
        if p.whirl > 0.5 { pen.fill(BuddyPen.oval(c.x, c.y, s.width, s.height), BuddyPen.rgb(0xFFFFFF)); return spiral(pen, c, min(s.width, s.height) * 0.86, side, p.roll) }
        if laughing(p), blink < 0.5 { return arc(pen, c, s.width, up: true, 5.6) }
        let shut = closed(p, blink)
        if shut > 0.74 { return arc(pen, at(c.x, c.y + 3), s.width, up: false, 5) }
        let eye = BuddyPen.oval(c.x, c.y, s.width, s.height), iris = s.width * 0.66 * CGFloat(p.pupil)
        pen.fill(eye, BuddyPen.rgb(0xFFFFFF))
        let edge = c.y - s.height + 2 * s.height * CGFloat(max(0, shut)), tilt = CGFloat(p.lidTilt) * side * 1.2
        let span = s.width * sqrt(max(0.1, 1 - pow((edge - c.y) / s.height, 2))) + 1.2, bow: CGFloat = 3.5 * CGFloat(1 - shut)
        let a = at(c.x - span, edge - span * tilt), b = at(c.x + span, edge + span * tilt), middle = at(c.x, edge - bow * 2)
        pen.inside(eye) {
            let x = c.x + g.dx * 0.8, y = c.y + g.dy * 0.75 + s.height * 0.1
            pen.fill(BuddyPen.oval(x, y, iris, iris * 1.06), ink)
            pen.glow(x, y + iris * 0.8, iris, BuddyPen.rgb(0xFFFFFF, 0.28))
            pen.fill(BuddyPen.oval(x - iris * 0.3, y - iris * 0.3, iris * 0.33, iris * 0.33), BuddyPen.rgb(0xFFFFFF)); pen.fill(BuddyPen.oval(x + iris * 0.36, y + iris * 0.4, iris * 0.16, iris * 0.16), BuddyPen.rgb(0xFFFFFF, 0.85))
            if shut > 0.02 {
                let cover = CGMutablePath(); cover.move(to: at(a.x - 4, a.y - 60)); cover.addLine(to: a); cover.addQuadCurve(to: b, control: middle); cover.addLine(to: at(b.x + 4, b.y - 60)); cover.closeSubpath()
                pen.fill(cover, BuddyPen.rgb(0x000000, 0.0)); pen.fill(cover, lid)
            }
        }
        if shut > 0.02 { pen.line(a, middle, b, 4.6, ink, ends: 0.35) }
    }

    /// The one big eye of the fluff ball.
    private func bigEye(_ pen: BuddyPen, _ p: FaceParams, _ g: CGVector, _ blink: Double) {
        let c = eyes[0], r: CGFloat = 32
        if p.whirl > 0.5 { pen.fill(BuddyPen.oval(c.x, c.y, r, r), BuddyPen.rgb(0xFFFFFF)); return spiral(pen, c, r * 0.85, 1, p.roll, width: 5) }
        if laughing(p), blink < 0.5 { return arc(pen, at(c.x, c.y + 2), 27, up: true, 8) }
        let shut = closed(p, blink)
        if shut > 0.74 { return arc(pen, at(c.x, c.y + 2), 27, up: false, 6.5) }
        let eye = BuddyPen.oval(c.x, c.y, r, r), iris = 19 * CGFloat(0.5 + p.pupil / 2), x = c.x + g.dx * 1.5, y = c.y + g.dy * 1.4
        pen.fill(BuddyPen.oval(c.x, c.y + 1.5, r + 3, r + 3), pen.t(0x5A33BE, 0.55))
        pen.fade(eye, BuddyPen.rgb(0xFFFFFF), BuddyPen.rgb(0xE4E0FA), lean: 0)
        let edge = c.y - r + 2 * r * CGFloat(max(0, shut)), tilt = CGFloat(p.lidTilt) * 0, span = r * sqrt(max(0.1, 1 - pow((edge - c.y) / r, 2))) + 2, bow: CGFloat = 8 * CGFloat(1 - shut)
        let a = at(c.x - span, edge + span * tilt), b = at(c.x + span, edge + span * tilt)
        // Cross: the lid dips in the middle. Worried: it arches.
        let middle = at(c.x, edge - bow * 1.6 - CGFloat(p.lidTilt) * 90)
        pen.inside(eye) {
            let ball = BuddyPen.oval(x, y, iris, iris)
            pen.fade(ball, pen.t(0x0E9C86), pen.t(0x3FE0B4), lean: 0)
            pen.inside(ball) { for i in 0..<14 { let t = CGFloat(i) / 14 * 2 * .pi; pen.line(at(x + cos(t) * iris * 0.5, y + sin(t) * iris * 0.5), at(x + cos(t) * iris * 0.7, y + sin(t) * iris * 0.7), at(x + cos(t) * iris * 0.92, y + sin(t) * iris * 0.92), 1.4, pen.t(0x0A6F62, 0.5)) } }
            pen.fill(BuddyPen.oval(x, y, iris * 0.56 * CGFloat(p.pupil), iris * 0.56 * CGFloat(p.pupil)), ink)
            pen.fill(BuddyPen.oval(x - 6, y - 7, 5.4, 5.4), BuddyPen.rgb(0xFFFFFF)); pen.fill(BuddyPen.oval(x + 7, y + 7, 2.4, 2.4), BuddyPen.rgb(0xFFFFFF, 0.85))
            if shut > 0.02 {
                let cover = CGMutablePath(); cover.move(to: at(a.x - 6, a.y - 90)); cover.addLine(to: a); cover.addQuadCurve(to: b, control: middle); cover.addLine(to: at(b.x + 6, b.y - 90)); cover.closeSubpath()
                pen.fill(cover, pen.t(0x8E66EE))
            }
        }
        if shut > 0.02 { pen.line(a, middle, b, 5, ink, ends: 0.35) }
        if abs(p.browTilt) > 0.2 || p.browSkew > 4 {
            let dip = CGFloat(p.browTilt) * -26
            pen.line(at(c.x - 21, c.y - r - 7 - dip * 0.4), at(c.x, c.y - r - 12 + dip), at(c.x + 21, c.y - r - 7 - dip * 0.4 - CGFloat(p.browSkew)), 6, ink, ends: 0.3)
        }
    }

    private func fangs(_ pen: BuddyPen, _ p: FaceParams) {
        let c = at(100, 137), open = p.mouthOpen >= 2.2 && p.mouthCurve > 2
        mouth(pen, at(c.x, open ? c.y - 4 : c.y), p, 1.25)
        guard p.mouthOpen < 2.2 || open else { return }
        let w = max(CGFloat(p.mouthWidth) * 0.28, 5.2), y = c.y + (open ? -2 : CGFloat(p.mouthCurve) * 0.5 - 0.5)
        for side: CGFloat in [-1, 1] {
            let x = c.x + side * w
            let tooth = CGMutablePath(); tooth.move(to: at(x - 4, y)); tooth.addQuadCurve(to: at(x + side * 0.6, y + 9), control: at(x - 3, y + 6)); tooth.addQuadCurve(to: at(x + 4, y), control: at(x + 3, y + 6)); tooth.closeSubpath()
            pen.fill(tooth, BuddyPen.rgb(0xFFFFFF))
        }
    }

    private func mouth(_ pen: BuddyPen, _ c: CGPoint, _ p: FaceParams, _ s: CGFloat) {
        let w = CGFloat(p.mouthWidth) / 2 * s, bend = CGFloat(p.mouthCurve) * s, open = CGFloat(p.mouthOpen) * s
        if p.mouthOpen < 2.2 {
            // A smirk on those who are above it all.
            let skew: CGFloat = (self == .planet || self == .octopus) && p.mouthCurve > 0 ? 2.6 : 0
            pen.line(at(c.x - w, c.y - bend * 0.5 + skew), at(c.x + skew, c.y + bend * 1.35), at(c.x + w, c.y - bend * 0.5 - skew), 4.6, ink, ends: 0.5)
            if self == .sun, p.mouthCurve > 4 { for side: CGFloat in [-1, 1] { let x = c.x + side * w, y = c.y - bend * 0.5; pen.line(at(x - side * 4.5, y - 3.5), at(x + side * 1, y - 2.5), at(x + side * 4, y + 2.5), 4, ink) } }
        } else if p.mouthCurve > 2 {
            let h = open * 3.5, top = c.y - h * 0.4, shape = CGMutablePath()
            shape.move(to: at(c.x - w * 0.94, top - 1.5)); shape.addQuadCurve(to: at(c.x + w * 0.94, top - 1.5), control: at(c.x, top + h * 0.2))
            shape.addQuadCurve(to: at(c.x + w, top + 2), control: at(c.x + w * 1.06, top - 2))
            shape.addCurve(to: at(c.x - w, top + 2), control1: at(c.x + w * 0.86, top + h * 1.2), control2: at(c.x - w * 0.86, top + h * 1.2))
            shape.addQuadCurve(to: at(c.x - w * 0.94, top - 1.5), control: at(c.x - w * 1.06, top - 2)); shape.closeSubpath()
            pen.fill(shape, ink)
            pen.inside(shape) {
                pen.fill(BuddyPen.oval(c.x + w * 0.06, top + h * 1.02, w * 0.66, h * 0.42), BuddyPen.rgb(0xFF7290))
                if self == .sun { pen.fill("M60 90L140 90L134 \(top + 5)Q100 \(top + 13) 66 \(top + 5)Z", BuddyPen.rgb(0xFFFFFF)) }
            }
        } else {
            let shape = BuddyPen.oval(c.x, c.y + 1, w * 0.72, open * 1.3)
            pen.fill(shape, ink)
            if open > 4 { pen.inside(shape) { pen.fill(BuddyPen.oval(c.x, c.y + open * 1.25, w * 0.55, open * 0.6), BuddyPen.rgb(0xFF7290)) } }
        }
    }

    /// A dizzy eye: a spiral that turns. The two eyes turn opposite ways.
    private func spiral(_ pen: BuddyPen, _ c: CGPoint, _ r: CGFloat, _ side: CGFloat, _ roll: Double, width: CGFloat = 3.4) {
        let s = CGMutablePath(), n = 40
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n), a = side * (t * 4.4 * .pi + CGFloat(roll)), d = r * (0.08 + 0.92 * t)
            let q = at(c.x + cos(a) * d, c.y + sin(a) * d)
            i == 0 ? s.move(to: q) : s.addLine(to: q)
        }
        pen.c.saveGState(); pen.c.setLineCap(.round); pen.c.setLineJoin(.round); pen.c.setStrokeColor(ink); pen.c.setLineWidth(width); pen.c.addPath(s); pen.c.strokePath(); pen.c.restoreGState()
    }

    private func snore(_ pen: BuddyPen, _ a: CGFloat) {
        let color: CGColor = switch self {
        case .planet: pen.t(0xFFD77A, a)
        case .ghost: pen.t(0xC6B9F1, a)
        case .fluff: pen.t(0x9C74F7, a)
        case .sun: BuddyPen.rgb(0xC96A00, a)
        case .octopus: pen.t(0x14A2BA, a)
        case .axolotl: pen.t(0xEC5A63, a)
        case .cat, .cat3d: pen.t(0xE07A2A, a)
        case .archi: pen.t(0x2AA39C, a)
        case .cactus: pen.t(0x3FA15A, a)
        case .terminal: BuddyPen.rgb(0x2FB872, a)
        case .laptop: pen.t(0x2D5BD8, a)
        case .mochi, .screen: pen.t(0xE3648C, a)
        }
        for (x, y, s) in [(166.0, 34.0, 11.0), (182.0, 16.0, 7.5)] {
            let y = self == .mochi ? y + 34 : y, w: CGFloat = s * 0.3
            let z = CGMutablePath(); z.addLines(between: [at(x, y), at(x + s, y), at(x, y + s), at(x + s, y + s)])
            // A light edge first: it has to show on any wallpaper.
            for (c, width) in [(BuddyPen.rgb(0xFFFFFF, 0.9 * a), w + 3), (color, w)] { pen.c.setStrokeColor(c); pen.c.setLineWidth(width); pen.c.setLineCap(.round); pen.c.setLineJoin(.round); pen.c.addPath(z); pen.c.strokePath() }
        }
    }

    // MARK: The screen's face, in dots of light

    private static func pixels(_ mood: Mood) -> (left: [String], right: [String], mouth: [String]) {
        let open = [".##.", "####", "####", "####", ".##."], shut = ["....", "....", "....", "####"]
        func flip(_ rows: [String]) -> [String] { rows.map { String($0.reversed()) } }
        let cross = ["#...", "###.", "####", ".###"]
        switch mood {
        case .bored: return (open, open, ["#......#", ".######."])
        case .curious: return (open, ["####", "####", "####", "####", "####"], ["..##..", "..##.."])
        case .sleepy: return (shut, shut, ["..##.."])
        case .happy: return (["....", ".##.", "#..#", "#..#"], ["....", ".##.", "#..#", "#..#"], ["########", "########", ".######.", "..####.."])
        case .surprised: return ([".##.", "#..#", "#..#", "#..#", ".##."], [".##.", "#..#", "#..#", "#..#", ".##."], [".##.", "#..#", ".##."])
        case .annoyed: return (cross, flip(cross), [".######.", "#......#"])
        case .thinking: return (open, open, ["##.##.##"])
        case .working: return (["#...", ".##.", "...#", ".##.", "#..."], ["....", "....", "....", "....", "####"], ["##########"])
        case .asking: return (open, open, [".##.", "####", ".##."])
        case .worried: return (["#..#", ".##.", ".##.", "#..#"], ["#..#", ".##.", ".##.", "#..#"], [".##..##.", "#..##..#"])
        case .talking: return (open, open, ["########", ".######.", "..####.."])
        case .reading: return (["....", "####", "####", ".##."], ["....", "####", "####", ".##."], [".####."])
        case .scratching: return (open, ["....", "....", "####", "####"], ["#..##..", ".##..##"])
        case .carried: return ([".##.", "#..#", "#..#", "#..#", ".##."], [".##.", "#..#", "#..#", "#..#", ".##."], [".######.", "########", "########", ".######."])
        case .walking: return (open, open, ["#....#", ".####."])
        case .pullUp: return (["....", "....", "####", "####"], ["....", "....", "####", "####"], ["########", "#.#.#.##"])
        case .drinking: return (shut, shut, ["..##..", "..##.."])
        case .itching: return (["#...", ".##.", "...#", ".##.", "#..."], ["...#", ".##.", "#...", ".##.", "...#"], ["#....#", ".####."])
        case .dizzy: return (["####", "#...", "#.##", "#..#", "####"], flip(["####", "#...", "#.##", "#..#", "####"]), [".#..#.", "#.##.#"])
        case .sulking: return (["....", "####", ".##."], ["....", "####", ".##."], ["..####..", ".#....#."])
        case .eating: return (["....", ".##.", "#..#", "#..#"], ["....", ".##.", "#..#", "#..#"], [".####.", "#....#", ".####."])
        case .giggling: return (["#...", ".##.", "...#", ".##.", "#..."], flip(["#...", ".##.", "...#", ".##.", "#..."]), [".######.", "########", ".######."])
        case .sneezing: return (["....", "....", "####", "...."], ["....", "....", "####", "...."], [".##.", "#..#", ".##."])
        case .startled: return (["....", ".##.", ".##.", "...."], ["....", ".##.", ".##.", "...."], ["#.#.#.#", ".#.#.#."])
        case .hanging: return ([".##.", "#..#", "#.##", ".##."], flip([".##.", "#..#", "#.##", ".##."]), [".####.", "#....#"])
        case .basking: return (["....", "....", "#..#", ".##."], ["....", "....", "#..#", ".##."], ["#......#", ".######."])
        case .dozing: return (shut, shut, [".##.", "#..#", ".##."])
        case .lonely: return (["....", "####", ".##.", "...."], ["....", "####", ".##.", "...."], ["..####..", ".#....#."])
        case .yawning: return (shut, shut, [".####.", "#....#", "#....#", ".####."])
        case .full: return (["....", ".##.", "#..#", "...."], ["....", ".##.", "#..#", "...."], ["#......#", ".######."])
        }
    }

    private func drawPixels(_ pen: BuddyPen, _ mood: Mood, _ p: FaceParams, _ g: CGVector, _ blink: Double) {
        let cell: CGFloat = 5.6, color = mood == .worried ? BuddyPen.rgb(0xFF8F70) : ink
        var art = Self.pixels(mood)
        if mood == .talking { art.mouth = p.mouthOpen < 2 ? ["########"] : p.mouthOpen < 3.4 ? ["########", ".######."] : art.mouth }
        let lights = CGMutablePath()
        func put(_ rows: [String], _ x: CGFloat, _ y: CGFloat) {
            for (r, row) in rows.enumerated() { for (i, dot) in row.enumerated() where dot == "#" { lights.addPath(BuddyPen.box(x + CGFloat(i) * cell, y + CGFloat(r) * cell, cell - 0.9, cell - 0.9, 1.3)) } }
        }
        // The eyes step a whole dot at a time, as on a real screen of dots.
        let still = mood == .working || mood == .sleepy || mood == .itching, dx = still ? 0 : (g.dx / 3.4).rounded() * cell * 0.75, dy = still ? 0 : (-g.dy / 3.4).rounded() * cell * 0.75
        let eyes = blink > 0.45 && ![.happy, .working, .itching].contains(mood) ? (["....", "....", "####"], ["....", "....", "####"]) : (art.left, art.right)
        put(eyes.0, 73 - cell * 2 + dx, 62 + dy); put(eyes.1, 127 - cell * 2 + dx, 62 + dy)
        let w = CGFloat(art.mouth[0].count) * cell
        put(art.mouth, 100 - w / 2 + dx * 0.4, 106 + dy * 0.3)
        pen.c.saveGState()
        pen.c.setShadow(offset: .zero, blur: 7, color: color.copy(alpha: 0.75)!)
        pen.fill(lights, color)
        pen.c.restoreGState()
        if mood == .sleepy { for (x, y) in [(138.0, 62.0), (147.0, 54.0)] { pen.c.setStrokeColor(color); pen.c.setLineWidth(2); let z = CGMutablePath(), s = x > 140 ? 4.5 : 6.5; z.addLines(between: [at(x, y), at(x + s, y), at(x, y + s), at(x + s, y + s)]); pen.c.addPath(z); pen.c.strokePath() } }
    }
}
