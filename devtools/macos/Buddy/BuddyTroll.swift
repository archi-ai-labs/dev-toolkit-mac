import AppKit
import SceneKit
import simd

/// The troll warrior: stern and stocky on two hooves, a large head with a crest of flat planes, glowing eyes, two strands at the
/// chin, a ringed tail, and leather armour edged with bronze (see Buddy3D.swift).
final class SolidTroll: Buddy3D {
    private static let light = 0x7F99DC, skin = 0x6780C6, dark = 0x3D4F90
    private static let middle = V(0, 35, 0), strand = CGRect(x: 88, y: 95, width: 24, height: 34)

    private let back = SCNMaterial(), hide = SCNMaterial(), brow = SCNMaterial(), lobe = SCNMaterial(), shade = SCNMaterial(), feeler = SCNMaterial(), hand = SCNMaterial()
    private let hoof = SCNMaterial(), claw = SCNMaterial(), hollow = SCNMaterial(), bronze = SCNMaterial(), gold = SCNMaterial(), leather = SCNMaterial(), cloth = SCNMaterial()
    private let plates = [SCNNode(), SCNNode()], strands = [SCNNode(), SCNNode()], brows = [SCNNode(), SCNNode()], tail = SCNNode(), apron = SCNNode(), specs = SCNNode()
    private let ears = [SCNNode(), SCNNode()], fingers = [SCNNode(), SCNNode()], thumbs = [SCNNode(), SCNNode()], pointers = [SCNNode(), SCNNode()]
    /// The flame it plays with: the whole of it, its tongues, its sparks, the light around it, and their colours from the outside in.
    private let fire = SCNNode(), tongues = (0..<4).map { _ in SCNNode() }, sparks = (0..<4).map { _ in SCNNode() }, glow = SCNNode()
    private let blaze = [SCNMaterial(), SCNMaterial(), SCNMaterial(), SCNMaterial()]

    init?() {
        super.init(Form(neck: V(0, 4, 0), hips: V(0, -34, 0), mask: CGRect(x: 62, y: 22, width: 76, height: 82), shoulder: V(30, -6, 1), arm: 36, sleeve: (17, 16, 13),
                        page: V(40, -34, 36), temple: V(33, 42, 27), ear: V(41, 34, 12), book: V(0, -34, 41), cup: V(21, 12, 50), hang: -71, slack: 2, idle: V(11.1, -32.1, 7)))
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
    private static func cord(_ line: [V], _ material: SCNMaterial, around: Int = 12, flat: Float = 1, pointed: Bool = false, canvas: CGRect? = nil, _ radius: @escaping (Float) -> Float) -> SCNNode {
        let n = line.count - 1
        func way(_ i: Int) -> V { simd_normalize(line[min(n, i + 1)] - line[max(0, i - 1)]) }
        var side = simd_normalize(simd_cross(way(0), abs(way(0).z) > 0.9 ? V(0, 1, 0) : V(0, 0, 1))), frame: [(V, V)] = []
        for i in 0...n { let w = way(i); side = simd_normalize(side - w * simd_dot(side, w)); frame.append((side, simd_cross(side, w))) }
        func near(_ u: Float) -> Float { pointed ? 1 - pow(1 - u, 2.2) : u }
        return surface(n, around, material, canvas: canvas, centre: { u in let t = near(u) * Float(n), i = min(n - 1, Int(t)); return mix(line[i], line[i + 1], t - Float(i)) }) { u, v in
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
        // Nearly a block down to the cheeks; below them the jaw narrows to a round chin that stands out over the chest.
        let low = max(0, -cos(a)), y = soft(cos(a), 0.86), ring = pow(max(0, sin(a)), 0.5 + 0.1 * low), jaw = 1 - 0.27 * pow(low, 1.7)
        let chin = 9 * low * low
        return V(34.5 * ring * soft(cos(b), 0.74 + 0.16 * low) * jaw, 34.5 * y - 2.5 * low * low, 31 * ring * soft(sin(b), 0.84) * (1 - 0.12 * low) + chin) + middle
    }

    override func build() {
        for m in [back, hide, brow, lobe, shade, feeler, hand, hoof, claw, hollow, leather, cloth] { Self.soft(m) }
        for m in [hide, back, brow, hand, shade, feeler] { m.specular.contents = NSColor(white: 0.26, alpha: 1); m.shininess = 0.35 }
        for (m, c, shine) in [(bronze, 0x866644, 0.15), (gold, 0xA5844F, 0.2)] as [(SCNMaterial, Int, CGFloat)] {
            m.lightingModel = .blinn; m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(c)); m.specular.contents = NSColor(cgColor: BuddyPen.rgb(0xFFE9B8)); m.shininess = 0.6
            m.reflective.contents = Self.workshop; m.reflective.intensity = shine
        }
        leather.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x64443A)); leather.specular.contents = NSColor(white: 0.3, alpha: 1)
        cloth.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x54382F)); cloth.isDoubleSided = true
        hollow.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x2E1C12)); hoof.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x5B4F55)); claw.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x2C2A3C))
        headParts(); body(); armour(); below()
        // Over a hundred small shapes: those that move as one and look alike become one, or each is a call to the GPU.
        let joints = plates + strands + brows + ears + fingers + thumbs + pointers + paws + legs + [tail, apron, specs, head, torso], apart = Set(joints + skull + trunk)
        for j in joints {
            // All on one level first: flattenedClone forgets where a part of a part was.
            let whole = SCNNode()
            for n in j.childNodes where !apart.contains(n) { gather(n, SCNMatrix4Identity, into: whole); n.removeFromParentNode() }
            guard !whole.childNodes.isEmpty else { continue }
            let one = whole.flattenedClone(); one.castsShadow = !brows.contains(j); j.addChildNode(one)
        }
        flame()
    }

    private func gather(_ n: SCNNode, _ above: SCNMatrix4, into whole: SCNNode) {
        let place = SCNMatrix4Mult(n.transform, above)
        if let g = n.geometry { let c = SCNNode(geometry: g); c.transform = place; whole.addChildNode(c) }
        n.childNodes.forEach { gather($0, place, into: whole) }
    }

    private func headParts() {
        skull.append(Self.surface(36, 36, face, canvas: form.mask, centre: { _ in Self.middle }) { u, v in Self.skull(u * .pi, v * .pi) })
        skull.append(Self.surface(24, 24, back, canvas: form.mask, centre: { _ in Self.middle }) { u, v in Self.skull(u * .pi, .pi + v * .pi) })
        skull.forEach(head.addChildNode)
        head.addChildNode(Self.ball(V(0, 6, 8), V(19, 10.5, 12.5), shade, 24))   // the throat, in the shadow of the jaw: it sets the chin off from the chest
        // The crest: a roof of flat planes, and a folded blade over the forehead with two ribs on each side.
        let roof = Self.sheet([(-33, 46), (-36, 64), (-27, 77), (0, 91), (27, 77), (36, 64), (33, 46)], 48, 8, hide); roof.position.z = -3; head.addChildNode(roof)
        let b = V(0, 43, 33), k = V(0, 67, 38), t = V(0, 85, 22), t2 = V(0, 85, 8)
        func l(_ s: Float) -> V { V(s * 17.5, 69, 25) }; func l2(_ s: Float) -> V { V(s * 17.5, 69, 8) }
        head.addChildNode(Self.facets([-1, 1].flatMap { (s: Float) in [[b, l(s), k], [k, l(s), t], [l(s), t, t2, l2(s)], [b, l(s), l2(s)]] }, hand, inside: V(0, 62, 10)))
        for (i, s) in [Float(-1), 1].enumerated() {
            for (p, w) in [([V(s * 9, 45, 28), V(s * 14, 55, 29), V(s * 23, 68, 21)], Float(5.4)), ([V(s * 16, 46, 26), V(s * 23, 54, 26), V(s * 31, 63, 15)], 4.8)] {
                head.addChildNode(Self.cord(Self.curve(p, 14), hide, around: 12) { u in w * pow(max(0.02, sin((0.12 + 0.8 * u) * .pi)), 0.5) })
            }
            let ear = ears[i], root = V(s * 31, 33, -2); ear.simdPosition = root; ear.simdPivot = simd_float4x4(translation: root); head.addChildNode(ear)
            let line = Self.curve([V(s * 29, 32, -2), V(s * 38, 37, -4), V(s * 46, 45, -8), V(s * 53, 57, -12)], 20)
            ear.addChildNode(Self.cord(line, hide, around: 18, flat: 0.5, pointed: true) { u in 11.5 * pow(max(0, 1 - pow(u, 1.5)), 1.1) * min(1, 0.75 + u * 1.5) })
            let inner = Self.curve([V(s * 32, 33, 2.4), V(s * 38.5, 37, 0.8), V(s * 45, 43.5, -3), V(s * 48.5, 49, -6)], 16)
            ear.addChildNode(Self.cord(inner, lobe, around: 14, flat: 0.42, pointed: true) { u in 7 * pow(max(0, 1 - pow(u, 1.5)), 1.1) * min(1, 0.6 + u * 2) })
        }
        for (i, s) in [Float(-1), 1].enumerated() {
            let n = brows[i]; n.simdPosition = V(s * 16, 45, 31); head.addChildNode(n)
            n.addChildNode(Self.cord(Self.curve([V(-s * 12.5, -5, 3), V(-s * 6, -1.6, 3.6), V(s * 4, 1.6, 1.6), V(s * 14, 0, -5)], 18), brow, around: 14, flat: 0.8) { u in 0.8 + 3.9 * pow(max(0, sin((0.14 + 0.82 * u) * .pi)), 0.6) })
            n.childNodes.forEach { $0.castsShadow = false }   // the eyes glow: nothing darkens them
            // The strands at the chin.
            let m = strands[i]; m.simdPosition = V(s * 20.5, 9, 22); head.addChildNode(m)
            let line = Self.curve([V(0, 3, -4), V(s * 0.6, -4, 4), V(-s * 0.6, -13, 6), V(-s * 0.2, -20, 6.5), V(s * 4.4, -26.5, 5.5)], 30)
            m.addChildNode(Self.cord(line, feeler, around: 14, pointed: true, canvas: Self.strand) { u in (3.3 + 0.8 * sin(u * 5.2 - 0.6)) * pow(max(0, 1 - pow(u, 2.8)), 0.8) * sqrt(min(1, u * 6)) + 0.2 })
            m.addChildNode(Self.cord(Array(line[10...13]), gold, around: 16) { _ in 4.1 })
            for q in [10, 13] { m.addChildNode(Self.cord(Array(line[q...(q + 1)]), gold, around: 16) { _ in 4.7 }) }
        }
        // The nose: a straight bridge, a broad tip.
        head.addChildNode(Self.cord(Self.curve([V(0, 43, 29), V(0, 36, 31), V(0, 28, 33.5)], 10), hide, around: 12) { u in 3 + 1.5 * u })
        head.addChildNode(Self.ball(V(0, 27, 34), V(4.8, 3.5, 4.4), hide, 12))
        // Reading glasses, low on the nose.
        for s: Float in [-1, 1] {
            specs.addChildNode(Self.cord((0...30).map { let a = Float($0) / 30 * 2 * .pi; return V(s * 15.5 + cos(a) * 10.5, 31 + sin(a) * 9.5, 35.5 - abs(s * 15.5 + cos(a) * 10.5) * 0.12) }, claw, around: 8) { _ in 1.15 })
            specs.addChildNode(Self.cord([V(s * 25.6, 32, 32.4), V(s * 34.6, 34, 20), V(s * 35, 35, 4)], claw, around: 6) { _ in 0.9 })
        }
        specs.addChildNode(Self.cord(Self.curve([V(-5.2, 32, 35), V(0, 34.5, 39), V(5.2, 32, 35)], 8), claw, around: 8) { _ in 1.1 })
        head.addChildNode(specs)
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
            let f = fingers[i], knuckles = V(0, -5.5, 0); f.simdPosition = knuckles; f.simdPivot = simd_float4x4(translation: knuckles); p.addChildNode(f)
            let one = pointers[i]; one.simdPosition = knuckles; one.simdPivot = f.simdPivot; p.addChildNode(one)   // the forefinger, which can point
            for (x, y, a) in [(Float(-5), Float(-6), Float(-0.42)), (-0.6, -7.6, -0.04), (3.9, -6.6, 0.34)] as [(Float, Float, Float)] {
                let foot = V(s * x, y, 0.4), way = V(s * sin(a), -cos(a), 0), tip = foot + way * 7.5 + V(0, 0, 1.6)
                let f = x > 3 ? one : f
                f.addChildNode(Self.tube([foot, foot + way * 3, foot + way * 5.4 + V(0, 0, 0.4), tip], (6, 5.6, 4.8), hand, 10))
                f.addChildNode(Self.ball(tip + way * 2.2 + V(0, 0, 0.3), V(1.7, 2.1, 1.5), claw, 8))
            }
            let foot = V(s * 5.2, 0.5, 1), tip = foot + V(s * 6.4, -3.4, 2.6)
            let h = thumbs[i]; h.simdPosition = foot; h.simdPivot = simd_float4x4(translation: foot); p.addChildNode(h)
            h.addChildNode(Self.tube([foot, foot + V(s * 2.6, -0.4, 1), foot + V(s * 4.6, -1.6, 2), tip], (6.6, 6, 5), hand, 10)); h.addChildNode(Self.ball(tip + V(s * 1.6, -1.4, 0.5), V(1.8, 1.8, 1.5), claw, 8))
            p.addChildNode(Self.turned(V(0, 0, 0), [V(21, 9.4, 9), V(15, 8.9, 8.6), V(9, 7.9, 7.6), V(5.5, 7.4, 7)], leather))
            p.addChildNode(Self.ring(V(0, 5.6, 0), 7.4, 7, 1.5, bronze)); p.addChildNode(Self.ring(V(0, 21, 0), 9.4, 9, 1.7, bronze))
            let guard_ = framed([(-4.5, 7), (0, 5.4), (4.5, 7), (5.4, 15), (2.2, 19), (0, 23), (-2.2, 19), (-5.4, 15)]); guard_.position.z = 8.6; p.addChildNode(guard_)
        }
    }

    private func armour() {
        for (i, s) in [Float(-1), 1].enumerated() {
            // The shoulder: a tall collar beside the cheek, a dome, a ram's curl and three spikes.
            let n = plates[i], f = CGFloat(s); n.simdPosition = V(s * 32, -1, 3); n.simdScale = V(0.88, 0.86, 0.92); torso.addChildNode(n)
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
            // Like a horse's hind leg: the knee forward, the hock back, then down to the hoof; turned out, so that it shows from the front.
            hip(i, V(s * 12, -42, 0))
            let n = SCNNode(); n.simdPosition = V(s * 18, 0, 0); n.eulerAngles.y = CGFloat(s) * 0.55; legs[i].addChildNode(n)
            let line = Self.curve([V(-s * 4, -37, -3.5), V(-s * 1, -48, 0), V(0, -57.5, 5), V(0, -64.5, 0), V(0, -71, -7), V(0, -78, -4), V(0, -84, 2)], 36)
            n.addChildNode(Self.cord(line, hide, around: 20) { u in u < 0.33 ? 11.4 - 3.2 * u : 6 + 4.35 * pow(max(0, 1 - (u - 0.33) / 0.34), 1.1) })
            // The greave, along the cannon bone.
            let greave = SCNNode(); greave.simdPosition = V(0, -77, -3); greave.eulerAngles.x = -0.36; n.addChildNode(greave)
            greave.addChildNode(Self.turned(V(0, 0, 0), [V(6.5, 7.8, 7.8), V(2, 7.8, 8.2), V(-3, 9.4, 9.8), V(-6, 10.8, 11.4)], leather))
            for (y, r, w) in [(Float(6.5), Float(7.8), Float(1.1)), (-1, 8.8, 1.1), (-6, 10.8, 1.4)] { greave.addChildNode(Self.ring(V(0, y, 0), r, r + 0.4, w, bronze)) }
            // A cloven hoof.
            for t: Float in [-1, 1] {
                n.addChildNode(Self.surface(12, 18, hoof, centre: { _ in V(t * 5, -87, 4) }) { u, v in
                    let a = v * 2 * .pi, r = u < 0.78 ? 0.62 + 0.38 * (u / 0.78) : (1 - u) / 0.22, y = u < 0.78 ? -81 - 10 * u / 0.78 : -91
                    return V(t * 5 + cos(a) * 5.3 * r - t * 0.8 * max(0, sin(a)), y, 4 + sin(a) * (sin(a) > 0 ? 14 : 9) * r) })
            }
            let plate = framed([(-8.4, 3), (-5, 8), (0, 9.4), (5, 8), (8.4, 3), (6.4, -5), (0, -9), (-6.4, -5)], rim: 0.8); plate.position = SCNVector3(0, -58, 15); plate.eulerAngles = SCNVector3(0.12, -CGFloat(s) * 0.3, 0); n.addChildNode(plate)
            let k = bone(1.12, cross: true); k.position = SCNVector3(0, -57.5, 17.6); k.eulerAngles.y = -CGFloat(s) * 0.3; n.addChildNode(k)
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
    /// 1 with the arm hanging at its side, 0 when the hand is up or holds something in front.
    private static func hanging(_ hand: V) -> Float { min(1, max(0, (-hand.y - 12) / 10)) * min(1, max(0, (22 - hand.z) / 8)) }
    /// At its side the palm turns to the body.
    override func wrist(_ i: Int, _ hand: V) -> (turn: Float, droop: Float) { let k = Self.hanging(hand); return ((i == 0 ? 1 : -1) * 1.15 * k, 0.4 * k) }
    override func emblem(_ p: BuddyPen) { p.fill("M20 10Q31 14 29 22Q28 29 20 34Q12 29 11 22Q9 14 20 10Z", BuddyPen.rgb(0xF7D27A)); p.fill(BuddyPen.oval(20, 21, 4, 4), BuddyPen.rgb(0x2B4AA3)) }

    override func dye(_ turn: CGFloat) {
        let pen = { (hex: Int) in NSColor(cgColor: BuddyPen.rgb(BuddyPen.turned(hex, by: turn)))! }
        hide.diffuse.contents = pen(0x6C86CC); hand.diffuse.contents = pen(0x7A94D8); brow.diffuse.contents = pen(0x6680C6); lobe.diffuse.contents = pen(0x9276BC); shade.diffuse.contents = pen(0x4A5C96)
        // The strands are feelers, of its own skin: a little darker towards the tip.
        feeler.diffuse.contents = paint(Self.strand, 2, turn: turn) { $0.fade(CGPath(rect: Self.strand, transform: nil), $0.t(0x6C86CC), $0.t(0x5B74BA), lean: 0) }
        back.diffuse.contents = paint(form.mask, 2, turn: turn) { self.coat($0, front: false) }
        sleeve.diffuse.contents = pen(0x6C86CC)
        // The flame is of the light in its eyes, and keeps it in every colour.
        for (m, c) in zip(blaze, [(0x2FC04A, 0.86), (0x84F25A, 0.94), (0xF0FFC4, 1)]) { m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(c.0))!.withAlphaComponent(c.1) }
        blaze[3].diffuse.contents = NSColor(cgColor: BuddyPen.rgb(0x6CF060)); blaze[3].transparent.contents = paint(CGRect(x: 0, y: 0, width: 64, height: 64), 1, turn: 0) { $0.glow(32, 32, 31, BuddyPen.rgb(0x6CF060).copy(alpha: 0.45)!) }
    }

    override func lights() {
        light(.ambient, 420, NSColor(srgbRed: 1, green: 0.96, blue: 0.97, alpha: 1))
        light(.directional, 800, NSColor(srgbRed: 1, green: 0.98, blue: 0.94, alpha: 1), from: V(-0.55, 0.85, 1), shadow: true)
        light(.directional, 150, NSColor(srgbRed: 1, green: 0.85, blue: 0.95, alpha: 1), from: V(0.7, -0.6, 0.8))
        light(.directional, 420, NSColor(srgbRed: 1, green: 0.75, blue: 0.95, alpha: 1), from: V(0.8, 0.4, -0.7))   // a bright edge, for dark wallpapers
    }

    override func pose(_ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ g: CGVector, _ beat: Double) {
        super.pose(who, mood, p, g, beat); gaze = g
        for (i, s) in [CGFloat(-1), 1].enumerated() {
            // Stern by nature; a glad mood lifts the brows.
            let glad: CGFloat = mood == .happy || mood == .giggling ? 1 : 0
            brows[i].position.y = 45 + CGFloat(p.browRaise + (i == 0 ? 0 : p.browSkew)) * 0.4 + 2.5 * glad
            brows[i].eulerAngles.z = s * (0.1 - CGFloat(p.browTilt) * 0.6 - 0.42 * glad)
            let up = CGFloat(min(1, max(0, p.arms + Double(s) * p.flail) + p.bar))
            plates[i].eulerAngles.z = -s * 0.1 + s * 0.42 * up; plates[i].position.y = -1
            // The fingers close on what they hold.
            let easy = 0.42 * Double(Self.hanging(paws[i].simdPosition - form.shoulder * V(Float(s), 1, 1)))   // and a little when they hang
            fingers[i].eulerAngles.x = -1.5 * CGFloat(min(1, max(easy, p.bar, p.book * 0.8, i == 1 ? p.glass * 0.7 : 0)))
            ears[i].eulerAngles.z = s * CGFloat(-0.22 * p.rest + (mood == .worried || mood == .lonely ? -0.25 : 0))
            strands[i].eulerAngles = SCNVector3(-head.eulerAngles.x * 0.8 - 0.35 * CGFloat(min(1, p.book)), 0, -head.eulerAngles.z)   // they hang down, whichever way the head leans
        }
        specs.isHidden = p.book < 0.02; specs.opacity = CGFloat(min(1, p.book))
        tail.eulerAngles = SCNVector3Zero; torso.eulerAngles.y = 0; torso.scale = SCNVector3(1, 1, 1); head.scale = SCNVector3(1, 1, 1); fire.isHidden = true; aimed = [0, 0]
        for n in legs { n.position.y = -42 }
        move(mood, p, beat)
        for (i, s) in [CGFloat(-1), 1].enumerated() {   // the thumb folds over a fist, or it would look like a thumbs-up
            let shut = min(1, max(0, (-fingers[i].eulerAngles.x - 0.65) / 0.6))
            pointers[i].eulerAngles = SCNVector3(fingers[i].eulerAngles.x * (1 - aimed[i]), 0, -s * 0.34 * aimed[i])
            thumbs[i].eulerAngles = SCNVector3(0, -s * 0.5 * shut, -s * 1.35 * shut); thumbs[i].position.z = 1 + 3.5 * shut
        }
    }

    /// What hangs or sticks out moves a little by itself: with the act, and now and then while it stands about (Beat.idle).
    private func move(_ mood: Mood, _ p: FaceParams, _ beat: Double) {
        let t = CGFloat(beat)
        func strand(_ x: CGFloat, _ z: CGFloat) { for n in strands { n.eulerAngles.x += x; n.eulerAngles.z += z } }
        switch mood {
        case .walking: strand(0.12 * abs(CGFloat(p.stride)), 0.1 * CGFloat(p.stride)); tail.eulerAngles.y = 0.3 * CGFloat(p.stride)
        case .carried, .dozing, .dizzy: tail.eulerAngles.y = 0.25 * CGFloat(p.kick); strand(0, 0.12 * CGFloat(p.kick))
            if mood == .carried { for n in fingers { n.eulerAngles.x = -1.35 * CGFloat(min(1, p.held)) } }
        case .happy, .giggling, .talking:
            let k = mood == .happy ? sin(min(1, t / CGFloat(Beat.wave)) * .pi) : 1
            tail.eulerAngles.y = 0.32 * k * sin(t * (mood == .talking ? 2.2 : 7)); strand(0, (mood == .giggling ? 0.1 : 0.05) * k * sin(t * 6))
        case .annoyed where beat > 0: point(beat)
        case .bored, .curious:
            guard let (which, u) = Beat.act(beat) else { return }
            let k = CGFloat(u), hold = CGFloat(Self.held(u)), swell = pow(sin(k * .pi), 2)
            func fists(_ a: CGFloat) { for n in fingers { n.eulerAngles.x -= 1.05 * a } }
            switch which {
            case 1:   // a heavy breath: the chest fills, the shoulders rise, then it all sinks
                let full = k < 0.55 ? sin(k / 0.55 * .pi / 2) * min(1, k * 6) : pow(cos((k - 0.55) / 0.45 * .pi / 2), 2)
                torso.scale = SCNVector3(1 + 0.045 * full, 1 + 0.012 * full, 1 + 0.09 * full); head.scale = SCNVector3(1 / (1 + 0.045 * full), 1 / (1 + 0.012 * full), 1 / (1 + 0.09 * full))
                for (i, s) in [CGFloat(-1), 1].enumerated() { plates[i].position.y += 3.2 * full; plates[i].eulerAngles.z += s * 0.12 * full }
                head.eulerAngles.x += -0.07 * full + 0.1 * swell; fists(0.8 * full); strand(0.08 * full, 0)
            case 0: play(k, hold)
            case 2:   // on the watch: the eyes go first (manner), the shoulders follow, the fists close
                torso.eulerAngles.y = 0.1 * CGFloat(Self.watch(u)); fists(hold); tail.eulerAngles.y = 0.35 * sin(k * 2 * .pi) * hold
            case 3:   // stamps a hoof, twice
                func stamp(_ from: CGFloat) -> CGFloat { let q = (k - from) / 0.3; return q <= 0 || q >= 1 ? 0 : q < 0.7 ? pow(sin(q / 0.7 * .pi / 2), 2) : pow(1 - (q - 0.7) / 0.3, 2) }
                let up = stamp(0.12) + stamp(0.45), jolt = [CGFloat(0.42), 0.75].map { k > $0 ? exp(-(k - $0) * 16) * sin((k - $0) * 60) : 0 }.reduce(0, +)
                legs[1].eulerAngles.x = -0.42 * up; legs[1].position.y = -42 + 5 * up
                figure.eulerAngles.z = 0.035 * up; head.eulerAngles.x += 0.1 * hold + 0.05 * jolt; strand(0.22 * jolt, 0); fists(hold)
                tail.eulerAngles.y = 0.45 * hold * sin(k * 5 * .pi); for (i, s) in [CGFloat(-1), 1].enumerated() { plates[i].eulerAngles.z += s * 0.08 * jolt }
            default:   // fists on its hips, chest out, and glowers
                let h = Float(hold)
for (n, side) in [Float(-1), 1].enumerated() { bend(n, Self.mix(paws[n].simdPosition, V(side * 31, -31, 13), h), elbow: Self.mix(V(side * 0.5, -0.1, -0.85), V(side, 0.15, -0.1), h)) }
                torso.scale.z = 1 + 0.06 * hold; torso.scale.x = 1 + 0.03 * hold; head.scale = SCNVector3(1 / (1 + 0.03 * hold), 1, 1 / (1 + 0.06 * hold))
                head.eulerAngles.x += 0.13 * hold; fists(0.9 * hold); strand(-0.1 * hold, 0); tail.eulerAngles.y = 0.3 * hold * sin(k * 4 * .pi)
            }
        default: break
        }
    }

    // MARK: Standing about

    /// Up at the start of an act, down at its end, and held in between.
    private static func held(_ u: Double) -> Double { let a = min(1, max(0, min(u, 1 - u) / 0.22)); return a * a * a * (a * (6 * a - 15) + 10) }
    /// Where it looks while on the watch: over one shoulder, then the other (-1...1).
    private static func watch(_ u: Double) -> Double { let a = min(1, max(0, (u - 0.45) / 0.13)); return held(u) * (1 - 2 * a * a * (3 - 2 * a)) }
    /// What an act does to the face.
    static func manner(_ mood: Mood, _ p: FaceParams, _ gaze: [CGVector], _ beat: Double) -> (FaceParams, [CGVector]) {
        if mood == .annoyed, beat > 0 {
            // It narrows its eyes, which go from green to red and flare; at the strike they are wide.
            var p = p; let k = Bolt.rage(beat), fire = Bolt.aim(beat) * min(1, max(0, (beat - Bolt.after) / 0.12))
            p.ire = min(1, beat / 0.9) + 0.9 * k + 0.6 * fire; p.lid += 0.16 * k - 0.12 * fire; p.browTilt -= 0.14 * k
            p.mouthOpen = 1 + 5 * fire; p.mouthWidth += 3 * fire
            return (p, gaze)
        }
        guard mood == .bored || mood == .curious, let (which, u) = Beat.act(beat) else { return (p, gaze) }
        let h = held(u); var p = p
        func to(_ x: Double, _ y: Double) -> [CGVector] { gaze.map { CGVector(dx: $0.dx * (1 - h) + x * h, dy: $0.dy * (1 - h) + y * h) } }
        switch which {
        case 0: p.mouthCurve += 4 * h; p.browSkew += 2 * h; return (p, to(6, -3))   // amused by its flame
        case 2: p.lid += 0.26 * h; p.browTilt -= 0.12 * h; return (p, to(-7.5 * watch(u) / max(h, 0.01), 0))
        case 3, 4: p.lid += (which == 4 ? 0.24 : 0.12) * h; p.browTilt -= 0.16 * h; p.mouthCurve -= 1.5 * h; return (p, to(0, which == 4 ? -2 : -1))
        default: p.lid += 0.16 * pow(sin(u * .pi), 2); return (p, gaze)
        }
    }

    // MARK: Pointing

    /// How far each arm points, and where it looks: set by `pose`.
    private var aimed: [CGFloat] = [0, 0], gaze = CGVector.zero
    /// The arm that points where it looks: which one, where its hand is, how the hand is turned, and the tip of the forefinger.
    private static func aim(_ g: CGVector) -> (arm: Int, hand: V, turn: simd_quatf, tip: V) {
        let x = Float(g.dx / BuddyArt.reach.width), y = Float(g.dy / BuddyArt.reach.height), d = max(0.001, hypot(x, y)), side: Float = x < 0 ? -1 : 1
        let way = simd_normalize(V(x / d, y / d, 0.3)), out = simd_normalize(way + V(side * 0.5 * max(0, y / d), 0, 0.25))   // past its head when it points up
        let hand = V(side * 30, -6, 1) + out * 35, up = -way, z = simd_normalize(V(0, 0.35, 1) - up * simd_dot(V(0, 0.35, 1), up)), turn = simd_quatf(simd_float3x3(simd_cross(up, z), up, z))
        return (side < 0 ? 0 : 1, hand, turn, hand + turn.act(V(side * 3.4, -18, 1)))
    }
    /// On the canvas, for the lightning that starts there (BuddyBolt).
    static func fingertip(_ g: CGVector, palm: Bool = false) -> CGPoint {
        let to = aim(g), t = palm ? to.hand + to.turn.act(V(0, -5, 1)) : to.tip, a = Float(-0.14 + 0.1 * g.dx / BuddyArt.reach.width)
        return CGPoint(x: 100 + CGFloat(t.x * cos(a) + t.z * sin(a)), y: 100 - CGFloat(t.y))
    }
    /// Works itself up: hunched, fists out at its sides, chest full, and it shakes, harder and harder.
    private func seethe(_ beat: Double) {
        let k = Bolt.rage(beat), f = Float(k), c = CGFloat(k), shake = CGFloat(sin(beat * 52) * k * k)
        for (i, side) in [Float(-1), 1].enumerated() {
            bend(i, Self.mix(paws[i].simdPosition, V(side * 47, -25, 17) + V(0, Float(shake) * 1.2, 0), f), elbow: Self.mix(V(side * 0.5, -0.1, -0.85), V(side, 0.2, -0.4), f))
            plates[i].position.y += 4.5 * c + shake; plates[i].eulerAngles.z += CGFloat(side) * 0.2 * c
            fingers[i].eulerAngles.x = fingers[i].eulerAngles.x * (1 - c) - 1.35 * c; ears[i].eulerAngles.z -= CGFloat(side) * 0.22 * c
            strands[i].eulerAngles.z += 0.16 * shake * CGFloat(side)
        }
        torso.scale = SCNVector3(1 + 0.05 * c, 1, 1 + 0.08 * c); head.scale = SCNVector3(1 / (1 + 0.05 * c), 1, 1 / (1 + 0.08 * c))
        head.eulerAngles.x += 0.17 * c; head.eulerAngles.z += 0.018 * shake; figure.eulerAngles.z = 0.02 * shake
        tail.eulerAngles.y = 0.5 * c * sin(CGFloat(beat) * 11)
    }
    private func point(_ beat: Double) {
        seethe(beat)
        let k = Float(Bolt.aim(beat)), a = Self.aim(gaze), i = a.arm, side: Float = i == 0 ? -1 : 1
        bend(i, Self.mix(paws[i].simdPosition, a.hand, k), elbow: Self.mix(V(side * 0.5, -0.1, -0.85), V(side * 0.3, -1, -0.2), k))
        paws[i].simdOrientation = simd_slerp(paws[i].simdOrientation, a.turn, k)
        aimed[i] = CGFloat(k)
        for n in fingers { n.eulerAngles.x = n.eulerAngles.x * CGFloat(1 - k) - 1.35 * CGFloat(k) }
        plates[i].eulerAngles.z += CGFloat(side) * 0.3 * CGFloat(k); tail.eulerAngles.y = 0.4 * CGFloat(k) * sin(CGFloat(beat) * 9)
    }

    // MARK: The flame

    private func flame() {
        for m in blaze { m.lightingModel = .constant; m.blendMode = .alpha; m.isDoubleSided = false; m.writesToDepthBuffer = false }
        for (i, n) in tongues.enumerated() {
            // Tall outer flame, two inside it, and a small one that leaps beside them.
            let (w, h, x) = [(Float(6.8), Float(25), Float(0)), (4.9, 17.5, 0.2), (3, 10.5, 0), (3.1, 13, 4.6)][i], z = Float(min(i, 2)) * 2.4
            let line = Self.curve([V(x, -1, z), V(x - 0.7, h * 0.3, z), V(x + 1.1, h * 0.65, z), V(x + (i == 3 ? 2 : -0.8), h, z)], 18)
            n.addChildNode(Self.cord(line, blaze[i == 3 ? 1 : i], around: 14, flat: 0.7) { u in w * pow(max(0, sin(pow(min(1, u * 0.985 + 0.015), 0.6) * .pi)), 0.85) * (1 - 0.25 * u) })
            n.castsShadow = false; n.childNodes[0].castsShadow = false; n.renderingOrder = 10 + i; n.childNodes[0].renderingOrder = 10 + i; fire.addChildNode(n)
        }
        for n in sparks { let b = Self.ball(V(0, 0, 0), V(1, 1.4, 1), blaze[1], 6); b.castsShadow = false; b.renderingOrder = 14; n.addChildNode(b); fire.addChildNode(n) }
        let halo = SCNPlane(width: 50, height: 50); halo.materials = [blaze[3]]; glow.geometry = halo; glow.position = SCNVector3(0, 9, -1); glow.castsShadow = false; glow.renderingOrder = 9
        fire.addChildNode(glow); fire.isHidden = true; torso.addChildNode(fire)
    }

    /// Turns up its palm, lights a flame there, rolls it about with its fingers, and closes the hand on it.
    private func play(_ k: CGFloat, _ hold: CGFloat) {
        let t = Float(k) * Float(Beat.idleFor), h = Float(hold), lit = Float(min(1, max(0, (k - 0.16) / 0.12)) * min(1, max(0, (0.86 - k) / 0.08)))
        let roll = V(3.4 * sin(t * 2.7), 1.8 * sin(t * 5.4 + 0.6), 2.2 * cos(t * 2.7)) * h
        bend(1, Self.mix(paws[1].simdPosition, V(53, -19, 25) + roll, h), elbow: Self.mix(V(0.5, -0.1, -0.85), V(0.35, -1, -0.3), h))
        // The palm looks up, and tilts as the flame rolls.
        let y = simd_normalize(V(-0.86 + 0.12 * sin(t * 2.7), -0.24, -0.42)), up = V(0.1 * cos(t * 2.7), 1, 0.35), z = simd_normalize(up - y * simd_dot(up, y))
        paws[1].simdOrientation = simd_slerp(paws[1].simdOrientation, simd_quatf(simd_float3x3(simd_cross(y, z), y, z)), h)
        let shut = max(0, 1 - abs(Float(k) - 0.86) / 0.07)   // the hand closes, and the flame is out
        fingers[1].eulerAngles.x = fingers[1].eulerAngles.x * CGFloat(1 - h) - CGFloat(h * (0.3 + 0.24 * sin(t * 6.2)) + 1.1 * shut)
        head.eulerAngles.z -= 0.05 * hold; tail.eulerAngles.y = 0.25 * hold * sin(k * 3 * .pi)
        guard lit > 0.01 else { return }
        fire.isHidden = false
        fire.simdPosition = paws[1].simdPosition + z * 4.5 - y * 2; fire.simdScale = V(1, 1, 1) * (0.35 + 1.2 * lit)
        // It leans away from where the hand goes, and flickers.
        fire.eulerAngles = SCNVector3(0, 0, CGFloat(0.2 * cos(t * 2.7) * h))
        for (i, n) in tongues.enumerated() {
            let a = Float(i) * 1.9
            n.simdScale = V(1 + 0.08 * sin(t * 11 + a), (0.95 + 0.14 * sin(t * 13 + a) + 0.1 * sin(t * 21 + a * 2)) * (i == 3 ? 0.55 + 0.5 * abs(sin(t * 4.3)) : 1), 1)
            n.eulerAngles.z = CGFloat(0.09 * sin(t * 8.5 + a) + 0.05 * sin(t * 17 + a))
        }
        for (i, n) in sparks.enumerated() {   // each rises, sways and goes out, then the next
            let u = (t * 0.9 + Float(i) * 0.27).truncatingRemainder(dividingBy: 1)
            n.simdPosition = V(sin(u * 7 + Float(i) * 2) * 4 + Float(i - 1) * 1.6, 13 + 24 * u, 2); n.simdScale = V(1, 1, 1) * max(0.01, 1.1 * (1 - u) * min(1, u * 6))
        }
        glow.opacity = CGFloat(0.8 + 0.2 * sin(t * 12)) * CGFloat(lit)
    }
}
private extension simd_float4x4 { init(translation t: SIMD3<Float>) { self = matrix_identity_float4x4; columns.3 = SIMD4(t, 1) } }
