import AppKit
import SceneKit
import simd

/// The troll warrior: teal skin, a crest, gold and black armour, purple cloth, horns behind its back (see Buddy3D.swift).
final class SolidTroll: Buddy3D {
    /// The measures of a design.
    struct Plan {
        var eyeY: CGFloat, eyeGap: CGFloat, mouthY: CGFloat
        var head: V, skull: V          // its middle, and how far it goes to each side
        var shoulder: V, top: Float, hip: Float, chest: Float, waist: Float
        var ear: [V], horn: [V], hornWidth: Float
        var plate: (long: Float, wide: Float, high: Float, lift: Float, tilt: Float, tiers: Int)
        var crest: Int, hair: (root: Int, tip: Int), eye: CGFloat
    }
    static let plans = [
        // Sturdy: a big head on a short, strong body.
        Plan(eyeY: 88, eyeGap: 19, mouthY: 118, head: V(0, 9, 0), skull: V(45, 38, 40), shoulder: V(31, -33, 3), top: -20, hip: -62, chest: 31, waist: 22,
             ear: [V(38, 8, -4), V(58, 14, -8), V(70, 23, -12), V(80, 37, -17)], horn: [V(20, -34, -30), V(66, -30, -38), V(92, 10, -40), V(66, 60, -36)], hornWidth: 17,
             plate: (47, 21, 19, 11, 0.02, 2), crest: 0, hair: (0x2B1F52, 0x7A4BC4), eye: 1),
        // Proud: a smaller head, a long body, wide pointed plates, high horns.
        Plan(eyeY: 73, eyeGap: 14, mouthY: 96, head: V(0, 25, 0), skull: V(33, 30, 31), shoulder: V(32, -17, 2), top: -5, hip: -52, chest: 32, waist: 19,
             ear: [V(27, 25, -4), V(42, 33, -8), V(54, 43, -11), V(65, 60, -15)], horn: [V(18, -16, -28), V(74, -26, -36), V(94, 18, -36), V(76, 60, -34)], hornWidth: 15,
             plate: (56, 20, 14, 17, 0.0, 2), crest: 1, hair: (0x4E1147, 0xD0408E), eye: 0.86),
        // Young: a very big head, wide ears, short horns like wings.
        Plan(eyeY: 90, eyeGap: 22, mouthY: 121, head: V(0, 8, 0), skull: V(52, 42, 44), shoulder: V(28, -39, 3), top: -28, hip: -66, chest: 28, waist: 23,
             ear: [V(44, 4, -4), V(64, 6, -8), V(78, 10, -10), V(90, 20, -13)], horn: [V(20, -44, -28), V(58, -58, -36), V(88, -40, -36), V(84, -6, -32)], hornWidth: 15,
             plate: (39, 19, 17, 6, -0.12, 1), crest: 2, hair: (0x0E3546, 0x2F8FA6), eye: 1.12),
    ]
    static var plan = plans[0]
    private let plan = SolidTroll.plan

    private let back = SCNMaterial(), hide = SCNMaterial(), trunkSkin = SCNMaterial(), lobe = SCNMaterial(), hair = SCNMaterial(), whisker = SCNMaterial(), cloth = SCNMaterial(), cape = SCNMaterial()
    private let ivory = SCNMaterial(), horn = SCNMaterial(), gold = SCNMaterial(), rim = SCNMaterial(), plate = SCNMaterial(), gem = SCNMaterial(), guardPlate = SCNMaterial(), leather = SCNMaterial()
    private let brows = [SCNNode(), SCNNode()], plates = [SCNNode(), SCNNode()], braids = [SCNNode(), SCNNode()], apron = SCNNode(), cloak = SCNNode(), beard = SCNNode()

    init?() {
        let p = SolidTroll.plan, h = p.head, r = p.skull
        super.init(Form(neck: V(0, h.y - r.y + 6, 0), hips: V(0, p.hip, 0), mask: CGRect(x: 100 - CGFloat(r.x) - 6, y: 100 - CGFloat(h.y + r.y) - 6, width: CGFloat(r.x) * 2 + 12, height: CGFloat(r.y) * 2 + 12),
                        shoulder: p.shoulder, arm: 41, sleeve: (17, 17, 14),
                        page: V(38, p.shoulder.y - 24, 44), temple: V(r.x * 0.86, h.y + 6, 34), ear: V(r.x + 8, h.y, 20), book: V(0, p.shoulder.y - 23, 50), cup: V(25, h.y - r.y * 0.6, 60)))
    }

    // MARK: Shapes

    /// A smooth line through these points.
    private static func curve(_ p: [V], _ n: Int) -> [V] {
        (0...n).map { i in
            let t = Float(i) / Float(n) * Float(p.count - 1), k = min(p.count - 2, Int(t)), u = t - Float(k)
            let a = p[k], b = p[k + 1], m0 = k > 0 ? (b - p[k - 1]) / 2 : b - a, m1 = k + 2 < p.count ? (p[k + 2] - a) / 2 : b - a
            let u2 = u * u, u3 = u2 * u
            let first = (2 * u3 - 3 * u2 + 1) * a + (u3 - 2 * u2 + u) * m0
            return first + (3 * u2 - 2 * u3) * b + (u3 - u2) * m1
        }
    }
    /// Round along a line, as thick as `radius` says (0...1 along it); `flat` presses it in depth.
    private static func cord(_ line: [V], _ material: SCNMaterial, around: Int = 12, flat: Float = 1, _ radius: @escaping (Float) -> Float) -> SCNNode {
        let n = line.count - 1
        func way(_ i: Int) -> V { simd_normalize(line[min(n, i + 1)] - line[max(0, i - 1)]) }
        var side = simd_normalize(simd_cross(way(0), abs(way(0).z) > 0.9 ? V(0, 1, 0) : V(0, 0, 1))), frame: [(V, V)] = []
        for i in 0...n { let w = way(i); side = simd_normalize(side - w * simd_dot(side, w)); frame.append((side, simd_cross(side, w))) }
        return surface(n, around, material, centre: { u in let t = u * Float(n), i = min(n - 1, Int(t)); return mix(line[i], line[i + 1], t - Float(i)) }) { u, v in
            let t = u * Float(n), i = min(n - 1, Int(t)), k = t - Float(i), a = v * 2 * .pi, r = radius(u)
            return mix(line[i], line[i + 1], k) + (mix(frame[i].0, frame[i + 1].0, k) * cos(a) + mix(frame[i].1, frame[i + 1].1, k) * sin(a) * flat) * r
        }
    }
    /// Full at the foot, then to a soft point.
    private static func spike(_ u: Float, _ w: Float) -> Float { w * pow(max(0, 1 - pow(u, 1.7)), 0.8) * min(1, 0.55 + u * 4) }

    private func skullAt(_ a: Float, _ b: Float) -> V {
        func soft(_ x: Float, _ e: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), e) }
        let r = plan.skull, y = soft(cos(a), 0.94), ring = pow(max(0, sin(a)), 0.84)
        var p = V(r.x * ring * soft(cos(b), 0.92), r.y * y, r.z * ring * soft(sin(b), 0.94))
        // A strong jaw, narrower at the temples; the lower face comes forward.
        p.x *= 1 - 0.09 * y - 0.1 * pow(max(0, -y), 3)
        if p.z > 0 { let dx = p.x / (r.x * 0.52), dy = (p.y + r.y * 0.48) / (r.y * 0.42); p.z += 8 * exp(-(dx * dx + dy * dy)) }
        return p + plan.head
    }
    /// How far the front of the head sticks out here.
    private func front(_ x: Float, _ y: Float) -> Float {
        let r = plan.skull, q = 1 - pow(abs(x / r.x), 2.3) - pow(abs((y - plan.head.y) / r.y), 2.3), dx = x / (r.x * 0.52), dy = (y - plan.head.y + r.y * 0.48) / (r.y * 0.42)
        return r.z * pow(max(0, q), 0.46) + 8 * exp(-(dx * dx + dy * dy))
    }

    override func build() {
        for m in [back, hide, trunkSkin, lobe, hair, whisker, cloth, cape, leather] { Self.soft(m) }
        for m in [ivory, horn, gem] { Self.soft(m); m.specular.contents = NSColor(white: 0.75, alpha: 1); m.shininess = 0.7 }
        for m in [face, back, hide, trunkSkin, lobe, sleeve] { m.specular.contents = NSColor(white: 0.24, alpha: 1); m.shininess = 0.4 }
        for m in [gold, rim, plate, guardPlate] {
            m.lightingModel = .blinn; m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0xA8701C)); m.specular.contents = NSColor(cgColor: BuddyPen.rgb(0xFFE7A8)); m.shininess = 0.75
            m.reflective.contents = Self.workshop; m.reflective.intensity = 0.85; m.isDoubleSided = m === plate || m === guardPlate
            m.multiply.wrapS = .clamp; m.multiply.wrapT = .clamp
        }
        cloth.isDoubleSided = true; cape.isDoubleSided = true
        ivory.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0xFFF1D2)); leather.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x3A2A33))
        let pl = plan, h = pl.head, r = pl.skull

        // Head.
        skull.append(Self.surface(32, 32, face, canvas: form.mask, centre: { _ in h }) { u, v in self.skullAt(u * .pi, v * .pi) })
        skull.append(Self.surface(24, 24, back, canvas: form.mask, centre: { _ in h }) { u, v in self.skullAt(u * .pi, .pi + v * .pi) })
        skull.forEach(head.addChildNode)
        let eyeY = 100 - Float(pl.eyeY), gap = Float(pl.eyeGap), mouth = 100 - Float(pl.mouthY), k = r.x / 45
        // A long nose with wide wings.
        let bridge = eyeY + 3, tip = mouth + 11 * k
        head.addChildNode(Self.cord(Self.curve([V(0, bridge, front(0, bridge) - 3), V(0, (bridge + tip) / 2, front(0, tip) + 4), V(0, tip, front(0, tip) + 8), V(0, tip - 4 * k, front(0, tip) + 3)], 16), hide) { u in (3 + 3.7 * sin(min(1, u * 1.02) * .pi * 0.62)) * k * pow(max(0, 1 - pow(u, 7)), 0.5) })
        for s: Float in [-1, 1] { head.addChildNode(Self.ball(V(s * 5.6 * k, tip - 0.6, front(6, tip) + 2.8), V(3.7, 3.2, 3.9) * k, hide, 9)) }
        for (i, s) in [Float(-1), 1].enumerated() {
            // Brow: a heavy ridge, moved by the mood.
            let y = eyeY + 12 * k, b = brows[i], at = V(s * gap, y, front(gap, y))
            b.position = SCNVector3(at); head.addChildNode(b)
            b.addChildNode(Self.cord(Self.curve([V(-s * 13 * k, -3.2, 3.2), V(-s * 5 * k, 0.4, 3), V(s * 5 * k, 2.4, 0), V(s * 14 * k, 1.4, -8)], 14), hair) { u in 3.7 * k * pow(max(0, sin((0.06 + 0.9 * u) * .pi)), 0.55) })
            // Ears: long, pointed, hollow in front, with a gold ring.
            let e = pl.ear.map { V($0.x * s, $0.y, $0.z) }, line = Self.curve(e, 20)
            head.addChildNode(Self.cord(line, hide, around: 16, flat: 0.42) { u in 13.5 * k * pow(max(0, 1 - pow(u, 1.25)), 0.72) * min(1, 0.72 + u * 1.6) })
            let inner = Self.curve(e.enumerated().map { $1 + V(-s * Float($0) * 0.8, -Float($0) * 0.6, 4.6 - Float($0) * 0.95) }, 16)
            head.addChildNode(Self.cord(inner, lobe, around: 12, flat: 0.5) { u in 8.2 * k * pow(max(0, 1 - pow(u, 1.2)), 0.8) * min(1, 0.5 + u * 2) })
            let ring = SCNTorus(ringRadius: 4.2, pipeRadius: 1.25); ring.ringSegmentCount = 20; ring.pipeSegmentCount = 8; ring.materials = [gold]
            let q = SCNNode(geometry: ring); q.simdPosition = line[10] + V(0, -8.5 * k, 3); q.eulerAngles.x = .pi / 2; head.addChildNode(q)
            // Tusks, up from the lower lip.
            let foot = V(s * 13.5 * k, mouth - 5 * k, front(13.5 * k, mouth - 5 * k) - 1)
            head.addChildNode(Self.cord(Self.curve([foot, foot + V(s * 3.4, 3, 4.6) * k, foot + V(s * 4.6, 9, 4.4) * k, foot + V(s * 3.4, 14.5, 2) * k], 14), ivory) { u in Self.spike(u, 3.9 * k) })
            // A braid from the temple, with gold beads.
            let d = braids[i], root = V(s * (r.x * 0.83), h.y - r.y * 0.25, r.z * 0.62)
            d.simdPosition = root; head.addChildNode(d)
            for j in 0..<7 { d.addChildNode(Self.ball(V(s * (Float(j) * 0.5 + 1.5), -Float(j) * 5 * k, 3 + Float(j) * 0.8), V(2.9 - Float(j) * 0.12, 3.5, 2.9) * k, hair, 7)) }
            for j: Float in [2.5, 6.6] { let c = SCNNode(geometry: Self.bead(3.7 * k, 4.2 * k)); c.geometry!.materials = [gold]; c.simdPosition = V(s * (j * 0.5 + 1.5), -j * 5 * k, 3 + j * 0.8); d.addChildNode(c) }
        }
        // Beard: a tuft at the chin.
        beard.simdPosition = V(0, h.y - r.y * 0.86, front(0, h.y - r.y * 0.86) - 3); head.addChildNode(beard)
        for (x, l, w) in [(Float(0), Float(20), Float(6)), (-6.5, 15, 5), (6.5, 15, 5), (-12, 9, 4), (12, 9, 4)] {
            beard.addChildNode(Self.cord(Self.curve([V(x, 4, -1), V(x * 1.05, -l * 0.35, 4), V(x * 0.8, -l * 0.72, 4.6), V(x * 0.5, -l, 2)].map { $0 * k }, 12), whisker) { u in Self.spike(u, w * k) })
        }
        crest(k)
        body(k)
        armour(k)
    }
    private static func bead(_ r: Float, _ h: Float) -> SCNGeometry { let g = SCNCapsule(capRadius: CGFloat(r), height: CGFloat(max(h, r * 2.05))); g.radialSegmentCount = 16; g.capSegmentCount = 8; return g }

    private func crest(_ k: Float) {
        let h = plan.head, r = plan.skull, top = h.y + r.y
        func lock(_ a: V, _ way: V, _ bend: V, _ w: Float) { head.addChildNode(Self.cord(Self.curve([a, a + way * 0.4, a + way * 0.75 + bend * 0.4, a + way + bend], 14), hair, around: 12) { u in Self.spike(u, w) }) }
        switch plan.crest {
        case 0:   // a fan of thick spikes
            for (x, l, z) in [(Float(-21), Float(22), Float(4)), (21, 22, 4), (-11, 32, 8), (11, 32, 8), (0, 38, 11)] as [(Float, Float, Float)] { lock(V(x * 0.95, top - 7 - abs(x) * 0.28, z), V(x * 0.42, l, -5), V(x * 0.1, 1, -6), 8.6) }
            for x: Float in [-15, 0, 15] { lock(V(x, top - 9, -10), V(x * 0.4, 27, -12), V(0, 0, -8), 8.5) }
        case 1:   // a tall blade, swept back
            for (i, l) in [Float(20), 29, 35, 35, 30].enumerated() { let z = 20 - Float(i) * 10; lock(V(0, top - 6 - abs(z - 4) * 0.12, z), V(0, l, -7), V(Float(i % 2) * 5 - 2.5, -1, -11), 7.6) }
            for s: Float in [-1, 1] { for (l, z) in [(Float(17), Float(12)), (22, 0)] { lock(V(s * 8, top - 8, z), V(s * 9, l, -5), V(s * 2, 0, -7), 6.4) } }
        default:   // a plume thrown to one side
            for (x, l, z, b) in [(Float(-20), Float(18), Float(6), Float(20)), (-10, 27, 10, 24), (2, 32, 12, 26), (13, 28, 8, 24), (23, 19, 4, 18)] { lock(V(x, top - 7 - abs(x) * 0.25, z), V(-6 + x * 0.2, l, -2), V(b, -3, -4), 9.4) }
            for x: Float in [-12, 6] { lock(V(x, top - 9, -10), V(-4, 25, -10), V(20, -2, -8), 9) }
        }
    }

    private func body(_ k: Float) {
        let p = plan, top = p.top, low = p.hip - 6, middle = (top + low) / 2, half = (top - low) / 2
        // Chest: broad at the shoulders, narrow at the belt.
        func width(_ y: Float) -> Float { p.waist + (p.chest - p.waist) * (0.5 + 0.5 * sin(max(-1, min(1, y * 1.25 - 0.1)) * .pi / 2)) }
        for front in [true, false] {
            trunk.append(Self.surface(22, 22, trunkSkin, canvas: canvas, centre: { _ in V(0, middle, 0) }) { u, v in
                let a = u * .pi, b = (front ? 0 : .pi) + v * .pi, y = cos(a), w = width(y) * pow(sin(a), 0.62)
                var q = V(w * cos(b), middle + half * y, w * 0.78 * sin(b))
                if front { for s: Float in [-1, 1] { let dx = (q.x - s * 12) / 11, dy = (y - 0.32) / 0.3; q.z += 4 * exp(-(dx * dx + dy * dy)) } }
                return q
            })
        }
        trunk.forEach(torso.addChildNode)
        let foot: Float = -88
        for (i, s) in [Float(-1), 1].enumerated() {
            let hip = V(s * (p.waist * 0.72), p.hip - 2, 1), ankle = V(s * (p.waist * 0.95 + 2), foot + 9, 2), n = legs[i]
            self.hip(i, hip)
            n.addChildNode(Self.tube([hip, Self.mix(hip, ankle, 0.35) + V(s * 2.5, 0, 1.5), Self.mix(hip, ankle, 0.7) + V(s * 1.5, 0, 1.5), ankle], (22, 20, 16), hide, 14))
            // Bare feet: two thick toes with nails.
            n.addChildNode(Self.ball(ankle + V(s * 1, -3, 5), V(11.5, 7, 12.5), hide, 12))
            for t: Float in [-1, 1] {
                n.addChildNode(Self.ball(ankle + V(s * 1.5 + t * 5.4, -4.4, 15), V(5.6, 5, 7), hide, 9))
                n.addChildNode(Self.cord([ankle + V(s * 1.5 + t * 5.6, -3.6, 17), ankle + V(s * 1.5 + t * 5.8, -4.6, 21), ankle + V(s * 1.5 + t * 6, -6.4, 24)], ivory, around: 9) { u in Self.spike(u, 2.9) })
            }
            // Shin guard: a shell with a gold edge and a pointed knee.
            let knee = ankle.y + min(21, (hip.y - ankle.y) * 0.82), base = ankle.y - 1, c = Self.mix(hip, ankle, 0.75) + V(s * 1.5, 0, 2)
            func shin(_ u: Float, _ v: Float) -> V {
                let a = (0.02 + 0.96 * v) * .pi, w: Float = 11.4 + 1.8 * u
                return V(c.x + cos(a) * w, base + (knee - base) * u * (0.74 + 0.36 * pow(sin(a), 2)), c.z + sin(a) * (w + 1.5))
            }
            n.addChildNode(Self.surface(10, 18, guardPlate, centre: { _ in V(c.x, (base + knee) / 2, c.z) }, shin))
            for u: Float in [0, 1] { n.addChildNode(Self.cord((0...18).map { shin(u, Float($0) / 18) }, rim, around: 8) { _ in 1.7 }) }
        }
        // Hands: a palm, three fingers and a thumb.
        for (i, s) in [Float(-1), 1].enumerated() {
            paws[i].addChildNode(Self.ball(V(0, 0, 0), V(9.4, 9, 8.6), hide, 11))
            for x: Float in [-1, 0, 1] { paws[i].addChildNode(Self.ball(V(x * 5.4, -6.4 + abs(x) * 1.2, 2.4), V(3.9, 5, 4.5), hide, 8)) }
            paws[i].addChildNode(Self.ball(V(-s * 8.2, -0.5, 4), V(3.7, 5, 4), hide, 8))
            // Bracer: it goes with the hand.
            func cuff(_ u: Float, _ v: Float) -> V { let a = v * 2 * .pi, w = 8.6 + 1.8 * u; return V(cos(a) * w, 7 + 12 * u, sin(a) * w) }
            paws[i].addChildNode(Self.surface(6, 22, guardPlate, centre: { u in V(0, 7 + 12 * u, 0) }, cuff))
            for u: Float in [0, 1] { let t = SCNTorus(ringRadius: CGFloat(8.6 + 1.8 * u), pipeRadius: 1.6); t.ringSegmentCount = 26; t.pipeSegmentCount = 8; t.materials = [rim]; let q = SCNNode(geometry: t); q.position.y = CGFloat(7 + 12 * u); paws[i].addChildNode(q) }
        }
    }
    private var canvas: CGRect { let p = plan; return CGRect(x: 100 - CGFloat(p.chest) - 4, y: 100 - CGFloat(p.top) - 2, width: CGFloat(p.chest) * 2 + 8, height: CGFloat(p.top - p.hip) + 10) }

    private func armour(_ k: Float) {
        let p = plan
        for (i, s) in [Float(-1), 1].enumerated() {
            // Horns from behind the back, with gold bands and tips.
            let line = Self.curve(p.horn.map { V($0.x * s, $0.y, $0.z) }, 40), wide = { (u: Float) in p.hornWidth / 2 * pow(max(0, 1 - pow(u, 2.1)), 0.72) + 0.25 }
            torso.addChildNode(Self.cord(line, horn, around: 14) { u in wide(u) * (1 + 0.035 * sin(u * 60) * (1 - u)) })
            for (from, to) in [(0.4, 0.45), (0.55, 0.585), (0.8, 1)] as [(Float, Float)] {
                let part = (0...10).map { j -> V in let t = (from + (to - from) * Float(j) / 10) * 40, a = min(39, Int(t)); return Self.mix(line[a], line[a + 1], t - Float(a)) }
                torso.addChildNode(Self.cord(part, gold, around: 14) { u in wide(from + (to - from) * u) + (to == 1 ? 0.7 : 1.4 * sqrt(max(0, sin(u * .pi)))) })
            }
            // Shoulder plates: leaves of black enamel with gold edges, lifted at the tip.
            let n = plates[i]; n.simdPosition = V(s * p.shoulder.x * 0.72, p.shoulder.y + 8, 1); torso.addChildNode(n)
            for tier in (0..<p.plate.tiers).reversed() {
                let t = Float(tier), size = 1 - 0.3 * t, long = p.plate.long * (t == 0 ? 1 : 0.66), leaf = SCNNode()
                func at(_ u: Float, _ v: Float) -> V {
                    let a = v * .pi, shut = pow(min(1, u * 5 + 0.25), 0.5), w = shut * p.plate.wide * size * pow(max(0, 1 - pow(u, 2.6)), 0.75) * (0.86 + 0.5 * u * (1 - u)), rise = shut * p.plate.high * size * pow(max(0, 1 - pow(u, 2)), 0.6) + 1.2
                    return V(s * long * u, pow(sin(a), 0.8) * rise + p.plate.lift * u * u - 1, cos(a) * w)
                }
                leaf.addChildNode(Self.surface(20, 24, plate, centre: { u in V(s * long * u, p.plate.lift * u * u - 6, 0) }, at))
                let edge = (0...18).map { at(Float($0) / 18, 0) } + (0..<18).reversed().map { at(Float($0) / 18, 1) }
                leaf.addChildNode(Self.cord(edge, rim, around: 9) { _ in 2.1 * (1 - 0.12 * t) })
                leaf.position = SCNVector3(0, CGFloat(t * 9), CGFloat(t * 1)); leaf.eulerAngles.z = CGFloat(s) * CGFloat(p.plate.tilt + 0.22 * t)
                n.addChildNode(leaf)
            }
            let stud = Self.ball(V(s * 7, p.plate.high * 0.45, p.plate.wide * 0.86), V(4.6, 4.6, 3), gem, 10); n.addChildNode(stud)
            let seat = SCNTorus(ringRadius: 4.8, pipeRadius: 1.4); seat.ringSegmentCount = 22; seat.pipeSegmentCount = 8; seat.materials = [rim]
            let q = SCNNode(geometry: seat); q.simdPosition = V(s * 7, p.plate.high * 0.45, p.plate.wide * 0.86); q.eulerAngles.x = .pi / 2; n.addChildNode(q)
            trunk.append(contentsOf: [])
        }
        // Chain.
        for j in 0..<11 {
            let a = (Float(j) / 10 - 0.5) * 2, y = p.top - 9 - 9 * (1 - a * a), x = a * p.chest * 0.62
            torso.addChildNode(Self.ball(V(x, y, p.chest * 0.78 * sqrt(max(0.1, 1 - pow(x / p.chest, 2))) + 2.5), V(2.3, 2.3, 1.9), gold, 6))
        }
        // Belt, with a violet stone in the buckle.
        let y = p.hip + 1, w = p.waist + 2.4
        torso.addChildNode(Self.surface(8, 40, guardPlate, centre: { u in V(0, y - 5 + 10 * u, 0) }) { u, v in let a = v * 2 * .pi, b = 1.2 * sin(u * .pi); return V(cos(a) * (w + b), y - 5 + 10 * u, sin(a) * (w * 0.82 + b)) })
        for u: Float in [0, 1] { let l = (0...40).map { j -> V in let a = Float(j) / 40 * 2 * .pi; return V(cos(a) * w, y - 5 + 10 * u, sin(a) * w * 0.82) }; torso.addChildNode(Self.cord(l, rim, around: 8) { _ in 1.6 }) }
        torso.addChildNode(Self.ball(V(0, y, w * 0.82 + 1), V(9.4, 8.6, 3.4), rim, 14))
        torso.addChildNode(Self.ball(V(0, y, w * 0.82 + 3.4), V(5.6, 5, 3), gem, 12))
        // Cloth in front and a cape behind, their hems torn.
        func hem(_ v: Float, _ n: Float, _ deep: Float) -> Float { let q = v * n; return deep * (abs(q - q.rounded()) * 2) * (0.7 + 0.3 * sin(q.rounded(.down) * 2.7)) }
        let long: Float = min(26, p.hip + 86)
        apron.simdPosition = V(0, p.hip - 3, w * 0.8); torso.addChildNode(apron)
        apron.addChildNode(Self.surface(14, 40, cloth, centre: { u in V(0, -long * u, -30) }) { u, v in
            let x = (v - 0.5) * (21 + 7 * u); return V(x, -u * (long - hem(v, 5, 7)), 2.5 + 3 * sin(u * 1.8) - x * x * 0.012 + 0.9 * u * sin(v * 17))
        })
        let from = p.top - 5, fall = from + 84
        cloak.simdPosition = V(0, from, -p.chest * 0.62); torso.addChildNode(cloak)
        cloak.addChildNode(Self.surface(16, 60, cape, centre: { u in V(0, -fall * u, 30) }) { u, v in
            let x = (v - 0.5) * 2 * (p.chest * 0.86 + 17 * pow(u, 0.8)); return V(x, -u * (fall - hem(v, 9, 9)), -4 - 9 * u + 0.004 * x * x + 2 * u * sin(v * 26))
        })
    }

    // MARK: Paint

    /// What polished gold sees around it: a warm room with two bright windows, painted once.
    private static let workshop: CGImage? = {
        guard let c = CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [0x2A1405, 0x7A4A12, 0x2E1604, 0xC99A38, 0xFFF0B8].map { BuddyPen.rgb($0) } as CFArray, locations: [0, 0.38, 0.5, 0.62, 1])!
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 64), options: [])
        let pen = BuddyPen(c: c)
        for (x, y, r) in [(CGFloat(44), CGFloat(46), CGFloat(13)), (92, 42, 9), (20, 24, 7)] { pen.glow(x, y, r, BuddyPen.rgb(0xFFFDF0, 1)) }
        return c.makeImage()
    }()

    private static let light = 0x55C9BC, skin = 0x2FA39F, dark = 0x17707A

    override func coat(_ pen: BuddyPen) {
        let m = form.mask, p = plan
        pen.fade(CGPath(rect: m.insetBy(dx: -4, dy: -4), transform: nil), pen.t(Self.light), pen.t(Self.skin), lean: 0)
        // Lighter where the muzzle comes forward, and two strokes of war paint under each eye.
        pen.glow(100, p.mouthY, 30, pen.t(0x8FE8D2, 0.5))
        pen.glow(100, m.minY + m.height * 0.2, 26, pen.t(0x9AF0DC, 0.45))
        for s: CGFloat in [-1, 1] {   // the sides turn away into the dark, and cheekbones catch the light
            pen.glow(100 + s * m.width * 0.5, m.midY + 10, m.width * 0.26, pen.t(Self.dark, 0.75))
            pen.glow(100 + s * p.eyeGap * 1.35, p.eyeY + 13, 13, pen.t(0x8FE8D2, 0.55))
        }
        for s: CGFloat in [-1, 1] { for (dx, l) in [(CGFloat(6), CGFloat(11)), (12.5, 8)] {
            let x = 100 + s * (p.eyeGap + dx), y = p.eyeY + 14
            pen.line(CGPoint(x: x, y: y), CGPoint(x: x + s * 0.6, y: y + l * 0.5), CGPoint(x: x - s * 0.8, y: y + l), 3.4, BuddyPen.rgb(0xFFF0CC, 0.92), ends: 0.6)
        } }
    }
    override func emblem(_ p: BuddyPen) { p.fill("M20 10Q31 14 29 22Q28 29 20 34Q12 29 11 22Q9 14 20 10Z", BuddyPen.rgb(0xF7D27A)); p.fill(BuddyPen.oval(20, 21, 4, 4), BuddyPen.rgb(0x2B4AA3)) }

    /// Gold lines on black: a scroll that ends in a leaf.
    private func scroll(_ p: BuddyPen, _ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ way: CGFloat, _ color: CGColor, _ width: CGFloat) {
        let path = CGMutablePath()
        for i in 0...44 { let t = CGFloat(i) / 44, a = t * 3.6 * .pi, r = s * (1 - t * 0.86); let q = CGPoint(x: x + way * cos(a + .pi) * r, y: y + sin(a + .pi) * r); i == 0 ? path.move(to: q) : path.addLine(to: q) }
        p.c.setStrokeColor(color); p.c.setLineWidth(width); p.c.setLineCap(.round); p.c.setLineJoin(.round); p.c.addPath(path); p.c.strokePath()
    }

    override func dye(_ turn: CGFloat) {
        let pen = { (hex: Int) in NSColor(cgColor: BuddyPen.rgb(BuddyPen.turned(hex, by: turn)))! }
        hide.diffuse.contents = pen(Self.skin + 0x0A0C08); lobe.diffuse.contents = pen(0x9A5E8E); gem.diffuse.contents = pen(0xB04BE0); horn.diffuse.contents = pen(0x453C58)
        back.diffuse.contents = paint(form.mask, 2, turn: turn) { p in p.fade(CGPath(rect: self.form.mask.insetBy(dx: -4, dy: -4), transform: nil), p.t(Self.light), p.t(Self.skin), lean: 0) }
        whisker.diffuse.contents = pen(plan.hair.root)   // dark: a bright one looks like a tongue
        // Along each lock: dark at the root, bright at the tip.
        hair.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 8, height: 64), 2, turn: turn) { p in p.fill(CGPath(rect: CGRect(x: -1, y: -1, width: 10, height: 66), transform: nil), p.t(self.plan.hair.root)); p.fade(CGPath(rect: CGRect(x: -1, y: 14, width: 10, height: 51), transform: nil), p.t(self.plan.hair.root), p.t(self.plan.hair.tip), lean: 0) }
        let c = canvas, y = CGFloat(100 - plan.top)
        trunkSkin.diffuse.contents = paint(c, 3, turn: turn) { p in
            p.fade(CGPath(rect: c.insetBy(dx: -2, dy: -2), transform: nil), p.t(Self.dark), p.t(Self.skin), lean: 0)
            for s: CGFloat in [-1, 1] { p.glow(100 + s * 12, y + 14, 14, p.t(Self.light, 0.8)); for j in 0..<2 { p.glow(100 + s * 6, y + 27 + CGFloat(j) * 8, 6.5, p.t(Self.light, 0.6)) } }
            p.line(CGPoint(x: 100, y: y + 8), CGPoint(x: 100, y: y + 22), CGPoint(x: 100, y: y + 40), 1.8, p.t(Self.dark, 0.8), ends: 0.3)
        }
        sleeve.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 8, height: 100), 2, turn: turn) { p in p.fade(CGPath(rect: CGRect(x: -1, y: -1, width: 10, height: 102), transform: nil), p.t(Self.dark), p.t(Self.light), lean: 0) }
        for (m, a, b) in [(cloth, 0xA63BB8, 0x6E1F86), (cape, 0x57206F, 0x8C2FA0)] {
            m.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 60, height: 60), 2, turn: turn) { p in
                p.fade(CGPath(rect: CGRect(x: -1, y: -1, width: 62, height: 62), transform: nil), p.t(a), p.t(b), lean: 0)
                for i in 0..<6 { p.line(CGPoint(x: 6 + i * 10, y: 0), CGPoint(x: 5 + i * 10, y: 30), CGPoint(x: 6 + i * 10, y: 60), 4, p.t(0x3E1050, 0.35), ends: 0.4) }
            }
        }
        guard plate.multiply.contents is NSColor || plate.multiply.contents == nil || (plate.multiply.contents as? NSNumber) != nil || !painted else { return }
        painted = true
        let white = BuddyPen.rgb(0xFFFFFF), black = BuddyPen.rgb(0x211B2E)
        // Across: from the front edge over the top to the back. Down: from the neck to the tip.
        plate.multiply.contents = paint(CGRect(x: 0, y: 0, width: 100, height: 100), 2.4, turn: 0) { p in
            p.fill(CGPath(rect: CGRect(x: -1, y: -1, width: 102, height: 102), transform: nil), black)
            for s: CGFloat in [-1, 1] {
                func m(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: 50 + s * (50 - x), y: y) }
                self.scroll(p, 50 + s * 25, 42, 13, s, white, 5)
                p.line(m(14, 40), m(16, 66), m(40, 90), 5.5, white, ends: 0.2)
                p.line(m(40, 38), m(46, 20), m(34, 8), 5, white, ends: 0.2)
            }
        }
        guardPlate.multiply.contents = paint(CGRect(x: 0, y: 0, width: 100, height: 40), 2.4, turn: 0) { p in
            p.fill(CGPath(rect: CGRect(x: -1, y: -1, width: 102, height: 42), transform: nil), black)
            for i in 0..<5 { let x = 10 + CGFloat(i) * 20; p.fill(CGPath(rect: .zero, transform: nil), white); p.c.saveGState(); let d = CGMutablePath(); d.addLines(between: [CGPoint(x: x, y: 6), CGPoint(x: x + 7, y: 20), CGPoint(x: x, y: 34), CGPoint(x: x - 7, y: 20)]); d.closeSubpath(); p.fill(d, white); p.c.restoreGState() }
        }
    }
    private var painted = false

    override func lights() {
        light(.ambient, 500, NSColor(srgbRed: 0.93, green: 0.95, blue: 1, alpha: 1))
        light(.directional, 640, NSColor(srgbRed: 1, green: 0.97, blue: 0.9, alpha: 1), from: V(-0.5, 0.8, 1.05), shadow: true)
        light(.directional, 130, NSColor(srgbRed: 0.8, green: 0.7, blue: 1, alpha: 1), from: V(0.7, -0.6, 0.8))
        // From behind: a cool edge that keeps the dark horns and the skin apart from a dark wallpaper.
        light(.directional, 620, NSColor(srgbRed: 0.72, green: 0.92, blue: 1, alpha: 1), from: V(0.75, 0.45, -0.75))
        light(.directional, 420, NSColor(srgbRed: 0.72, green: 0.92, blue: 1, alpha: 1), from: V(-0.8, 0.3, -0.75))
    }

    override func pose(_ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ g: CGVector, _ beat: Double) {
        super.pose(who, mood, p, g, beat)
        for (i, s) in [CGFloat(-1), 1].enumerated() {
            // The mood's brows, over a frown of its own that a kind mood lifts.
            let raise = CGFloat(p.browRaise + (i == 0 ? 0 : p.browSkew))
            brows[i].position.y = CGFloat(100 - Float(plan.eyeY) + 12 * plan.skull.x / 45) + raise * 0.62
            brows[i].eulerAngles.z = s * (0.2 - CGFloat(p.browTilt) * 0.95 - CGFloat(max(0, p.browRaise)) * 0.02)
            let up = CGFloat(min(1, max(0, p.arms + Double(s) * p.flail) + p.bar))
            plates[i].eulerAngles.z = s * 0.42 * up
        }
    }
}
