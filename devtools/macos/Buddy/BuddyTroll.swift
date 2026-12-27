import AppKit
import SceneKit
import simd

/// The little troll: a big round head on a small chubby body, long ears, two small teeth, and armour a size too grand for it
/// (see Buddy3D.swift).
final class SolidTroll: Buddy3D {
    /// The measures and colours of a design.
    struct Plan {
        enum Top { case tuft, fringe, helmet, crown }
        var top: Top, ear: [V], backHorns: Bool
        var whisker: Int, light: Int, skin: Int, dark: Int, belly: Int, lobe: Int, hair: (root: Int, tip: Int), cloth: (Int, Int)
        var eyeY: CGFloat = 102, eyeGap: CGFloat = 27, mouthY: CGFloat = 121
        /// Eyes that glow, bronze and leather, hooves and a tail.
        var wild = false, wide: Float = 61
    }
    static let plans = [
        Plan(top: .tuft, ear: [V(44, 14, -6), V(61, 26, -9), V(73, 42, -12), V(80, 64, -15)], backHorns: true,
             whisker: 0x7D59D2, light: 0x86E6D3, skin: 0x4FC4B8, dark: 0x2E9A9C, belly: 0xD9FBEA, lobe: 0xFFA9BE, hair: (0x6A48C0, 0xB28CF5), cloth: (0xB05CE0, 0x7E3CB8)),
        Plan(top: .fringe, ear: [V(44, 14, -6), V(61, 26, -9), V(73, 42, -12), V(80, 64, -15)], backHorns: false,
             whisker: 0xDAC8FA, light: 0xBFD0FF, skin: 0x8FA6F2, dark: 0x6679D0, belly: 0xEEF2FF, lobe: 0xFFB3CC, hair: (0xE9DFF7, 0xFFFFFF), cloth: (0xB05CE0, 0x7E3CB8)),
        Plan(top: .helmet, ear: [V(48, 0, -6), V(66, 8, -9), V(80, 19, -11), V(90, 36, -13)], backHorns: false,
             whisker: 0x7D59D2, light: 0x86E6D3, skin: 0x4FC4B8, dark: 0x2E9A9C, belly: 0xD9FBEA, lobe: 0xFFA9BE, hair: (0x6A48C0, 0xB28CF5), cloth: (0xB05CE0, 0x7E3CB8)),
        Plan(top: .crown, ear: [V(44, 6, -6), V(58, 16, -9), V(70, 28, -12), V(78, 45, -15)], backHorns: false,
             whisker: 0x3F55A8, light: 0x9FB6FA, skin: 0x6C8AE6, dark: 0x4A64C4, belly: 0xB9CAFF, lobe: 0xC79AE6, hair: (0x5672D6, 0xA9C0FF), cloth: (0x7A4A36, 0x54301F), eyeGap: 25, wild: true, wide: 56),
    ]
    static var plan = plans[0]
    private let plan = SolidTroll.plan
    private static let middle = V(0, 7, 0)
    private static var round: V { V(plan.wide, 47, 48) }

    private let back = SCNMaterial(), hide = SCNMaterial(), belly = SCNMaterial(), rump = SCNMaterial(), lobe = SCNMaterial(), nose = SCNMaterial(), whisker = SCNMaterial(), hair = SCNMaterial(), cloth = SCNMaterial(), feet = SCNMaterial()
    private let ivory = SCNMaterial(), horn = SCNMaterial(), gold = SCNMaterial(), shell = SCNMaterial(), gem = SCNMaterial()
    private let plates = [SCNNode(), SCNNode()], strands = [SCNNode(), SCNNode()], brows = [SCNNode(), SCNNode()], cloak = SCNNode(), apron = SCNNode()
    private static let chest = CGRect(x: 66, y: 120, width: 68, height: 66)

    init?() {
        super.init(Form(neck: V(0, -26, 0), hips: V(0, -68, 0), mask: CGRect(x: 33, y: 39, width: 134, height: 108), shoulder: V(21, -42, 5), arm: 35, sleeve: (14, 13, 11.5),
                        page: V(39, -63, 40), temple: V(50, 12, 34), ear: V(60, 0, 24), book: V(0, -62, 45), cup: V(24, -23, 58)))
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
    private static func cord(_ line: [V], _ material: SCNMaterial, around: Int = 12, flat: Float = 1, pointed: Bool = false, _ radius: @escaping (Float) -> Float) -> SCNNode {
        let n = line.count - 1
        func way(_ i: Int) -> V { simd_normalize(line[min(n, i + 1)] - line[max(0, i - 1)]) }
        var side = simd_normalize(simd_cross(way(0), abs(way(0).z) > 0.9 ? V(0, 1, 0) : V(0, 0, 1))), frame: [(V, V)] = []
        for i in 0...n { let w = way(i); side = simd_normalize(side - w * simd_dot(side, w)); frame.append((side, simd_cross(side, w))) }
        func near(_ u: Float) -> Float { pointed ? 1 - pow(1 - u, 2.2) : u }
        return surface(n, around, material, centre: { u in let t = near(u) * Float(n), i = min(n - 1, Int(t)); return mix(line[i], line[i + 1], t - Float(i)) }) { u, v in
            let t = near(u) * Float(n), i = min(n - 1, Int(t)), k = t - Float(i), a = v * 2 * .pi, r = radius(near(u))
            return mix(line[i], line[i + 1], k) + (mix(frame[i].0, frame[i + 1].0, k) * cos(a) + mix(frame[i].1, frame[i + 1].1, k) * sin(a) * flat) * r
        }
    }
    /// Full at the foot, then to a soft point.
    private static func spike(_ u: Float, _ w: Float) -> Float { w * pow(max(0, 1 - pow(u, 1.9)), 1.05) * min(1, 0.55 + u * 4) }


    private static func skull(_ a: Float, _ b: Float, _ grow: Float = 1) -> V {
        func soft(_ x: Float, _ e: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), e) }
        // Fuller at the cheeks than at the top.
        let y = soft(cos(a), 0.96), ring = pow(max(0, sin(a)), 0.86)
        return V(round.x * ring * soft(cos(b), 0.95) * (1 - 0.09 * y), round.y * y, round.z * ring * soft(sin(b), 0.95) * (1 - 0.05 * y)) * grow + middle
    }

    override func build() {
        for m in [back, hide, belly, rump, lobe, nose, whisker, hair, cloth, feet, ivory, horn, gem] { Self.soft(m) }
        for m in [ivory, horn, gem, nose] { m.specular.contents = NSColor(white: 0.6, alpha: 1); m.shininess = 0.6 }
        for m in [gold, shell] {
            m.lightingModel = .blinn; m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0xD9982F)); m.specular.contents = NSColor(cgColor: BuddyPen.rgb(0xFFEFC0)); m.shininess = 0.7
            m.reflective.contents = Self.workshop; m.reflective.intensity = 0.5; m.multiply.wrapS = .clamp; m.multiply.wrapT = .clamp
        }
        shell.isDoubleSided = true; cloth.isDoubleSided = true
        ivory.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0xFFF6E2))

        skull.append(Self.surface(32, 32, face, canvas: form.mask, centre: { _ in Self.middle }) { u, v in Self.skull(u * .pi, v * .pi) })
        skull.append(Self.surface(24, 24, back, canvas: form.mask, centre: { _ in Self.middle }) { u, v in Self.skull(u * .pi, .pi + v * .pi) })
        skull.forEach(head.addChildNode)
        head.addChildNode(Self.ball(V(0, -9, 48.5), V(6.4, 4.6, 4.6), nose, 12))
        for s: Float in [-1, 1] {
            let line = Self.curve(plan.ear.map { V($0.x * s, $0.y, $0.z) }, 20)
            head.addChildNode(Self.cord(line, hide, around: 18, flat: 0.5, pointed: true) { u in 17 * pow(max(0, 1 - pow(u, 1.6)), 1.15) * min(1, 0.7 + u * 1.7) })
            var hollow = plan.ear; hollow[3] = Self.mix(hollow[2], hollow[3], 0.62)
            let inner = Self.curve(hollow.enumerated().map { V($1.x * s - s * Float($0) * 0.9, $1.y, $1.z + 5.6 - Float($0) * 0.9) }, 16)
            head.addChildNode(Self.cord(inner, lobe, around: 14, flat: 0.42, pointed: true) { u in 10.5 * pow(max(0, 1 - pow(u, 1.5)), 1.15) * min(1, 0.6 + u * 2) })
            let ring = SCNTorus(ringRadius: 4.4, pipeRadius: 1.5); ring.ringSegmentCount = 22; ring.pipeSegmentCount = 8; ring.materials = [gold]
            let q = SCNNode(geometry: ring); q.simdPosition = line[11] + V(0, -10, 4); q.eulerAngles.x = .pi / 2; head.addChildNode(q)
        }
        // Two soft strands from the sides of the chin, each with a gold bead.
        for (i, s) in [Float(-1), 1].enumerated() {
            let n = strands[i]; n.simdPosition = V(s * 15, -29, 27); head.addChildNode(n)
            let line = Self.curve([V(0, 3, -5), V(s * 0.5, -7, 7), V(s * 2.5, -17, 9), V(s * 7.5, -25, 9), V(s * 14, -26, 9)], 28)
            n.addChildNode(Self.cord(line, whisker, around: 12, pointed: true) { u in 3.6 * pow(max(0, 1 - pow(u, 2.6)), 0.8) * sqrt(min(1, u * 5)) + 0.2 })
            n.addChildNode(Self.ball(line[11], V(4.3, 3.1, 4.3), gold, 12))
        }
        switch plan.top {
        case .tuft: tuft()
        case .fringe: fringe()
        case .helmet: helmet()
        case .crown: crown()
        }
        body(); armour()
        if plan.wild { beast() }
    }

    private func lock(_ p: [V], _ w: Float, _ flat: Float = 0.8) { head.addChildNode(Self.cord(Self.curve(p, 16), hair, around: 14, flat: flat, pointed: true) { u in Self.spike(u, w) }) }
    /// Five fat, soft tufts.
    private func tuft() {
        for (x, l, z) in [(Float(-25), Float(17), Float(4)), (25, 17, 4), (-13, 26, 9), (13, 26, 9), (0, 32, 12)] as [(Float, Float, Float)] {
            let foot = V(x, 46 - abs(x) * 0.22, z); lock([foot, foot + V(x * 0.16, l * 0.45, 1), foot + V(x * 0.36, l * 0.8, -2), foot + V(x * 0.62, l, -7)], 11.5)
        }
        for x: Float in [-16, 16] { lock([V(x, 42, -14), V(x * 1.2, 56, -20), V(x * 1.4, 66, -28)], 12) }
    }
    /// Soft hair falling over the forehead to one side, and two small horns.
    private func fringe() {
        for (a, b, c, w) in [(V(16, 53, 14), V(-6, 58, 30), V(-26, 40, 41), 10.5), (V(18, 54, 10), V(2, 62, 22), V(-40, 48, 30), 11), (V(12, 53, 16), V(22, 52, 34), V(34, 36, 39), 9.5), (V(8, 54, 18), V(6, 56, 36), V(4, 38, 46), 9)] as [(V, V, V, Float)] { lock([a, b, c], w, 0.6) }
        for (x, l, lean) in [(Float(-6), Float(20), Float(-10)), (8, 25, 2), (20, 18, 12)] as [(Float, Float, Float)] { lock([V(x, 50, 2), V(x + lean * 0.3, 50 + l * 0.6, 0), V(x + lean, 50 + l, -8)], 10.5) }
        for s: Float in [-1, 1] { lock([V(s * 26, 46, -14), V(s * 34, 38, -28), V(s * 36, 16, -40)], 13); stub([V(s * 36, 42, -2), V(s * 47, 54, -3), V(s * 48, 66, -2), V(s * 42, 75, 2)], 7.2, into: head) }
    }
    /// A grand helmet, a little too big: it sits low over the eyes.
    private func helmet() {
        let brim: Float = 0.405
        head.addChildNode(Self.surface(20, 44, shell, centre: { _ in Self.middle }) { u, v in Self.skull(u * brim * .pi, v * 2 * .pi, 1.07) })
        head.addChildNode(Self.cord((0...48).map { Self.skull(brim * .pi, Float($0) / 48 * 2 * .pi, 1.075) }, gold, around: 10) { _ in 3.4 })
        head.addChildNode(Self.cord((0...20).map { Self.skull(abs(Float($0) / 20 * 2 - 1) * brim * .pi, $0 <= 10 ? .pi / 2 : -.pi / 2, 1.075) }, gold, around: 10) { _ in 3 })
        head.addChildNode(Self.ball(Self.skull(brim * .pi, .pi / 2, 1.1), V(6, 6, 3), gem, 12))
        for s: Float in [-1, 1] { stub([V(s * 48, 40, 0), V(s * 68, 44, -2), V(s * 78, 60, -3), V(s * 70, 80, 0)], 10.5, into: head) }
    }
    /// Broad smooth blades that sweep back from the forehead, and two brows that the mood moves.
    private func crown() {
        for (x, l, w) in [(Float(34), Float(18), Float(9.5)), (-34, 18, 9.5), (19, 27, 13), (-19, 27, 13), (0, 36, 16)] as [(Float, Float, Float)] {
            let y = 34 - abs(x) * 0.28, z = 41 - abs(x) * 0.42
            lock([V(x * 0.55, y - 8, z - 17), V(x * 0.84, y + 6, z - 3), V(x * 1.02, y + 12 + l * 0.42, z - 20), V(x * 1.12, y + 12 + l, z - 44)], w, 0.6)
        }
        for (x, l) in [(Float(-15), Float(16)), (15, 16), (0, 24)] { lock([V(x, 40, -12), V(x * 1.2, 50 + l * 0.3, -22), V(x * 1.4, 50 + l, -36)], 14) }
        for (i, s) in [Float(-1), 1].enumerated() {
            let n = brows[i]; n.simdPosition = V(s * 25, 17, 40); head.addChildNode(n)
            n.addChildNode(Self.cord(Self.curve([V(-s * 15, -1, 6), V(-s * 6, 1.5, 6.5), V(s * 5, 2.6, 3), V(s * 15, 0, -5)], 18), whisker, around: 12) { u in 0.6 + 3.7 * pow(max(0, sin((0.08 + 0.9 * u) * .pi)), 0.7) })
        }
    }
    /// A curl like a ram's horn, for the shoulders.
    private func curl(_ s: Float, into n: SCNNode) {
        let line = (0...40).map { j -> V in let t = Float(j) / 40, a = 0.1 * Float.pi + t * 2.9 * .pi, r = 13.5 * pow(1 - t * 0.86, 0.9); return V(s * (9 + cos(a) * r), 3 + sin(a) * r * 0.94, 17 + 3 * t - abs(sin(a) * r) * 0.12) }
        n.addChildNode(Self.ball(V(s * 9, 3, 9), V(14.5, 13.5, 8), shell, 16))
        n.addChildNode(Self.cord(line, gold, around: 12) { u in (3.3 - 1.5 * u) * sqrt(min(1, u * 9 + 0.05)) * sqrt(min(1, (1 - u) * 12)) + 0.1 })
    }
    /// Hooves, a tail with two rings, leather with bronze, and a small skull on the buckle.
    private func beast() {
        for (i, s) in [Float(-1), 1].enumerated() {
            for t: Float in [-1, 1] { legs[i].addChildNode(Self.ball(V(s * 17 + t * 4.1, -81.5, 9), V(7.4, 7.4, 13.5), horn, 14)) }
            curl(s, into: plates[i])
            for (x, y) in [(Float(24), Float(-71))] { let a = x / 28, tab = Self.ball(V(0, 0, 0), V(4.6, 7, 1.8), gold, 10); tab.simdPosition = V(s * x, y - 2, 25 * sqrt(max(0.1, 1 - a * a)) + 2); tab.eulerAngles.y = CGFloat(s * a * 0.9); torso.addChildNode(tab) }
        }
        let line = Self.curve([V(-12, -62, -18), V(-36, -76, -26), V(-58, -78, -24), V(-70, -62, -18), V(-68, -48, -14)], 40)
        torso.addChildNode(Self.cord(line, hide, around: 14, pointed: true) { u in 7.5 * pow(max(0, 1 - pow(u, 1.7)), 0.8) + 0.3 })
        for (a, w) in [(21, Float(6.1)), (29, 4.5)] { torso.addChildNode(Self.cord(Array(line[(a - 1)...(a + 1)]), gold, around: 14) { _ in w }) }
        torso.addChildNode(Self.ball(V(0, -64, 28), V(7.6, 6.8, 4.6), gold, 14)); torso.addChildNode(Self.ball(V(0, -69.5, 28.6), V(4.6, 3.6, 3.4), gold, 10))
        for s: Float in [-1, 1] { torso.addChildNode(Self.ball(V(s * 3, -64.6, 31.6), V(2.1, 2.4, 1.4), horn, 8)) }
    }
    /// A chubby horn with a gold ring and a gold tip.
    private func stub(_ p: [V], _ w: Float, into n: SCNNode) {
        let line = Self.curve(p, 30), wide = { (u: Float) in w * pow(max(0, 1 - pow(u, 2.2)), 0.9) + 0.2 }
        n.addChildNode(Self.cord(line, horn, around: 16, pointed: true) { wide($0) })
        for (from, to) in [(Float(0), Float(0.14)), (0.7, 1)] {
            let part = (0...10).map { j -> V in let t = (from + (to - from) * Float(j) / 10) * 30, a = min(29, Int(t)); return Self.mix(line[a], line[a + 1], t - Float(a)) }
            n.addChildNode(Self.cord(part, gold, around: 16, pointed: to == 1) { u in wide(from + (to - from) * u) + (to == 1 ? 0.6 : 1.5 * sqrt(max(0, sin(u * .pi)))) })
        }
    }

    private func body() {
        for (m, half) in [(belly, Float(0)), (rump, .pi)] {
            trunk.append(Self.surface(20, 20, m, canvas: Self.chest, centre: { _ in V(0, -53, 0) }) { u, v in
                let a = u * .pi, b = half + v * .pi, y = cos(a), w = 1 - 0.14 * y
                return V(27 * sin(a) * cos(b) * w, -53 + 28 * y, 23 * sin(a) * sin(b) * w)
            })
        }
        trunk.forEach(torso.addChildNode)
        for (i, s) in [Float(-1), 1].enumerated() {
            let hip = V(s * 14, -68, 2), n = legs[i]
            self.hip(i, hip)
            n.addChildNode(Self.tube([hip, hip + V(0, -4, 1), hip + V(s, -7, 2), hip + V(s, -10, 3)], (19, 18, 17), hide, 14))
            if !plan.wild { n.addChildNode(Self.ball(V(s * 15.5, -80.5, 8), V(12.5, 8, 14.5), feet)) }
            let band = SCNTorus(ringRadius: 9.8, pipeRadius: 2.4); band.ringSegmentCount = 30; band.pipeSegmentCount = 10; band.materials = [gold]
            let q = SCNNode(geometry: band); q.simdPosition = V(s * 15, -74, 4); n.addChildNode(q)
            // Mittens, with a gold band at the wrist.
            paws[i].addChildNode(Self.ball(V(0, 0, 0), V(7.8, 8, 7.6), feet, 12))
            if plan.wild { for x: Float in [-1, 0, 1] { paws[i].addChildNode(Self.ball(V(x * 4.6, -6 + abs(x) * 1.2, 2), V(3.2, 4.6, 3.6), feet, 8)) } }
            paws[i].addChildNode(Self.ball(V(-s * 6.2, -0.3, 3.2), V(3.2, 4.4, 3.7), feet, 8))
            let cuff = SCNTorus(ringRadius: 6.5, pipeRadius: 2.4); cuff.ringSegmentCount = 26; cuff.pipeSegmentCount = 10; cuff.materials = [gold]
            let c = SCNNode(geometry: cuff); c.position.y = 8.6; paws[i].addChildNode(c)
        }
    }

    private func armour() {
        for (i, s) in [Float(-1), 1].enumerated() {
            // Shoulder plates: round shells with a thick gold edge.
            let n = plates[i]; n.simdPosition = V(s * 24, -35, 4); n.eulerAngles.z = CGFloat(-s) * 0.32; torso.addChildNode(n)
            func dome(_ u: Float, _ v: Float) -> V { let a = u * .pi * 0.5, b = v * 2 * .pi; return V(s * 6 + 16.5 * sin(a) * cos(b), 12 * cos(a) - 2, 15.5 * sin(a) * sin(b)) }
            n.addChildNode(Self.surface(14, 30, shell, centre: { _ in V(s * 6, -4, 0) }, dome))
            n.addChildNode(Self.cord((0...32).map { dome(1, Float($0) / 32) }, gold, around: 10) { _ in 2.7 })
            if plan.backHorns { stub([V(s * 14, -50, -22), V(s * 46, -58, -28), V(s * 70, -44, -28), V(s * 74, -20, -24)], 8.2, into: torso) }
        }
        // Belt, buckle and cloth.
        let belt = (0...40).map { j -> V in let a = Float(j) / 40 * 2 * .pi; return V(cos(a) * 28.6, -66, sin(a) * 24.4) }
        torso.addChildNode(Self.cord(belt, gold, around: 10) { _ in 2.9 })
        if !plan.wild { torso.addChildNode(Self.ball(V(0, -66, 25), V(7.6, 7, 3.6), gold, 14)); torso.addChildNode(Self.ball(V(0, -66, 27.4), V(4.4, 4, 2.8), gem, 12)) }
        func hem(_ v: Float, _ n: Float) -> Float { 0.5 - 0.5 * cos(v * n * 2 * .pi) }
        apron.simdPosition = V(0, -68, 22); torso.addChildNode(apron)
        apron.addChildNode(Self.surface(12, 36, cloth, centre: { u in V(0, -18 * u, -30) }) { u, v in
            let x = (v - 0.5) * (self.plan.wild ? 15 - 3 * u : 17 + 7 * u); return V(x, -u * (13 + 4.5 * hem(v, 3)), 1.5 + 3.5 * sin(u * 1.6) - x * x * 0.012) })
        guard !plan.wild else { return }
        cloak.simdPosition = V(0, -34, -14); torso.addChildNode(cloak)
        cloak.addChildNode(Self.surface(16, 60, cloth, centre: { u in V(0, -56 * u, 30) }) { u, v in
            let x = (v - 0.5) * 2 * (19 + 28 * pow(u, 0.75)); return V(x, -u * (43 + 6 * hem(v, 6)), -8 - 10 * u + 0.004 * x * x + 1.8 * u * sin(v * 26)) })
    }

    // MARK: Paint

    /// What polished gold sees around it: a warm room with two bright windows, painted once.
    private static let workshop: CGImage? = {
        guard let c = CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [0x6A3A10, 0xB4741F, 0x8A5214, 0xE8B850, 0xFFF3C8].map { BuddyPen.rgb($0) } as CFArray, locations: [0, 0.38, 0.5, 0.62, 1])!
        c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 64), options: [])
        let pen = BuddyPen(c: c)
        for (x, y, r) in [(CGFloat(44), CGFloat(46), CGFloat(13)), (92, 42, 9), (20, 24, 7)] { pen.glow(x, y, r, BuddyPen.rgb(0xFFFDF0, 1)) }
        return c.makeImage()
    }()

    override func coat(_ pen: BuddyPen) { coat(pen, front: true) }
    private func coat(_ pen: BuddyPen, front: Bool) {
        let m = form.mask
        pen.fade(CGPath(rect: m.insetBy(dx: -4, dy: -4), transform: nil), pen.t(plan.light), pen.t(plan.skin), lean: 0)
        // The lower face is a little lighter, like a muzzle.
        if front { pen.c.saveGState(); pen.c.translateBy(x: 100, y: 119); pen.c.scaleBy(x: 1.5, y: 1); pen.glow(0, 0, 24, pen.t(plan.belly, 0.7)); pen.c.restoreGState() }
    }
    override func emblem(_ p: BuddyPen) { p.fill("M20 10Q31 14 29 22Q28 29 20 34Q12 29 11 22Q9 14 20 10Z", BuddyPen.rgb(0xF7D27A)); p.fill(BuddyPen.oval(20, 21, 4, 4), BuddyPen.rgb(0x2B4AA3)) }

    override func dye(_ turn: CGFloat) {
        let pen = { (hex: Int) in NSColor(cgColor: BuddyPen.rgb(BuddyPen.turned(hex, by: turn)))! }
        hide.diffuse.contents = pen(plan.skin); feet.diffuse.contents = pen(plan.light); lobe.diffuse.contents = pen(plan.lobe); nose.diffuse.contents = pen(plan.dark); whisker.diffuse.contents = pen(plan.whisker); gem.diffuse.contents = pen(0xC46BF0); horn.diffuse.contents = pen(plan.wild ? 0x3B3040 : 0x5B4A86); if plan.wild { nose.diffuse.contents = pen(0x5570CC); shell.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x5A3524)); shell.reflective.intensity = 0.12; gold.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0xB9742C)); gold.reflective.intensity = 0.42 }
        back.diffuse.contents = paint(form.mask, 2, turn: turn) { self.coat($0, front: false) }
        hair.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 8, height: 64), 2, turn: turn) { p in p.fade(CGPath(rect: CGRect(x: -1, y: -1, width: 10, height: 66), transform: nil), p.t(self.plan.hair.root), p.t(self.plan.hair.tip), lean: 0) }
        let c = Self.chest
        for m in [belly, rump] {
            m.diffuse.contents = paint(c, 3, turn: turn) { p in
                p.fade(CGPath(rect: c.insetBy(dx: -2, dy: -2), transform: nil), p.t(self.plan.dark), p.t(self.plan.skin), lean: 0)
                if m === self.belly { p.fill(BuddyPen.oval(100, 156, 16.5, 17), p.t(self.plan.belly, 0.95)) }
            }
        }
        sleeve.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 8, height: 100), 2, turn: turn) { p in p.fade(CGPath(rect: CGRect(x: -1, y: -1, width: 10, height: 102), transform: nil), p.t(self.plan.skin), p.t(self.plan.light), lean: 0) }
        cloth.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 60, height: 60), 2, turn: turn) { p in p.fade(CGPath(rect: CGRect(x: -1, y: -1, width: 62, height: 62), transform: nil), p.t(self.plan.cloth.0), p.t(self.plan.cloth.1), lean: 0) }
    }

    override func lights() {
        light(.ambient, 640, NSColor(srgbRed: 1, green: 0.96, blue: 0.97, alpha: 1))
        light(.directional, 500, NSColor(srgbRed: 1, green: 0.98, blue: 0.94, alpha: 1), from: V(-0.5, 0.8, 1.05), shadow: true)
        light(.directional, 120, NSColor(srgbRed: 1, green: 0.85, blue: 0.95, alpha: 1), from: V(0.7, -0.6, 0.8))
        light(.directional, 360, NSColor(srgbRed: 0.85, green: 0.95, blue: 1, alpha: 1), from: V(0.75, 0.45, -0.75))   // a bright edge, for dark wallpapers
    }

    override func pose(_ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ g: CGVector, _ beat: Double) {
        super.pose(who, mood, p, g, beat)
        for (i, s) in [CGFloat(-1), 1].enumerated() where plan.wild {
            // Stern by nature; a glad mood lifts it.
            brows[i].position.y = 17 + CGFloat(p.browRaise + (i == 0 ? 0 : p.browSkew)) * 0.55
            brows[i].eulerAngles.z = s * (0.24 - CGFloat(p.browTilt) * 0.8 - CGFloat(max(0, p.browRaise)) * 0.03 - (mood == .happy || mood == .giggling ? 0.2 : 0))
        }
        for (i, s) in [CGFloat(-1), 1].enumerated() {
            let up = CGFloat(min(1, max(0, p.arms + Double(s) * p.flail) + p.bar))
            plates[i].eulerAngles.z = -s * 0.32 + s * 0.4 * up
        }
    }
}
