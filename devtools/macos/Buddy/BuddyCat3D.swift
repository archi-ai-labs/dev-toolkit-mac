import AppKit
import SceneKit
import simd

/// The solid cat: the flat cat's face and colours on a round body (see Buddy3D.swift).
final class SolidCat: Buddy3D {
    private let tail = SCNNode()
    private let back = SCNMaterial(), fur = SCNMaterial(), ear = SCNMaterial(), belly = SCNMaterial(), rump = SCNMaterial(), feet = SCNMaterial(), nose = SCNMaterial(), hair = SCNMaterial(), ringed = SCNMaterial()
    private var rightEar = SCNMaterial(), tailShown: Float?
    private static let coat = CGRect(x: 60, y: 110, width: 80, height: 76), lobe = CGRect(x: 30, y: 12, width: 64, height: 72)

    init?() {
        super.init(Form(neck: V(0, -20, 0), hips: V(0, -66, 0), mask: CGRect(x: 28, y: 32, width: 144, height: 112), shoulder: V(26, -34, 5), arm: 44, sleeve: (17, 13.5, 11.5),
                        page: V(40, -58, 41), temple: V(52, 10, 36), ear: V(63, 3, 24), book: V(0, -57, 47), cup: V(25, -19, 60)))
    }

    /// The front of the head at this place, as far as it sticks out.
    private static func skull(_ a: Float, _ b: Float) -> V {
        // a: from the top down, b: around. A little squarer than a ball, fuller at the cheeks.
        func soft(_ x: Float, _ e: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), e) }
        let y = soft(cos(a), 0.94), ring = pow(max(0, sin(a)), 0.86)
        var p = V(66 * ring * soft(cos(b), 0.94), 49 * y + 11, 50 * ring * soft(sin(b), 0.94))
        p.x *= 1 - 0.05 * y
        if p.z > 0 { let dx = p.x / 25, dy = (p.y + 15) / 14; p.z += 8 * exp(-(dx * dx + dy * dy)) }   // the muzzle
        return p
    }

    override func build() {
        for m in [back, fur, ear, belly, rump, feet, nose, hair, ringed] { Self.soft(m) }
        nose.specular.contents = NSColor(white: 0.6, alpha: 1); nose.shininess = 0.6
        hair.lightingModel = .constant

        // Head: the front half wears the face, the back half only the coat. They meet at the sides, in one colour.
        skull.append(Self.surface(32, 32, face, canvas: form.mask, centre: { _ in V(0, 11, 0) }) { u, v in Self.skull(u * .pi, v * .pi) })
        skull.append(Self.surface(24, 24, back, canvas: form.mask, centre: { _ in V(0, 11, 0) }) { u, v in Self.skull(u * .pi, .pi + v * .pi) })
        skull.forEach(head.addChildNode)
        head.addChildNode(Self.ball(V(0, -5.5, 57.5), V(5, 3.4, 3), nose, 12))
        for side: Float in [-1, 1] {
            // Ears: a wide foot, a soft tip leaning out, hollow in front.
            let foot = V(side * 36, 38, -4), tip = V(side * 48, 80, -4)
            let e = Self.surface(16, 20, ear, canvas: Self.lobe, centre: { u in foot + (tip - foot) * (u * 0.9) }) { u, v in
                let a = v * 2 * .pi, r = pow(max(0, 1 - pow(u, 1.45)), 0.62), c = foot + (tip - foot) * u
                let z = sin(a) * 11 * r
                return c + V(cos(a) * 24 * r, 0, z > 0 ? z * (0.35 + 0.65 * abs(cos(a))) : z)
            }
            if side > 0 {   // the paint is drawn for the left ear
                let g = e.geometry!.copy() as! SCNGeometry, m = ear.copy() as! SCNMaterial
                m.diffuse.contentsTransform = SCNMatrix4MakeScale(1, 1, 1); g.materials = [m]; e.geometry = g; rightEar = m
            }
            head.addChildNode(e)
            for dy: Float in [-1, 1] {
                let y: Float = -11 - dy * 4
                let w = Self.tube([V(side * 32, y, 47), V(side * 46, y + 1 - dy * 1.5, 48), V(side * 58, y + 2 - dy * 3, 44), V(side * 72, y + 2 - dy * 6, 36)], (1.7, 1.3, 0.7), hair, 16)
                w.castsShadow = false; head.addChildNode(w)
            }
        }
        // Body: an egg, wider at the bottom, with a cream belly.
        for (m, half) in [(belly, Float(0)), (rump, .pi)] {
            trunk.append(Self.surface(20, 20, m, canvas: Self.coat, centre: { _ in V(0, -50, 0) }) { u, v in
                let a = u * .pi, b = half + v * .pi, y = cos(a), w = 1 - 0.13 * y
                return V(33 * sin(a) * cos(b) * w, -48 + 31 * y, 27 * sin(a) * sin(b) * w)
            })
        }
        trunk.forEach(torso.addChildNode)
        torso.addChildNode(tail)
        for (i, side) in [Float(-1), 1].enumerated() {
            let hip = V(side * 19, -66, 2), n = legs[i]
            self.hip(i, hip)
            n.addChildNode(Self.tube([hip, hip + V(0, -4, 1), hip + V(side, -7, 2), hip + V(side, -10, 3)], (22, 20, 18), fur, 14))
            n.addChildNode(Self.ball(V(side * 21, -80, 10), V(14.5, 8.5, 17), feet))
            // A paw: a soft ball and three toes. Its fingers point down (-y), their tops to the front (z).
            paws[i].addChildNode(Self.ball(V(0, 0, 0), V(8.4, 8.6, 8), feet, 10))
            for x: Float in [-1, 0, 1] { paws[i].addChildNode(Self.ball(V(x * 4.7, -5.6 + abs(x) * 1.3, 2.6), V(3.5, 3.9, 3.7), feet, 6)) }
        }
    }

    // MARK: Paint

    private static let top = 0xFFCB8C, low = 0xF7A556, stripe = 0xD9712A

    /// The coat of the head, without the face.
    private func coat(_ pen: BuddyPen, front: Bool) {
        pen.fade(CGPath(rect: form.mask.insetBy(dx: -4, dy: -4), transform: nil), pen.t(Self.top), pen.t(Self.low), lean: 0)
        for (x, h) in [(86.0, 15.0), (100, 20), (114, 15)] { let y = 38.0, h = front ? h + 5 : 40; pen.line(CGPoint(x: x, y: y), CGPoint(x: x, y: y + h * 0.6), CGPoint(x: x, y: y + h), 4.6, pen.t(Self.stripe, 0.75), ends: 0.8) }
        for side: CGFloat in [-1, 1] { for y: CGFloat in [96, 108] where !front { pen.line(CGPoint(x: 100 + side * 62, y: y), CGPoint(x: 100 + side * 48, y: y + 3), CGPoint(x: 100 + side * 34, y: y + 2), 4, pen.t(Self.stripe, 0.55)) } }
        if front { pen.fill(BuddyPen.oval(100, 115, 27, 16.5), pen.t(0xFFF3E2, 0.96)) }
    }

    override func coat(_ pen: BuddyPen) { coat(pen, front: true) }
    /// What else would a cat read about: a fish.
    override func emblem(_ p: BuddyPen) {
        p.fill("M9 22Q18 12 27 22L33 16L33 28L27 22Q18 32 9 22Z", BuddyPen.rgb(0xF7D27A)); p.fill(BuddyPen.oval(14.5, 20.6, 1.4, 1.4), BuddyPen.rgb(0x2B4AA3))
    }

    override func dye(_ turn: CGFloat) {
        let pen = { (hex: Int) in NSColor(cgColor: BuddyPen.rgb(BuddyPen.turned(hex, by: turn)))! }
        fur.diffuse.contents = pen(0xFBB469); feet.diffuse.contents = pen(0xFFD2A0); nose.diffuse.contents = pen(0xF27A8A)
        hair.diffuse.contents = pen(0x9A6238)
        back.diffuse.contents = paint(form.mask, 2, turn: turn) { self.coat($0, front: false) }
        for m in [belly, rump] {
            m.diffuse.contents = paint(Self.coat, 3, turn: turn) { p in
                // Darker under the chin, where the head keeps the light away.
                p.fill(CGPath(rect: Self.coat.insetBy(dx: -2, dy: -2), transform: nil), p.t(0xFBB469))
                p.fade(CGPath(rect: CGRect(x: 56, y: 106, width: 88, height: 40), transform: nil), p.t(0xD98138), p.t(0xFBB469), lean: 0)
                if m === belly { p.fill(BuddyPen.oval(100, 158, 19, 16.5), p.t(0xFFF1DC, 0.95)) }
            }
        }
        for (m, mirror) in [(ear, false), (rightEar, true)] {
            let r = mirror ? CGRect(x: 200 - Self.lobe.maxX, y: Self.lobe.minY, width: Self.lobe.width, height: Self.lobe.height) : Self.lobe
            m.diffuse.contents = paint(r, 3, turn: turn, mirror: mirror) { p in
                p.fade(CGPath(rect: Self.lobe, transform: nil), p.t(0xFFC27F), p.t(0xFBB469), lean: 0)
                p.fill("M47 66Q43 42 53 30Q68 38 80 56Q64 66 47 66Z", p.t(0xFFA3A8))
            }
            if mirror { m.diffuse.contentsTransform = SCNMatrix4MakeTranslation((Self.lobe.minX - r.minX) / r.width, 0, 0) }
        }
        // Stripes on the forearm: they keep it apart from the face behind it.
        sleeve.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 8, height: 100), 3, turn: turn) { p in
            p.fade(CGPath(rect: CGRect(x: -1, y: -1, width: 10, height: 102), transform: nil), p.t(0xFBB469), p.t(0xF29D4B), lean: 0)
            for y: CGFloat in [50, 63] { p.fill(CGPath(rect: CGRect(x: -1, y: y, width: 10, height: 6), transform: nil), p.t(Self.stripe, 0.8)) }
        }
        ringed.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 8, height: 100), 3, turn: turn) { p in
            p.fill(CGPath(rect: CGRect(x: -1, y: -1, width: 10, height: 102), transform: nil), p.t(0xFBAE60))
            for y: CGFloat in [44, 58, 72] { p.fill(CGPath(rect: CGRect(x: -1, y: y, width: 10, height: 6), transform: nil), p.t(Self.stripe, 0.75)) }
            p.fill(CGPath(rect: CGRect(x: -1, y: 87, width: 10, height: 14), transform: nil), p.t(0xFFE3BD))
        }
    }

    override func pose(_ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ g: CGVector, _ beat: Double) {
        super.pose(who, mood, p, g, beat)
        let gx = CGFloat(g.dx) / BuddyArt.reach.width, rest = CGFloat(p.rest), held = CGFloat(min(1, p.held))
        // The tail swings the other way, and hangs when it is carried.
        let swing = Float((-gx * 9) * 2).rounded() / 2 + Float(rest) * 0.5 + Float(held) * 100
        if swing != tailShown {
            tailShown = swing
            let s = Float(-gx * 9), q = held > 0.5 ? [V(16, -64, -16), V(38, -70, -26), V(50, -84, -24), V(62, -74, -18)]
                : [V(16, -62, -16), V(62 + s * 0.3, -66, -28), V(86 + s, -34, -24), V(68 + s * 1.3, -2 - 16 * Float(rest), -18)]
            tail.geometry = Self.limb(q, (15, 14, 12), ringed, 26)
        }
    }
}
