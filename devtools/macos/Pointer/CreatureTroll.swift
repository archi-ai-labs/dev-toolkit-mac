import simd

/// The troll warrior beside the pointer (Buddy/BuddyTroll.swift, flat and small). It follows as the cat does but has manners of its
/// own: it runs heavily, stands guard with its arms crossed, lets a green flame burn in its palm, sleeps on its feet, strikes with a
/// small red bolt where you click, hauls a heavy chain hand over hand while you scroll, and loses its temper when the hand goes round and round.
extension Creature {
    /// 0...1 for some seconds of its watch, while it plays with the flame.
    private var flame: Float { min(1, max(0, min((idle - 4.6) / 0.5, (8.4 - idle) / 0.5))) * sit * (1 - lie) }

    func trollShape() -> Shape {
        var out = Shape()
        typealias Joint = SIMD3<Float>   // f, s, z, as in Creature.swift
        func mix(_ a: Joint, _ b: Joint, _ t: Float) -> Joint { a + (b - a) * t }
        func smooth(_ t: Float) -> Float { let u = min(max(t, 0), 1); return u * u * (3 - 2 * u) }
        let hurry = min(max(length - 1, 0) / 0.5, 1), step = self.step, rage = max(dizzy, call), pound = roll, flame = smooth(self.flame)
        let guards = max(sit, max(lie, wait)) * (1 - flame) * (1 - rage) * (1 - pound) * (1 - pat) * (1 - carry)
        let shake = sin(time * 47) * 0.5 * rage, breath = sin(time * 1.7) * 0.3 * (1 - lie) + belly * 1.2, bob = abs(sin(phase)) * 1.7 * step
        let chestFrame = Frame(chest), hipsFrame = Frame(hips), look = head + glance * cos(head) + sin(time * 0.75) * 0.55 * sit * (1 - lie) * (1 - flame), headFrame = Frame(look)
        func ground(_ frame: Frame, _ j: Joint) -> SIMD2<Float> { frame.f * j.x + frame.s * j.y }
        func picture(_ g: SIMD2<Float>, _ z: Float) -> SIMD2<Float> { let q = Self.seen(g, z); return SIMD2(q.x + shake, q.y) }
        func at(_ frame: Frame, _ j: Joint) -> SIMD2<Float> { picture(ground(frame, j), j.z) }

        let line: Float = 0.9, skin = 0x6F8AD2, light = 0x92ABEA, dim = 0x5670B8, leather = 0x74493A, gold = 0xE2A93F, hoof = 0x55464E, ink = 0x232B52, claw = 0x2A2E48
        // Leans into its run, and back when it hauls something.
        let lean = 5.5 * hurry + 1.6 * step - 2.5 * carry + 1.5 * guards * lie, low = 1.2 * guards + 1.5 * hurry - bob
        let pelvis: Joint = [0, 0, 13.4 - low], breast: Joint = [lean * 0.6, 0, 21 - low + breath], skull: Joint = [lean + 1.2, 0, 33.4 - low * 1.2 + breath * 0.8 - 2.2 * lie - 2 * hurry]

        // MARK: Limbs, each with how near it is
        var before: [(Float, [Piece])] = [], after: [(Float, [Piece])] = [], last: [Piece] = []
        // A chain hangs beside it, on the pointer's side; it moves as the page does.
        let chainSide = -side, haul = spin * side, chainAt: Joint = [9, chainSide * 12.5, 20]
        for s: Float in [-1, 1] {
            // The hind legs of a horse: knee forward, hock back.
            let ph = phase + (s > 0 ? 0 : .pi), swing = (5.5 + 6.5 * hurry) * step, tap = s > 0 ? max(0, sin(time * 5)) * 2.6 * wait * (1 - step) + (doing != .roll && spin == 0 ? 5 * sin(.pi * roll) : 0) : 0
            let x = cos(ph) * swing + (s > 0 ? -0.8 : 0.8) * (1 - step), up = max(0, -sin(ph)) * (4 + 3.5 * hurry) * step + tap
            let hip = ground(hipsFrame, [0, s * 4, 0]), foot = ground(hipsFrame, [x, s * lerp(7.6, 5.8, hurry), 0]), hz = pelvis.z - 1.2
            let knee = hip * 0.55 + foot * 0.45 + hipsFrame.f * 3.4, kz = lerp(hz, up, 0.36), hock = hip * 0.2 + foot * 0.8 - hipsFrame.f * 2.8, oz = lerp(hz, up + 2.4, 0.74)
            let a = picture(hip, hz), b = picture(knee, kz), c = picture(hock, oz), d = picture(foot, up + 2.7), toe = picture(foot + hipsFrame.f * 2.2, up + 1.9)
            before.append((foot.y - 40, [Piece([a, b], 4, to: 3.1, skin, line: line, part: s > 0 ? 1 : 2), Piece([b, c], 2.9, to: 2.1, skin, line: line, part: s > 0 ? 5 : 6),
                                         Piece([c, d], 2.3, to: 2.6, leather, line: line, part: s > 0 ? 7 : 8), Piece([d, toe], 2.7, to: 2.5, hoof, line: line, part: s > 0 ? 3 : 4)]))

            // Arms.
            let shoulder = ground(chestFrame, [breast.x, s * 9.6, 0]), sz = breast.z + 1.2
            var palm: Joint = [breast.x + 1.5 - cos(ph) * 8.5 * step, s * (13.6 + 0.4 * hurry), 10.4 - low + 5 * step]
            var out_: Joint = [-1.5, s * 2.6, 0.4]   // where the elbow goes from halfway
            palm = mix(palm, [breast.x + 8.4, -s * 4.2, breast.z - 3.6 + s * 1.3], guards); out_ = mix(out_, [1.5, s * 7.4, -2.6], guards)
            palm = mix(palm, s > 0 ? [breast.x + 8, s * 11, breast.z - 3.6] : [breast.x + 2.5, s * 8, pelvis.z + 0.8], flame); out_ = mix(out_, s > 0 ? [-1, s * 2, -3] : [-1.5, s * 5.5, 0], flame)
            // Hand over hand: one goes with the chain, the other lets go and reaches for the next grip.
            let turn = haul + (s > 0 ? 0 : .pi), free = max(0, -sin(turn))
            palm = mix(palm, [chainAt.x - 2 * free, chainAt.y - chainSide * 3.5 * free, chainAt.z + 8.5 * cos(turn)], pound); out_ = mix(out_, [-1, s * 1.5, -1.5], pound)
            palm = mix(palm, [breast.x + 4, s * 14.8, breast.z - 5 + 3 * call], rage)
            var hold = ground(chestFrame, palm), pz = palm.z
            let holds = max(carry, pat * min(max(0.5 + s * chestFrame.s.y * 2 + s * simd_dot(hand, chestFrame.s) * 0.06, 0), 1)) * (1 - pound)
            if holds > 0.001 {
                let d = hand + chestFrame.s * s * 3 * carry - shoulder, m = max(simd_length(d), 0.01)
                hold += (shoulder + d * min(1, lerp(17, 15, carry) / m) - hold) * holds; pz += (lerp(14, 6, carry) - pz) * holds; out_ *= 1 - 0.7 * holds
            }
            let middle = (shoulder + hold) / 2 + ground(chestFrame, [out_.x, out_.y, 0]), mz = (sz + pz) / 2 + out_.z
            let p = picture(shoulder, sz), q = picture(middle, mz), r = picture(hold, pz), wrist = q + (r - q) * 0.25, cuff = q + (r - q) * 0.72
            var arm = [Piece([p, q], 2.9, to: 2.5, skin, line: line, part: s > 0 ? 9 : 10), Piece([wrist, cuff], 2.8, to: 3, leather, line: line, part: s > 0 ? 12 : 13), Piece([cuff, cuff], 1.2, gold),
                       Piece([r, r], 3.1, skin, line: line, part: s > 0 ? 14 : 15)]
            let out2 = simd_distance(r, q) > 0.1 ? simd_normalize(r - q) : SIMD2(0, 1), side = SIMD2(-out2.y, out2.x)
            for k: Float in [-1, 0, 1] { arm.append(Piece([r + out2 * 2.5 + side * k * 1.7, r + out2 * 3.2 + side * k * 1.8], 0.75, to: 0.4, claw)) }
            if flame > 0.05, s > 0 {   // a green flame that flickers over its palm
                for (n, (hex, wide)) in [(0x3FCB3A, 3.5), (0x9DFF6E, 2.3), (0xF0FFD8, 1.1)].enumerated() as EnumeratedSequence<[(Int, Float)]> {
                    let tall = (12 - Float(n) * 3) * (0.85 + 0.15 * sin(time * 13)) * flame, sway = sin(time * 8 - Float(n)) * 1.3
                    let foot = r + SIMD2(0, -3.4), bend = foot + SIMD2(sway * 0.5, -tall * 0.45), tip = foot + SIMD2(sway * 1.4, -tall)
                    arm += [Piece([foot, bend], wide * flame, to: wide * 0.8 * flame, hex, line: n == 0 ? 0.05 : 0, part: 41), Piece([bend, tip], wide * 0.8 * flame, to: 0.3, hex, line: n == 0 ? 0.05 : 0, part: 42)]
                }
            }
            // The armour on its shoulder, with three thorns.
            let plate = ground(chestFrame, [breast.x - 0.3, s * 10.4, 0]), lz = sz + 1.8, mid = picture(plate, lz)
            var armour: [Piece] = []
            for (f, o, u) in [(0, 6.2, 1.2), (-1, 4.4, 4.6), (1.5, 1.4, 6)] as [(Float, Float, Float)] { armour.append(Piece([mid, picture(plate + ground(chestFrame, [f, s * o, 0]), lz + u)], 1.9, to: 0.4, gold, line: line)) }
            armour += [Piece([mid, mid], 4.3, leather, line: line, part: s > 0 ? 16 : 17), Piece([mid, mid], 3, gold), Piece([mid, mid], 1.9, 0xB57A2A), Piece([mid + SIMD2(0.3, -0.2), mid + SIMD2(0.3, -0.2)], 1, gold)]
            // Pointed at the pointer: a small red bolt for the click.
            if pat > 0.35, holds > 0.45, !carries, clicks > 0 {
                var to = Self.foot + (was.at - body); to = simd_clamp(to, SIMD2(repeating: 12), SIMD2(repeating: Float(Self.side) - 12))
                let from = r + out2 * 3, way = to - from, over = SIMD2(-way.y, way.x) * 0.13, n = floor(time * 16)
                let bolt = [from] + (1...3).map { i in from + way * Float(i) / 4 + over * (i % 2 == 0 ? 1 : -1) * (0.7 + 0.5 * sin(n * 5 + Float(i) * 2)) } + [to]
                for (r, hex) in [(2.1, 0xF50A1A), (0.9, 0xFFE9E2)] as [(Float, Int)] { for (a, b) in zip(bolt, bolt.dropFirst()) { last.append(Piece([a, b], r * pat, hex, line: r > 1 ? 0.05 : 0, part: 43)) } }
                last.append(Piece([to, to], 3.6 * pat, 0xFF4A4A, line: 0.05, part: 43)); last.append(Piece([to, to], 1.9 * pat, 0xFFFFFF))
            }
            if pound > 0.5 { last += arm; before.append((shoulder.y - 1, armour)); continue }
            let near = hold.y + shoulder.y * 0.6
            if near > -1 || guards > 0.5 && chestFrame.f.y > 0 { after.append((near + guards * s, arm + (near > 60 ? [] : armour))) } else { before.append((near, armour.isEmpty ? arm : arm + armour)) }
        }

        // The tail hangs low and heavy; it does not wag.
        var tailPieces: [Piece] = [], g = ground(hipsFrame, [-4, 0, 0]), z = pelvis.z - 0.5, r: Float = 2.7
        for i in 0..<5 {
            let t = Float(i) / 4, way = Frame(tail[i] + .pi + sin(time * 0.9 - t * 1.8) * 0.16 * (1 + t) + 0.5 * guards), rise = lerp(-0.75, 0.55, t) + blown[i] * 0.55 * (1 - 0.5 * t) + sin(phase - t * 2) * 0.16 * step
            let q = g + way.f * cos(rise) * 4, qz = max(2.4, z + sin(rise) * 4), rr = 2.7 - 1.7 * t * 0.9
            tailPieces.append(Piece([picture(g, z), picture(q, qz)], r, to: rr, skin, line: line, part: Float(20 + i)))
            if i == 2 || i == 3 { let m = picture((g + q) / 2, (z + qz) / 2); tailPieces.append(Piece([m, m], (r + rr) / 2 + 0.2, gold)) }
            g = q; z = qz; r = rr
        }
        let tailInFront = hipsFrame.f.y < -0.25
        if !tailInFront { before.append((-60, tailPieces)) }
        for (_, p) in before.sorted(by: { $0.0 < $1.0 }) { out.pieces += p }

        // MARK: Body
        let trunk = [-1, 1].flatMap { (s: Float) in [at(chestFrame, [breast.x, s * 5.4, breast.z + 0.6]), at(chestFrame, [breast.x * 0.5, s * 3.6, pelvis.z + 2.4]), at(hipsFrame, [0, s * 2.8, pelvis.z])] }
        out.pieces.append(Piece(Self.outline(trunk), 4.3, skin, line: line, part: 11))
        let front = min(max((chestFrame.f.y - 0.05) / 0.25, 0), 1), back = min(max((-chestFrame.f.y - 0.05) / 0.25, 0), 1)
        if front > 0 {
            for s: Float in [-1, 1] { let a = at(chestFrame, [breast.x + 5, s * 0.8, breast.z - 1.4]), b = at(chestFrame, [breast.x + 3.6, s * 5, breast.z - 0.7]); out.pieces.append(Piece([a, b], 0.5, dim, alpha: front)) }
            out.pieces.append(Piece([at(chestFrame, [breast.x + 5, 0, breast.z - 2]), at(chestFrame, [4.5, 0, pelvis.z + 3])], 0.45, dim, alpha: front))
        }
        for (seen, f) in [(front, 5.2), (back, -5.2)] as [(Float, Float)] where seen > 0 {
            let flap = blown[2] * 2.5 + sin(phase) * step
            out.pieces.append(Piece([at(hipsFrame, [f, -3.4, pelvis.z - 1]), at(hipsFrame, [f, 3.4, pelvis.z - 1]), at(hipsFrame, [f - flap, 2, pelvis.z - 6.5]), at(hipsFrame, [f - flap, 0, pelvis.z - 8.4]), at(hipsFrame, [f - flap, -2, pelvis.z - 6.5])], 0.6, leather, alpha: seen, line: seen > 0.9 ? line : 0, part: f > 0 ? 19 : 25))
        }
        out.pieces.append(Piece([at(hipsFrame, [1, -5, pelvis.z + 0.4]), at(hipsFrame, [1, 5, pelvis.z + 0.4])], 2.3, leather, line: line, part: 18))
        if front > 0 {   // a small gold skull on the belt
            let c = at(hipsFrame, [6, 0, pelvis.z]), w = hipsFrame.s * SIMD2(1, 0.6)
            out.pieces += [Piece([c, c + SIMD2(0, 1.7)], 2.6, to: 1.5, gold, alpha: front, line: front > 0.9 ? 0.6 : 0, part: 26)] + [-1, 1].map { (s: Float) in Piece([c + w * s * 1.1, c + w * s * 1.1], 0.75, ink, alpha: front) }
        }
        for (_, p) in after.sorted(by: { $0.0 < $1.0 }) { out.pieces += p }
        if tailInFront { out.pieces += tailPieces }

        // MARK: Head
        let R: Float = 9.8, nod = -0.3 + 0.55 * lie + 0.16 * rage + 0.12 * hurry - 0.1 * pound, middle = ground(chestFrame, [skull.x - 1, 0, 0]) + headFrame.f
        func inHead(_ j: Joint) -> SIMD2<Float> { let f = j.x * cos(nod) + j.z * sin(nod), u = j.z * cos(nod) - j.x * sin(nod); return picture(middle + headFrame.f * f + headFrame.s * j.y, skull.z + u) }
        /// A place on its face: how far aside, how high (radians), and how much of it is turned to the viewer.
        func face(_ a: Float, _ e: Float, _ r: Float = 1) -> SIMD2<Float> { inHead([cos(e) * cos(a) * R * r, cos(e) * sin(a) * R * r, sin(e) * R * r]) }
        func facing(_ a: Float, _ e: Float) -> Float { let w = headFrame.f * cos(a) + headFrame.s * sin(a); return 0.86 * w.y * cos(e - nod) + 0.5 * sin(e - nod) }
        func ear(_ s: Float) -> [Piece] {
            let back = 3.5 * hurry + 2.5 * rage, root = inHead([-0.5, s * 7.6, 0.4]), top = inHead([-0.8, s * 8, 4]), tip = inHead([-3 - back, s * 17.5, 7.6 - back * 0.8 - 2.5 * lie]), under = inHead([-0.6, s * 7.4, -2.6])
            return [Piece(Self.outline([root, top, tip, under]), 0.9, skin, line: line, part: s > 0 ? 30 : 31), Piece(Self.outline([root + (tip - root) * 0.12, top + (tip - top) * 0.25, root + (tip - root) * 0.72]), 0.3, 0xA873B8, alpha: headFrame.f.y > 0 ? 1 : 0)]
        }
        let far: Float = headFrame.s.y > 0 ? -1 : 1
        out.pieces += ear(far); if headFrame.f.y <= -0.25 { out.pieces += ear(-far) }
        out.pieces.append(Piece([inHead([-0.6, -1.4, 0.6]), inHead([-0.6, 1.4, 0.6])], R, skin, line: line, part: 32))
        out.pieces.append(Piece([inHead([2.6, -1.2, -4.2]), inHead([2.6, 1.2, -4.2])], 6.6, skin, part: 33))
        // The crest: flat planes that rise to an edge.
        let peak: Joint = [0, 0, 16], fronts: [Joint] = [[4.6, -3.6, 13], [4.6, 3.6, 13]], brow: [Joint] = [[7.6, -3.6, 7.2], [7.6, 3.6, 7.2]], sides: [Joint] = [[0.5, -9.6, 4.6], [0.5, 9.6, 4.6]], rear: [Joint] = [[-9, -4.4, 3], [-9, 4.4, 3]], high: [Joint] = [[-6, -3.4, 12.5], [-6, 3.4, 12.5]]
        out.pieces.append(Piece(Self.outline(([peak] + fronts + brow + sides + rear + high).map(inHead)), 0.8, skin, line: line, part: 34))
        out.pieces.append(Piece([inHead([-0.6, -1.4, 0.6]), inHead([-0.6, 1.4, 0.6])], R, skin))   // the crest grows out of the head: no line between them
        for (plane, hex) in [([fronts[0], fronts[1], brow[1], brow[0]], light), ([peak, fronts[1], fronts[0]], 0xA9BEF2), ([fronts[1], sides[1], brow[1]], dim), ([brow[0], sides[0], fronts[0]], 0x7F99DE), ([peak, high[1], sides[1], fronts[1]], 0x6580C8), ([fronts[0], sides[0], high[0], peak], light),
                             ([high[0], rear[0], rear[1], high[1]], dim), ([high[0], high[1], peak], light), ([high[1], rear[1], sides[1]], dim), ([sides[0], rear[0], high[0]], 0x7F99DE)] as [([Joint], Int)] {
            let p = plane.map(inHead), n = simd_cross(p[1] - p[0], p[2] - p[0]).z
            if n > 0 { out.pieces.append(Piece(p, 0.15, hex, alpha: min(1, n / 6))) }
        }
        if headFrame.f.y > -0.25 { out.pieces += ear(-far) }

        func stroke(_ a: (Float, Float), _ b: (Float, Float), _ r: Float, to r2: Float? = nil, _ hex: Int, _ alpha: Float = 1) {
            let seen = min(facing(a.0, a.1), facing(b.0, b.1)), k = min(max(seen / 0.18, 0), 1); guard k > 0 else { return }
            let w = max(min(seen * 1.25, 1), 0.5); out.pieces.append(Piece([face(a.0, a.1), face(b.0, b.1)], r * w, to: (r2 ?? r) * w, hex, alpha: alpha * k))
        }
        let cross = min(1, max(rage, pat)), shut = max(lie, time.truncatingRemainder(dividingBy: 5.7) < 0.12 ? 1 : 0), eye = 2.6 * (1 - 0.8 * shut) + 0.3 * cross
        for s: Float in [-1, 1] {
            let glow = cross > 0.4 ? 0xFF2A2A : 0x7BEB45, heart = cross > 0.4 ? 0xFFD0B8 : 0xE4FFB8
            stroke((s * 0.3, -0.1), (s * 0.7, 0.02), eye + 0.9, ink); stroke((s * 0.3, -0.1), (s * 0.7, 0.02), eye, to: eye * 0.8, glow)
            if shut < 0.5 { stroke((s * 0.42, -0.07), (s * 0.55, -0.03), eye * 0.45, heart) }
            stroke((s * 0.1, 0.1 - 0.06 * cross), (s * 0.98, 0.38), 2.1, to: 1.4, ink); stroke((s * 0.1, 0.13 - 0.06 * cross), (s * 0.98, 0.41), 1.5, to: 0.9, light)
        }
        stroke((0, 0.02), (0, -0.3), 1.2, to: 1.9, light)
        let open = max(call, dizzy * 0.35)
        if open > 0.05 { stroke((-0.16, -0.62), (0.16, -0.62), 1 + 2.4 * open, ink); stroke((-0.08, -0.74), (0.08, -0.74), 1.3 * open, 0xE0566E) }
        else if pound > 0.5 { stroke((-0.22, -0.6), (0.22, -0.6), 1.5, ink); stroke((-0.2, -0.6), (0.2, -0.6), 0.8, 0xFFF6E4) }   // grits its teeth
        else { stroke((-0.3, -0.66), (0, -0.55), 0.65, ink); stroke((0, -0.55), (0.3, -0.66), 0.65, ink) }
        // Two feelers at its chin, of its own skin, each with a gold ring.
        for s: Float in [-1, 1] where facing(s * 0.75, -0.6) > -0.25 {
            let sway = sin(time * 1.3 + s) * 0.5 + sin(phase) * step, drag = blown[2] * 5
            let a = inHead([5.4, s * 6, -7]), b = inHead([5.6 - drag * 0.5, s * 6.9 + sway * 0.4, -11]), c = inHead([4.6 - drag, s * 6.3 + sway, -15 + drag * 0.5])
            out.pieces += [Piece([b, c], 1.3, to: 0.5, skin, line: 0.7, part: s > 0 ? 35 : 36), Piece([a, b], 1.7, to: 1.3, skin, line: 0.7, part: s > 0 ? 37 : 38), Piece([b, b], 1.35, gold)]
        }
        if pound > 0.02 {
            let half = floor(haul / .pi), run = 8.5 * (1 - cos(haul - half * .pi)) + 17 * half, gap: Float = 5.2, from = -run - floor(-run / gap) * gap
            var links: [Piece] = []
            for i in 0..<10 {
                let z = 1 + from + Float(i) * gap, faint = min(1, min((z - 0.5) / 5, (52 - z) / 7)) * smooth(pound * 1.4); guard faint > 0.02 else { continue }
                let sway = sin(haul * 2 + z * 0.12) * 0.7, c = at(chestFrame, [chainAt.x, chainAt.y + sway, z]), flat = (i + Int(floor(-run / gap))) % 2 != 0
                let a = c + SIMD2(0, -1.7), b = c + SIMD2(0, 1.7)
                if flat { links.append(Piece([a - SIMD2(0, 0.8), b + SIMD2(0, 0.8)], 1 * faint, 0x8F98AB, line: 0.8 * faint, part: 44)) }
                else { links += [Piece([a, b], 2.5 * faint, 0xB9C1D0, line: 0.8 * faint, part: 44), Piece([a, b], 0.9 * faint, ink)] }
            }
            out.pieces += links
        }
        out.pieces += last
        out.top = inHead([0, 0, 15])
        return out
    }
}
