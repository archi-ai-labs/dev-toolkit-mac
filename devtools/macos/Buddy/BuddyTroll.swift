import AppKit
import SceneKit
import simd

/// The troll warrior: stern and stocky on two hooves, a large head with a crest of flat planes, glowing eyes, two strands at the
/// chin, a ringed tail, and leather armour edged with bronze (see Buddy3D.swift).
final class SolidTroll: Buddy3D {
    private static let light = 0x7F99DC, skin = 0x6780C6, dark = 0x3D4F90
    private static let middle = V(0, 35, 0)

    private let back = SCNMaterial(), hide = SCNMaterial(), brow = SCNMaterial(), lobe = SCNMaterial(), whisker = SCNMaterial(), hand = SCNMaterial()
    private let hoof = SCNMaterial(), claw = SCNMaterial(), hollow = SCNMaterial(), bronze = SCNMaterial(), gold = SCNMaterial(), leather = SCNMaterial(), cloth = SCNMaterial()
    private let plates = [SCNNode(), SCNNode()], strands = [SCNNode(), SCNNode()], brows = [SCNNode(), SCNNode()], tail = SCNNode(), apron = SCNNode()

    init?() {
        super.init(Form(neck: V(0, 4, 0), hips: V(0, -34, 0), mask: CGRect(x: 62, y: 22, width: 76, height: 82), shoulder: V(30, -6, 1), arm: 36, sleeve: (17, 16, 13),
                        page: V(40, -34, 36), temple: V(33, 42, 27), ear: V(41, 34, 12), book: V(0, -34, 41), cup: V(21, 12, 50), hang: -34))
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
    /// Flat planes with hard edges; `inside` is a point behind all of them.
    private static func facets(_ faces: [[V]], _ material: SCNMaterial, inside: V) -> SCNNode {
        let n = SCNNode()
        for f in faces { for k in 1..<(f.count - 1) {
            let (a, b, c) = (f[0], f[k], f[k + 1])
            n.addChildNode(surface(1, 1, material, centre: { _ in inside }) { u, v in mix(a, mix(b, c, v), max(u, 0.0001)) })
        } }
        return n.flattenedClone()
    }
    /// A plate cut out of sheet metal, facing you.
    private static func sheet(_ p: [(CGFloat, CGFloat)], _ depth: CGFloat, _ edge: CGFloat, _ material: SCNMaterial) -> SCNNode {
        let path = NSBezierPath(); path.move(to: NSPoint(x: p[0].0, y: p[0].1)); p.dropFirst().forEach { path.line(to: NSPoint(x: $0.0, y: $0.1)) }; path.close()
        let g = SCNShape(path: path, extrusionDepth: depth); g.chamferRadius = edge; g.materials = [material]
        return SCNNode(geometry: g)
    }
    /// Leather in a bronze frame.
    private func framed(_ p: [(CGFloat, CGFloat)], rim: CGFloat = 0.74) -> SCNNode {
        let n = SCNNode(), cx = p.map(\.0).reduce(0, +) / CGFloat(p.count), cy = p.map(\.1).reduce(0, +) / CGFloat(p.count)
        n.addChildNode(Self.sheet(p, 2.6, 0.9, bronze))
        let inner = Self.sheet(p.map { (cx + ($0.0 - cx) * rim, cy + ($0.1 - cy) * rim) }, 1.4, 0.4, leather); inner.position.z = 1.1; n.addChildNode(inner)
        return n
    }
    /// Turned on a lathe: rings of (height, half width, half depth) from top to bottom.
    private static func turned(_ c: V, _ rings: [V], _ material: SCNMaterial, _ around: Int = 28) -> SCNNode {
        let line = curve(rings, 24), h = (rings[0].x + rings[rings.count - 1].x) / 2
        return surface(24, around, material, centre: { u in c + V(0, h + (line[Int(u * 24)].x - h) * 0.6, 0) }) { u, v in
            let t = u * 24, i = min(23, Int(t)), r = mix(line[i], line[i + 1], t - Float(i)), a = v * 2 * .pi
            return c + V(cos(a) * r.y, r.x, sin(a) * r.z)
        }
    }
    private static func ring(_ c: V, _ rx: Float, _ rz: Float, _ w: Float, _ material: SCNMaterial) -> SCNNode {
        cord((0...36).map { let a = Float($0) / 36 * 2 * .pi; return c + V(cos(a) * rx, 0, sin(a) * rz) }, material, around: 8) { _ in w }
    }
    /// A small bronze skull, cross on the knees.
    private func bone(_ k: Float, cross: Bool) -> SCNNode {
        let n = SCNNode()
        n.addChildNode(Self.ball(V(0, 1.6, 0) * k, V(6.2, 5.6, 4.2) * k, gold, 14))
        n.addChildNode(Self.ball(V(0, -3.6, 0.7) * k, V(4.2, 3.2, 3.2) * k, gold, 10))
        for s: Float in [-1, 1] {
            n.addChildNode(Self.ball(V(s * 2.6, 0.4, 3.3) * k, V(1.75, 1.7, 1.3) * k, hollow, 8))
            if cross { n.addChildNode(Self.cord([V(s * 0.5, 1.4, 4.4) * k, V(s * 2.6, 2.4, 4.2) * k, V(s * 4.9, 3.4, 2.6) * k], gold, around: 8) { u in (0.5 + 0.6 * sin(u * .pi)) * k }) }
        }
        n.addChildNode(Self.ball(V(0, -1.9, 3.7) * k, V(0.75, 1, 0.7) * k, hollow, 6))
        for x: Float in [-1.8, -0.6, 0.6, 1.8] { n.addChildNode(Self.ball(V(x, -5.7, 2.5) * k, V(0.62, 1.2, 0.8) * k, gold, 6)) }
        return n
    }

    private static func skull(_ a: Float, _ b: Float) -> V {
        func soft(_ x: Float, _ e: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), e) }
        // Nearly a block: straight sides, a broad jaw that narrows a little.
        let y = soft(cos(a), 0.86), ring = pow(max(0, sin(a)), 0.5), jaw = 1 - 0.05 * max(0, -y)
        return V(34.5 * ring * soft(cos(b), 0.74) * jaw, 34.5 * y, 31 * ring * soft(sin(b), 0.84) * jaw) + middle
    }

    override func build() {
        for m in [back, hide, brow, lobe, whisker, hand, hoof, claw, hollow, leather, cloth] { Self.soft(m) }
        for m in [hide, back, brow, hand, whisker] { m.specular.contents = NSColor(white: 0.26, alpha: 1); m.shininess = 0.35 }
        for (m, c, shine) in [(bronze, 0x866644, 0.15), (gold, 0xA5844F, 0.2)] as [(SCNMaterial, Int, CGFloat)] {
            m.lightingModel = .blinn; m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(c)); m.specular.contents = NSColor(cgColor: BuddyPen.rgb(0xFFE9B8)); m.shininess = 0.6
            m.reflective.contents = Self.workshop; m.reflective.intensity = shine
        }
        leather.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x64443A)); leather.specular.contents = NSColor(white: 0.3, alpha: 1)
        cloth.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x54382F)); cloth.isDoubleSided = true
        hollow.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x2E1C12)); hoof.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x5B4F55)); claw.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x2C2A3C))
        headParts(); body(); armour(); below()
    }

    private func headParts() {
        skull.append(Self.surface(36, 36, face, canvas: form.mask, centre: { _ in Self.middle }) { u, v in Self.skull(u * .pi, v * .pi) })
        skull.append(Self.surface(24, 24, back, canvas: form.mask, centre: { _ in Self.middle }) { u, v in Self.skull(u * .pi, .pi + v * .pi) })
        skull.forEach(head.addChildNode)
        // The crest: a roof of flat planes, and a folded blade over the forehead with two ribs on each side.
        let roof = Self.sheet([(-33, 46), (-36, 64), (-27, 77), (0, 91), (27, 77), (36, 64), (33, 46)], 48, 8, hide); roof.position.z = -3; head.addChildNode(roof)
        let b = V(0, 43, 33), k = V(0, 67, 38), t = V(0, 85, 22), t2 = V(0, 85, 8)
        func l(_ s: Float) -> V { V(s * 17.5, 69, 25) }; func l2(_ s: Float) -> V { V(s * 17.5, 69, 8) }
        head.addChildNode(Self.facets([-1, 1].flatMap { (s: Float) in [[b, l(s), k], [k, l(s), t], [l(s), t, t2, l2(s)], [b, l(s), l2(s)]] }, hand, inside: V(0, 62, 10)))
        for s: Float in [-1, 1] {
            for (p, w) in [([V(s * 9, 45, 28), V(s * 14, 55, 29), V(s * 23, 68, 21)], Float(5.4)), ([V(s * 16, 46, 26), V(s * 23, 54, 26), V(s * 31, 63, 15)], 4.8)] {
                head.addChildNode(Self.cord(Self.curve(p, 14), hide, around: 12) { u in w * pow(max(0.02, sin((0.12 + 0.8 * u) * .pi)), 0.5) })
            }
            let line = Self.curve([V(s * 29, 32, -2), V(s * 38, 37, -4), V(s * 46, 45, -8), V(s * 53, 57, -12)], 20)
            head.addChildNode(Self.cord(line, hide, around: 18, flat: 0.5, pointed: true) { u in 11.5 * pow(max(0, 1 - pow(u, 1.5)), 1.1) * min(1, 0.75 + u * 1.5) })
            let inner = Self.curve([V(s * 32, 33, 2.4), V(s * 38.5, 37, 0.8), V(s * 45, 43.5, -3), V(s * 48.5, 49, -6)], 16)
            head.addChildNode(Self.cord(inner, lobe, around: 14, flat: 0.42, pointed: true) { u in 7 * pow(max(0, 1 - pow(u, 1.5)), 1.1) * min(1, 0.6 + u * 2) })
        }
        for (i, s) in [Float(-1), 1].enumerated() {
            let n = brows[i]; n.simdPosition = V(s * 16, 45, 31); head.addChildNode(n)
            n.addChildNode(Self.cord(Self.curve([V(-s * 12.5, -5, 3), V(-s * 6, -1.6, 3.6), V(s * 4, 1.6, 1.6), V(s * 14, 0, -5)], 18), brow, around: 14, flat: 0.8) { u in 0.8 + 3.9 * pow(max(0, sin((0.14 + 0.82 * u) * .pi)), 0.6) })
            n.childNodes.forEach { $0.castsShadow = false }   // the eyes glow: nothing darkens them
            // The strands at the chin.
            let m = strands[i]; m.simdPosition = V(s * 18, 10, 24); head.addChildNode(m)
            let line = Self.curve([V(0, 3, -4), V(s * 0.6, -4, 4), V(-s * 0.6, -13, 6), V(-s * 0.2, -20, 6.5), V(s * 4.4, -26.5, 5.5)], 30)
            m.addChildNode(Self.cord(line, whisker, around: 14, pointed: true) { u in (3.3 + 0.8 * sin(u * 5.2 - 0.6)) * pow(max(0, 1 - pow(u, 2.8)), 0.8) * sqrt(min(1, u * 6)) + 0.2 })
            m.addChildNode(Self.cord(Array(line[10...13]), gold, around: 16) { _ in 4.1 })
            for q in [10, 13] { m.addChildNode(Self.cord(Array(line[q...(q + 1)]), gold, around: 16) { _ in 4.7 }) }
        }
        // The nose: a straight bridge, a broad tip.
        head.addChildNode(Self.cord(Self.curve([V(0, 43, 29), V(0, 36, 31), V(0, 28, 33.5)], 10), hide, around: 12) { u in 3 + 1.5 * u })
        head.addChildNode(Self.ball(V(0, 27, 34), V(4.8, 3.5, 4.4), hide, 12))
        for s: Float in [-1, 1] { head.addChildNode(Self.ball(V(s * 4.3, 26.6, 32), V(2.9, 2.6, 3.2), hide, 10)) }
    }

    private func body() {
        trunk.append(Self.turned(V(0, 0, 0), [V(6, 8, 6), V(2, 20, 10), V(-6, 29, 13.5), V(-15, 27, 13), V(-24, 22, 12), V(-33, 23, 13), V(-44, 20, 12), V(-48, 2, 2)], hide, 32))
        trunk.forEach(torso.addChildNode)
        for s: Float in [-1, 1] {
            torso.addChildNode(Self.ball(V(s * 12, -8.8, 7), V(13.4, 8.4, 9.6), hide, 16))
            for (y, w) in [(Float(-18.2), Float(5.6)), (-24.6, 5.2)] { torso.addChildNode(Self.ball(V(s * 5.6, y, 8.8), V(w * 1.1, 3.7, 5.8), hide, 12)) }
            torso.addChildNode(Self.ball(V(s * 16.5, -21, 5), V(6.4, 8.4, 7.2), hide, 12))
        }
        for (i, s) in [Float(-1), 1].enumerated() {
            // An open hand: a palm, three fingers and a thumb with dark nails, and a leather cuff with bronze lips.
            let p = paws[i]
            p.addChildNode(Self.ball(V(0, -1, 0), V(7, 7, 4.4), hand, 14))
            for (x, y, a) in [(Float(-5), Float(-6), Float(-0.42)), (-0.6, -7.6, -0.04), (3.9, -6.6, 0.34)] as [(Float, Float, Float)] {
                let foot = V(s * x, y, 0.4), way = V(s * sin(a), -cos(a), 0), tip = foot + way * 7.5 + V(0, 0, 1.6)
                p.addChildNode(Self.tube([foot, foot + way * 3, foot + way * 5.4 + V(0, 0, 0.4), tip], (6, 5.6, 4.8), hand, 10))
                p.addChildNode(Self.ball(tip + way * 2.2 + V(0, 0, 0.3), V(1.7, 2.1, 1.5), claw, 8))
            }
            let foot = V(s * 5.2, 0.5, 1), tip = foot + V(s * 6.4, -3.4, 2.6)
            p.addChildNode(Self.tube([foot, foot + V(s * 2.6, -0.4, 1), foot + V(s * 4.6, -1.6, 2), tip], (6.6, 6, 5), hand, 10)); p.addChildNode(Self.ball(tip + V(s * 1.6, -1.4, 0.5), V(1.8, 1.8, 1.5), claw, 8))
            p.addChildNode(Self.turned(V(0, 0, 0), [V(21, 9.4, 9), V(15, 8.9, 8.6), V(9, 7.9, 7.6), V(5.5, 7.4, 7)], leather))
            p.addChildNode(Self.ring(V(0, 5.6, 0), 7.4, 7, 1.5, bronze)); p.addChildNode(Self.ring(V(0, 21, 0), 9.4, 9, 1.7, bronze))
            let guard_ = framed([(-4.5, 7), (0, 5.4), (4.5, 7), (5.4, 15), (2.2, 19), (0, 23), (-2.2, 19), (-5.4, 15)]); guard_.position.z = 8.6; p.addChildNode(guard_)
        }
    }

    private func armour() {
        for (i, s) in [Float(-1), 1].enumerated() {
            // The shoulder: a tall collar beside the cheek, a dome, a ram's curl and three spikes.
            let n = plates[i], f = CGFloat(s); n.simdPosition = V(s * 35, 0, 3); n.simdScale = V(1.18, 1.14, 1.1); torso.addChildNode(n)
            n.addChildNode(Self.surface(14, 28, bronze, centre: { _ in V(s * 5, -6, 0) }) { u, v in let a = u * .pi * 0.56, b = v * 2 * .pi; return V(s * 5 + 15.5 * sin(a) * cos(b), 13 * cos(a) - 2, 14 * sin(a) * sin(b)) })
            let collar = framed([(-9, -9), (-11.5, 3), (-8, 15), (-2, 19), (7, 13), (11, 1), (5, -11)].map { ($0.0 * f, $0.1) }, rim: 0.82); collar.position = SCNVector3(f * 1.5, 1.5, 9); collar.eulerAngles = SCNVector3(-0.12, f * 0.3, 0); n.addChildNode(collar)
            let line = (0...48).map { j -> V in let t = Float(j) / 48, a = 0.62 * Float.pi - t * 3.4 * .pi, r = 10 * pow(1 - t * 0.84, 0.9); return V(s * (6.5 + cos(a) * r), 0.5 + sin(a) * r, 13.5 + 3 * t) }
            n.addChildNode(Self.cord(line, gold, around: 12) { u in (3.5 - 1.7 * u) * sqrt(min(1, u * 9 + 0.05)) * sqrt(min(1, (1 - u) * 12)) * (1 + 0.09 * sin(u * 62)) + 0.1 })
            for (y, l, z) in [(Float(7), Float(8), Float(3)), (0, 9.5, 5), (-7, 8.5, 4)] { let a = V(s * 15, y, z); n.addChildNode(Self.cord(Self.curve([a, a + V(s * l * 0.6, 0.5, 1), a + V(s * l, -3.4, 1.5)], 10), gold, around: 10, pointed: true) { u in 3.7 * pow(max(0, 1 - u), 0.7) }) }
        }
        torso.addChildNode(Self.turned(V(0, 0, 0), [V(-27.5, 23.4, 14.8), V(-31, 24.6, 15.8), V(-34.5, 24.6, 15.8)], leather))
        for y: Float in [-27.4, -34.6] { torso.addChildNode(Self.ring(V(0, y, 0), 24.2, 15.4, 1.1, bronze)) }
        // The kilt, with a worn hem, and the plates that hang from the belt.
        torso.addChildNode(Self.surface(8, 72, cloth, centre: { u in V(0, -34 - 16 * u, 0) }) { u, v in
            let a = v * 2 * .pi, worn = 2.2 * abs(sin(a * 5.5)) + 1.3 * sin(a * 3 + 1), w = 1 + 0.02 * u * sin(a * 14)
            return V(cos(a) * (23.8 + 5.4 * u) * w, -33 - (15 + worn) * u, sin(a) * (15 + 3.6 * u) * w) })
        for s: CGFloat in [-1, 1] {
            for (x, z, turn, k) in [(CGFloat(16), CGFloat(16), CGFloat(0.42), CGFloat(1.1)), (26.6, 7.6, 1.05, 1)] {
                let q = framed([(-3.4, 0), (0, 1.6), (3.4, 0), (4.4, -8), (2.4, -10), (3.2, -14.5), (-2.6, -16), (-4.4, -9)].map { ($0.0 * k * s, $0.1 * k) }); q.position = SCNVector3(s * x, -37, z); q.eulerAngles = SCNVector3(-0.16, s * turn, 0); torso.addChildNode(q)
                let link = SCNTorus(ringRadius: 1.7, pipeRadius: 0.6); link.ringSegmentCount = 14; link.pipeSegmentCount = 6; link.materials = [gold]
                let o = SCNNode(geometry: link); o.position = SCNVector3(s * x, -35.2, z + 0.6); o.eulerAngles = SCNVector3(CGFloat.pi / 2, 0, 0); torso.addChildNode(o)
            }
        }
        apron.position = SCNVector3(0, -36, 18); apron.eulerAngles.x = -0.1; torso.addChildNode(apron)
        for (y, w, z) in [(CGFloat(-19), CGFloat(6), CGFloat(0)), (-12, 7.4, 1.2), (-5, 8.8, 2.4)] {
            let q = framed([(-w, 4), (w, 4), (w + 1.2, -2.5), (w * 0.62, -4), (0, -8), (-w * 0.62, -4), (-w - 1.2, -2.5)], rim: 0.78); q.position = SCNVector3(0, y, z); apron.addChildNode(q)
        }
        let wings = framed([(-11, 6), (-5, 4), (5, 4), (11, 6), (9, -5), (0, -8), (-9, -5)]); wings.position = SCNVector3(0, -30.5, 17.6); torso.addChildNode(wings)
        let skull = bone(1.35, cross: false); skull.position = SCNVector3(0, -31, 20.5); torso.addChildNode(skull)
    }

    /// Legs, knees, hooves and the tail.
    private func below() {
        for (i, s) in [Float(-1), 1].enumerated() {
            let n = legs[i], x = s * 18.5; hip(i, V(s * 12, -42, 0))
            n.addChildNode(Self.tube([V(s * 12, -40, 0), V(x, -50, 2), V(x, -60, 2), V(x, -76, 0)], (23, 20, 15), hide, 20))
            n.addChildNode(Self.turned(V(x, 0, 0.5), [V(-66, 8.8, 8.8), V(-71, 9, 9.2), V(-76, 10.4, 10.8), V(-80, 11.6, 12.2)], leather))
            for (y, r, w) in [(Float(-66), Float(8.9), Float(1.1)), (-75, 10.2, 1.1), (-80, 11.6, 1.4)] { n.addChildNode(Self.ring(V(x, y, 0.5), r, r + 0.4, w, bronze)) }
            // A cloven hoof.
            for t: Float in [-1, 1] {
                n.addChildNode(Self.surface(12, 18, hoof, centre: { _ in V(x + t * 5, -86, 3) }) { u, v in
                    let a = v * 2 * .pi, r = u < 0.78 ? 0.62 + 0.38 * (u / 0.78) : (1 - u) / 0.22, y = u < 0.78 ? -79 - 12 * u / 0.78 : -91
                    return V(x + t * 5 + cos(a) * 5.3 * r - t * 0.8 * max(0, sin(a)), y, 3 + sin(a) * (sin(a) > 0 ? 14 : 9) * r) })
            }
            let plate = framed([(-8.4, 3), (-5, 8), (0, 9.4), (5, 8), (8.4, 3), (6.4, -5), (0, -9), (-6.4, -5)], rim: 0.8); plate.position = SCNVector3(CGFloat(x), -56.5, 11); plate.eulerAngles.y = CGFloat(s) * 0.2; n.addChildNode(plate)
            let k = bone(1.12, cross: true); k.position = SCNVector3(CGFloat(x) + CGFloat(s) * 0.4, -56, 13.6); k.eulerAngles.y = CGFloat(s) * 0.2; n.addChildNode(k)
        }
        tail.simdPosition = V(-8, -42, -10); torso.addChildNode(tail)
        let line = Self.curve([V(2, 2, 0), V(-20, -8, -6), V(-37, -17, -6), V(-46, -29, -3), V(-41, -40, 0), V(-32, -44, 2)], 40)
        tail.addChildNode(Self.cord(line, hide, around: 16, pointed: true) { u in 7.6 * pow(max(0, 1 - pow(u, 1.8)), 0.75) + 0.3 })
        for (a, w) in [(18, Float(6.7)), (27, 5)] { tail.addChildNode(Self.cord(Array(line[(a - 1)...(a + 1)]), gold, around: 14) { _ in w }) }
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
        pen.fade(CGPath(rect: m.insetBy(dx: -4, dy: -4), transform: nil), pen.t(Self.skin), pen.t(Self.light), lean: 0)
        guard front else { return }
        // Deep sockets, and a violet warmth on the cheeks.
        for s: CGFloat in [-1, 1] {
            pen.c.saveGState(); pen.c.translateBy(x: 100 + s * 16, y: 64); pen.c.scaleBy(x: 1.25, y: 1); pen.glow(0, 0, 14, pen.t(Self.dark, 0.95)); pen.c.restoreGState()
            pen.glow(100 + s * 26, 78, 11, pen.t(0xA072C8, 0.55))
        }
        pen.c.saveGState(); pen.c.translateBy(x: 100, y: 91); pen.c.scaleBy(x: 2, y: 0.6); pen.glow(0, 0, 7, pen.t(Self.dark, 0.4)); pen.c.restoreGState()   // under the lip
    }
    override func emblem(_ p: BuddyPen) { p.fill("M20 10Q31 14 29 22Q28 29 20 34Q12 29 11 22Q9 14 20 10Z", BuddyPen.rgb(0xF7D27A)); p.fill(BuddyPen.oval(20, 21, 4, 4), BuddyPen.rgb(0x2B4AA3)) }

    override func dye(_ turn: CGFloat) {
        let pen = { (hex: Int) in NSColor(cgColor: BuddyPen.rgb(BuddyPen.turned(hex, by: turn)))! }
        hide.diffuse.contents = pen(0x6C86CC); hand.diffuse.contents = pen(0x7A94D8); brow.diffuse.contents = pen(0x6680C6); lobe.diffuse.contents = pen(0x9276BC); whisker.diffuse.contents = pen(0x4A5C96)
        back.diffuse.contents = paint(form.mask, 2, turn: turn) { self.coat($0, front: false) }
        sleeve.diffuse.contents = pen(0x6C86CC)
    }

    override func lights() {
        light(.ambient, 420, NSColor(srgbRed: 1, green: 0.96, blue: 0.97, alpha: 1))
        light(.directional, 800, NSColor(srgbRed: 1, green: 0.98, blue: 0.94, alpha: 1), from: V(-0.55, 0.85, 1), shadow: true)
        light(.directional, 150, NSColor(srgbRed: 1, green: 0.85, blue: 0.95, alpha: 1), from: V(0.7, -0.6, 0.8))
        light(.directional, 420, NSColor(srgbRed: 1, green: 0.75, blue: 0.95, alpha: 1), from: V(0.8, 0.4, -0.7))   // a bright edge, for dark wallpapers
    }

    override func pose(_ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ g: CGVector, _ beat: Double) {
        super.pose(who, mood, p, g, beat)
        for (i, s) in [CGFloat(-1), 1].enumerated() {
            // Stern by nature; a glad mood lifts the brows.
            let glad: CGFloat = mood == .happy || mood == .giggling ? 1 : 0
            brows[i].position.y = 45 + CGFloat(p.browRaise + (i == 0 ? 0 : p.browSkew)) * 0.4 + 2.5 * glad
            brows[i].eulerAngles.z = s * (0.1 - CGFloat(p.browTilt) * 0.6 - 0.42 * glad)
            let up = CGFloat(min(1, max(0, p.arms + Double(s) * p.flail) + p.bar))
            plates[i].eulerAngles.z = -s * 0.1 + s * 0.42 * up
        }
    }
}
