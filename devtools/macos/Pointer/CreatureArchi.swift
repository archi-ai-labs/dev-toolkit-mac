import simd

/// Archi beside the pointer (Buddy/BuddyArchi.swift, flat and small). It follows as the cat does but has manners of its
/// own: it runs heavily, stands guard with its arms crossed, lets a green flame burn in its palm, sleeps on a throne that rises under it, strikes with a
/// small red bolt where you click, sweats at a heavy chain while you scroll, orders a little golem to push the sliders you drag (CreatureGolem.swift), and when the hand goes round and round it roars and strikes
/// the pointer with lightning.
extension Creature {
    /// 0...1 for some seconds of its watch, while it plays with the flame.
    private var flame: Float { min(1, max(0, min((idle - 4.6) / 0.5, (8.4 - idle) / 0.5))) * sit * (1 - lie) }

    func archiShape() -> Shape {
        var out = Shape()
        typealias Joint = SIMD3<Float>   // f, s, z, as in Creature.swift
        func mix(_ a: Joint, _ b: Joint, _ t: Float) -> Joint { a + (b - a) * t }
        func smooth(_ t: Float) -> Float { let u = min(max(t, 0), 1); return u * u * (3 - 2 * u) }
        let hurry = min(max(length - 1, 0) / 0.5, 1), step = self.step, rage = max(dizzy, call), pound = roll, orders = smooth(self.orders), flame = smooth(self.flame)
        let seat = smooth(lie), strike = reeling > 0 ? smooth(min((Self.strikeAt + 0.3 - reeling) / 0.25, reeling / 0.35)) : 0
        // With its back to the viewer a hand before its chest cannot be seen: it points past its body instead, or the bolt would leave its back.
        let unseen = smooth((-sin(chest) - 0.1) / 0.3) * pat * (1 - carry) * (1 - roll)
        // The chain moves in heaves: slow while a hand takes hold, quick in the middle of the pull.
        let chainSide = -side, turned = spin * side, haul = turned - 0.35 * sin(2 * turned), heave = abs(sin(haul)) * pound
        let guards = max(sit, wait) * (1 - lie) * (1 - flame) * (1 - rage) * (1 - pound) * (1 - orders) * (1 - pat) * (1 - carry)
        let shake = sin(time * 47) * 0.5 * rage, breath = sin(time * 1.7) * 0.3 * (1 - lie) + belly * 1.2, bob = abs(sin(phase)) * 1.7 * step
        let square = Frame(chest), chestFrame = Frame(chest + 0.85 * chainSide * pound) /* turns its chest to the chain, so that both arms reach it */, hipsFrame = Frame(hips), look = head + glance * cos(head) + sin(time * 0.75) * 0.55 * sit * (1 - lie) * (1 - flame), headFrame = Frame(look)
        func ground(_ frame: Frame, _ j: Joint) -> SIMD2<Float> { frame.f * j.x + frame.s * j.y }
        func picture(_ g: SIMD2<Float>, _ z: Float) -> SIMD2<Float> { let q = Self.seen(g, z); return SIMD2(q.x + shake, q.y) }
        func at(_ frame: Frame, _ j: Joint) -> SIMD2<Float> { picture(ground(frame, j), j.z) }

        let line: Float = 0.9, skin = 0x6F8AD2, light = 0x92ABEA, dim = 0x5670B8, leather = 0x74493A, gold = 0xE2A93F, hoof = 0x55464E, ink = 0x232B52, claw = 0x2A2E48
        // Leans into its run, and back when it hauls something.
        let lean = 5.5 * hurry + 1.6 * step - 2.5 * carry * (1 - orders) - 2.4 * seat, low = 1.2 * guards + 1.5 * hurry - bob + 2 * seat + (2 + 2.6 * heave) * pound
        let off = -chainSide * (1 + 3.6 * heave) * pound   // throws its weight away from the chain
        let thrown = square.s * off, away = SIMD2(simd_dot(thrown, chestFrame.f), simd_dot(thrown, chestFrame.s))
        let pelvis: Joint = [0, off * 0.5, 13.4 - low], breast: Joint = [lean * 0.6 + away.x, away.y, 21 - low + breath], skull: Joint = [lean + 1.2 + away.x * 1.4, away.y * 1.4 + 1.6 * seat, 33.4 - low * 1.2 + breath * 0.8 - 2.2 * lie - 2 * hurry]

        // MARK: Limbs, each with how near it is
        var before: [(Float, [Piece])] = [], after: [(Float, [Piece])] = [], last: [Piece] = []
        // A chain hangs beside it, on the pointer's side; it moves as the page does.
        let chainAt: Joint = [10.5, chainSide * 9.6, 17]
        for s: Float in [-1, 1] {
            // The hind legs of a horse: knee forward, hock back.
            let ph = phase + (s > 0 ? 0 : .pi), swing = (5.5 + 6.5 * hurry) * step, tap = s > 0 ? max(0, sin(time * 5)) * 2.6 * wait * (1 - step) + (doing != .roll && spin == 0 ? 5 * sin(.pi * roll) : 0) : 0
            let x = cos(ph) * swing + (s > 0 ? -0.8 : 0.8) * (1 - step), up = max(0, -sin(ph)) * (4 + 3.5 * hurry) * step + tap
            let hip = ground(hipsFrame, [0, pelvis.y + s * 4, 0]), foot = ground(hipsFrame, [lerp(x, 9.5, seat), s * (lerp(7.6, 5.8, hurry) + 2.6 * pound), 0]), hz = pelvis.z - 1.2
            let knee = hip * 0.55 + foot * 0.45 + hipsFrame.f * 3.4, kz = lerp(hz, up, 0.36) + 3 * seat, hock = hip * 0.2 + foot * 0.8 - hipsFrame.f * (2.8 - 3.6 * seat), oz = lerp(hz, up + 2.4, 0.74)
            let a = picture(hip, hz), b = picture(knee, kz), c = picture(hock, oz), d = picture(foot, up + 2.7), toe = picture(foot + hipsFrame.f * 2.2, up + 1.9)
            before.append((foot.y - 40, [Piece([a, b], 4, to: 3.1, skin, line: line, part: s > 0 ? 1 : 2), Piece([b, c], 2.9, to: 2.1, skin, line: line, part: s > 0 ? 5 : 6),
                                         Piece([c, d], 2.3, to: 2.6, leather, line: line, part: s > 0 ? 7 : 8), Piece([d, toe], 2.7, to: 2.5, hoof, line: line, part: s > 0 ? 3 : 4)]))

            // Arms.
            let shoulder = ground(chestFrame, [breast.x, breast.y + s * 9.6, 0]), sz = breast.z + 1.2
            var palm: Joint = [breast.x + 1.5 - cos(ph) * 8.5 * step, s * (13.6 + 0.4 * hurry), 10.4 - low + 5 * step]
            var out_: Joint = [-1.5, s * 2.6, 0.4]   // where the elbow goes from halfway
            palm = mix(palm, [breast.x + 8.4, -s * 4.2, breast.z - 3.6 + s * 1.3], guards); out_ = mix(out_, [1.5, s * 7.4, -2.6], guards)
            palm = mix(palm, s > 0 ? [breast.x + 8, s * 11, breast.z - 3.6] : [breast.x + 2.5, s * 8, pelvis.z + 0.8], flame); out_ = mix(out_, s > 0 ? [-1, s * 2, -3] : [-1.5, s * 5.5, 0], flame)
            // Hand over hand: one goes with the chain, the other lets go and reaches for the next grip.
            let turn = haul + (s > 0 ? 0 : .pi), free = max(0, -sin(turn))
            let link = ground(square, [chainAt.x - 2 * free, chainAt.y - chainSide * 3 * free, 0])
            palm = mix(palm, [simd_dot(link, chestFrame.f), simd_dot(link, chestFrame.s), chainAt.z + 6.5 * cos(turn)], pound)
            // Sends the golem to work: one arm stretched out to it with fire in the palm, the other fist on its hip.
            let sends = s == -ordersWay
            palm = mix(palm, sends ? [breast.x + 5, s * 19, breast.z + 2 + 1.4 * sin(time * 7)] : [breast.x + 2, s * 9.5, pelvis.z + 1.4], orders); out_ = mix(out_, sends ? [0, s * 0.5, -1.4] : [-1.5, s * 6, 0.4], orders)
            palm = mix(palm, [breast.x + 4, s * 14.8, breast.z - 5 + 3 * call], rage)
            // On its throne: one fist under its chin, the other hand on the arm of the seat.
            palm = mix(palm, s > 0 ? [skull.x + 7, 8, skull.z - 9.6] : [7.5, -13.4, 16], seat)
            var hold = ground(chestFrame, palm), pz = palm.z
            let taps = max(carry, pat * min(max(0.5 + s * chestFrame.s.y * 2 + s * simd_dot(hand, chestFrame.s) * 0.06, 0), 1)) * (1 - pound) * (1 - orders), mark = Self.foot + (was.at - body) - picture(shoulder, sz)
            // One arm, held a little away from the body when the pointer is right above or below.
            var aims = mark / max(simd_length(mark), 1); aims = simd_normalize(aims + SIMD2(arm * 1.2 * (1 - abs(aims.x)), 0))
            let points = max(strike, unseen) * min(max(0.5 + s * chestFrame.s.x * arm * 3, 0), 1)
            let holds = taps * (1 - points)
            if holds > 0.001 {
                let d = hand + chestFrame.s * s * 3 * carry - shoulder, m = max(simd_length(d), 0.01)
                hold += (shoulder + d * min(1, lerp(17, 15, carry) / m) - hold) * holds; pz += (lerp(14, 6, carry) - pz) * holds; out_ *= 1 - 0.7 * holds
            }
            // Points straight at the pointer, before its body, whichever way that is.
            hold += (shoulder + SIMD2(aims.x * 16, 7) - hold) * points; pz += (sz - aims.y * 16 - pz) * points
            var elbow = SIMD3<Float>.zero
            if pound > 0 {   // Arms of flesh and bone: neither half gets longer, so the elbow bends out and down.
                let from = SIMD3(shoulder.x, shoulder.y, sz); var d = SIMD3(hold.x, hold.y, pz) - from; let long = simd_length(d), half: Float = 8.8
                if long > 2 * half { d *= lerp(1, 2 * half / long, pound); hold = shoulder + SIMD2(d.x, d.y); pz = sz + d.z }
                let way = simd_normalize(d), wide = chestFrame.s * s * 0.7, out3 = SIMD3(wide.x, wide.y, -0.8), over = simd_normalize(out3 - way * simd_dot(out3, way))
                elbow = from + d / 2 + over * max(half * half - simd_length_squared(d) / 4, 0).squareRoot()
            }
            var middle = simd_mix((shoulder + hold) / 2 + ground(chestFrame, [out_.x, out_.y, 0]), ground(chestFrame, [s > 0 ? 4 : 0.5, s * 13.4, 0]), SIMD2(repeating: seat)); var mz = lerp((sz + pz) / 2 + out_.z, 15.6, seat)
            middle += (SIMD2(elbow.x, elbow.y) - middle) * pound; mz += (elbow.z - mz) * pound
            let p = picture(shoulder, sz), q = picture(middle, mz), r = picture(hold, pz), wrist = q + (r - q) * 0.25, cuff = q + (r - q) * 0.72
            var arm = [Piece([p, q], 2.9, to: 2.5, skin, line: line, part: s > 0 ? 9 : 10), Piece([wrist, cuff], 2.8, to: 3, leather, line: line, part: s > 0 ? 12 : 13), Piece([cuff, cuff], 1.2, gold),
                       Piece([r, r], 3.1, skin, line: line, part: s > 0 ? 14 : 15)]
            let out2 = simd_distance(r, q) > 0.1 ? simd_normalize(r - q) : SIMD2(0, 1), side = SIMD2(-out2.y, out2.x)
            for k: Float in [-1, 0, 1] { arm.append(Piece([r + out2 * 2.5 + side * k * 1.7, r + out2 * 3.2 + side * k * 1.8], 0.75, to: 0.4, claw)) }
            let burns = max(s > 0 ? flame : 0, sends ? orders * 0.7 : 0)
            if burns > 0.05 {   // a green flame that flickers over its palm
                for (n, (hex, wide)) in [(0x3FCB3A, 3.5), (0x9DFF6E, 2.3), (0xF0FFD8, 1.1)].enumerated() as EnumeratedSequence<[(Int, Float)]> {
                    let tall = (12 - Float(n) * 3) * (0.85 + 0.15 * sin(time * 13)) * burns, sway = sin(time * 8 - Float(n)) * 1.3
                    let foot = r + SIMD2(0, -3.4), bend = foot + SIMD2(sway * 0.5, -tall * 0.45), tip = foot + SIMD2(sway * 1.4, -tall)
                    arm += [Piece([foot, bend], wide * burns, to: wide * 0.8 * burns, hex, line: n == 0 ? 0.05 : 0, part: 41), Piece([bend, tip], wide * 0.8 * burns, to: 0.3, hex, line: n == 0 ? 0.05 : 0, part: 42)]
                }
            }
            // The armour on its shoulder, with three thorns.
            let plate = ground(chestFrame, [breast.x - 0.3, breast.y + s * 10.4, 0]), lz = sz + 1.8, mid = picture(plate, lz)
            var armour: [Piece] = []
            for (f, o, u) in [(0, 6.2, 1.2), (-1, 4.4, 4.6), (1.5, 1.4, 6)] as [(Float, Float, Float)] { armour.append(Piece([mid, picture(plate + ground(chestFrame, [f, s * o, 0]), lz + u)], 1.9, to: 0.4, gold, line: line)) }
            armour += [Piece([mid, mid], 4.3, leather, line: line, part: s > 0 ? 16 : 17), Piece([mid, mid], 3, gold), Piece([mid, mid], 1.9, 0xB57A2A), Piece([mid + SIMD2(0.3, -0.2), mid + SIMD2(0.3, -0.2)], 1, gold)]
            // Pointed at the pointer: a small red bolt for the click.
            if points > 0.4 || out.muzzle == .zero { out.muzzle = r + out2 * 3 }
            if pat > 0.35, holds > 0.45 && unseen < 0.5 || points > 0.5, strike == 0, !carries, clicks > 0 {
                var to = Self.foot + (was.at - body); to = simd_clamp(to, SIMD2(repeating: 12), SIMD2(repeating: Float(Self.side) - 12))
                let from = r + out2 * 3, way = to - from, over = SIMD2(-way.y, way.x) * 0.13, n = floor(time * 16)
                let bolt = [from] + (1...3).map { i in from + way * Float(i) / 4 + over * (i % 2 == 0 ? 1 : -1) * (0.7 + 0.5 * sin(n * 5 + Float(i) * 2)) } + [to]
                for (r, hex) in [(2.1, 0xF50A1A), (0.9, 0xFFE9E2)] as [(Float, Int)] { for (a, b) in zip(bolt, bolt.dropFirst()) { last.append(Piece([a, b], r * pat, hex, line: r > 1 ? 0.05 : 0, part: 43)) } }
                last.append(Piece([to, to], 3.6 * pat, 0xFF4A4A, line: 0.05, part: 43)); last.append(Piece([to, to], 1.9 * pat, 0xFFFFFF))
            }
            if pound > 0.5 {   // the arm on the chain's side starts behind the head, the other one passes before the body
                if s == chainSide { last.insert(contentsOf: arm.dropFirst(), at: 0); before.append((shoulder.y + 60, [arm[0]] + armour)) } else { last += arm + armour }
                continue
            }
            if points > 0.5 { last += arm; before.append((shoulder.y - 1, armour)); continue }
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
        if !tailInFront { before.append((seat > 0.3 ? -130 : -60, tailPieces)) }
        if seat > 0.02 { before.append((-120, throne(seat, turned: SIMD2(hips, shake)) { at(hipsFrame, $0) })) }
        for (_, p) in before.sorted(by: { $0.0 < $1.0 }) { out.pieces += p }

        // MARK: Body
        let trunk = [-1, 1].flatMap { (s: Float) in [at(chestFrame, [breast.x, breast.y + s * 5.4, breast.z + 0.6]), at(chestFrame, [breast.x * 0.5, (breast.y + pelvis.y) / 2 + s * 3.6, pelvis.z + 2.4]), at(hipsFrame, [0, pelvis.y + s * 2.8, pelvis.z])] }
        out.pieces.append(Piece(Self.outline(trunk), 4.3, skin, line: line, part: 11))
        let front = min(max((chestFrame.f.y - 0.05) / 0.25, 0), 1), back = min(max((-chestFrame.f.y - 0.05) / 0.25, 0), 1)
        if front > 0 {
            for s: Float in [-1, 1] { let a = at(chestFrame, [breast.x + 5, breast.y + s * 0.8, breast.z - 1.4]), b = at(chestFrame, [breast.x + 3.6, breast.y + s * 5, breast.z - 0.7]); out.pieces.append(Piece([a, b], 0.5, dim, alpha: front)) }
            out.pieces.append(Piece([at(chestFrame, [breast.x + 5, breast.y, breast.z - 2]), at(chestFrame, [4.5, 0, pelvis.z + 3])], 0.45, dim, alpha: front))
        }
        for (seen, f) in [(front, 5.2), (back, -5.2)] as [(Float, Float)] where seen > 0 {
            let flap = blown[2] * 2.5 + sin(phase) * step
            out.pieces.append(Piece([at(hipsFrame, [f, -3.4, pelvis.z - 1]), at(hipsFrame, [f, 3.4, pelvis.z - 1]), at(hipsFrame, [f - flap, 2, pelvis.z - 6.5]), at(hipsFrame, [f - flap, 0, pelvis.z - 8.4]), at(hipsFrame, [f - flap, -2, pelvis.z - 6.5])], 0.6, leather, alpha: seen, line: seen > 0.9 ? line : 0, part: f > 0 ? 19 : 25))
        }
        out.pieces.append(Piece([at(hipsFrame, [1, pelvis.y - 5, pelvis.z + 0.4]), at(hipsFrame, [1, pelvis.y + 5, pelvis.z + 0.4])], 2.3, leather, line: line, part: 18))
        if front > 0 {   // a small gold skull on the belt
            let c = at(hipsFrame, [6, pelvis.y, pelvis.z]), w = hipsFrame.s * SIMD2(1, 0.6)
            out.pieces += [Piece([c, c + SIMD2(0, 1.7)], 2.6, to: 1.5, gold, alpha: front, line: front > 0.9 ? 0.6 : 0, part: 26)] + [-1, 1].map { (s: Float) in Piece([c + w * s * 1.1, c + w * s * 1.1], 0.75, ink, alpha: front) }
        }
        for (_, p) in after.sorted(by: { $0.0 < $1.0 }) { out.pieces += p }
        if tailInFront { out.pieces += tailPieces }

        // MARK: Head
        let R: Float = 9.8, nod = -0.3 + 0.55 * lie + 0.16 * rage + 0.12 * hurry - 0.22 * heave, middle = ground(chestFrame, [skull.x - 1, skull.y, 0]) + headFrame.f, tilt = 0.2 * seat - 0.05 * off * 0.6
        func inHead(_ j: Joint) -> SIMD2<Float> { let f = j.x * cos(nod) + j.z * sin(nod), u = j.z * cos(nod) - j.x * sin(nod); return picture(middle + headFrame.f * f + headFrame.s * (j.y * cos(tilt) + u * sin(tilt)), skull.z + u * cos(tilt) - j.y * sin(tilt)) }
        /// A place on its face: how far aside, how high (radians), and how much of it is turned to the viewer.
        func face(_ a: Float, _ e: Float, _ r: Float = 1) -> SIMD2<Float> { inHead([cos(e) * cos(a) * R * r, cos(e) * sin(a) * R * r, sin(e) * R * r]) }
        func facing(_ a: Float, _ e: Float) -> Float { let w = headFrame.f * cos(a) + headFrame.s * sin(a); return 0.86 * w.y * cos(e - nod) + 0.5 * sin(e - nod) }
        func ear(_ s: Float) -> [Piece] {
            let back = 3.5 * hurry + 2.5 * rage, root = inHead([-0.5, s * 7.6, 0.4]), top = inHead([-0.8, s * 8, 4]), tip = inHead([-3 - back, s * 17.5, 7.6 - back * 0.8 - 2.5 * lie]), under = inHead([-0.6, s * 7.4, -2.6])
            return [Piece(Self.outline([root, top, tip, under]), 0.9, skin, line: line, part: s > 0 ? 30 : 31), Piece(Self.outline([root + (tip - root) * 0.12, top + (tip - top) * 0.25, root + (tip - root) * 0.72]), 0.3, 0xA873B8, alpha: headFrame.f.y > 0 ? 1 : 0)]
        }
        let far: Float = headFrame.s.y > 0 ? -1 : 1
        out.pieces += ear(far); if headFrame.f.y <= -0.25 { out.pieces += ear(-far) }
        let jaw = [inHead([2.6, -1.4, -4.4]), inHead([2.6, 1.4, -4.4])]
        out.pieces.append(Piece(jaw, 6.6, skin, line: line, part: 33))
        out.pieces.append(Piece([inHead([-0.6, -1.4, 0.6]), inHead([-0.6, 1.4, 0.6])], R, skin, line: line, part: 32))
        // The crest: flat planes that rise to an edge.
        let peak: Joint = [0, 0, 16], fronts: [Joint] = [[4.6, -3.6, 13], [4.6, 3.6, 13]], brow: [Joint] = [[7.6, -3.6, 7.2], [7.6, 3.6, 7.2]], sides: [Joint] = [[0.5, -9.6, 4.6], [0.5, 9.6, 4.6]], rear: [Joint] = [[-9, -4.4, 3], [-9, 4.4, 3]], high: [Joint] = [[-6, -3.4, 12.5], [-6, 3.4, 12.5]]
        out.pieces.append(Piece(Self.outline(([peak] + fronts + brow + sides + rear + high).map(inHead)), 0.8, skin, line: line, part: 34))
        out.pieces.append(Piece([inHead([-0.6, -1.4, 0.6]), inHead([-0.6, 1.4, 0.6])], R, skin))   // the crest grows out of the head: no line between them
        out.pieces.append(Piece(jaw, 6.6, skin))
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
        let cross = min(1, max(rage, pat)), shut = max(lie, time.truncatingRemainder(dividingBy: 5.7) < 0.12 ? 1 : 0), eye = 2.6 * (1 - 0.8 * shut) * (1 - 0.5 * heave) + 0.3 * cross
        for s: Float in [-1, 1] {
            let glow = cross > 0.4 ? 0xFF2A2A : 0x7BEB45, heart = cross > 0.4 ? 0xFFD0B8 : 0xE4FFB8
            stroke((s * 0.3, -0.1), (s * 0.7, 0.02), eye + 0.9, ink); if shut < 0.85 { stroke((s * 0.3, -0.1), (s * 0.7, 0.02), eye, to: eye * 0.8, glow) }
            if shut < 0.5 { stroke((s * 0.42, -0.07), (s * 0.55, -0.03), eye * 0.45, heart) }
            stroke((s * 0.1, 0.1 - 0.06 * cross), (s * 0.98, 0.38), 2.1, to: 1.4, ink); stroke((s * 0.1, 0.13 - 0.06 * cross), (s * 0.98, 0.41), 1.5, to: 0.9, light)
        }
        for s: Float in [-1, 1] {
            for (way, wide) in [([(0.1, 0.42), (0.52, 0.6), (1.02, 0.74)], 1), ([(0.1, 0.66), (0.42, 0.86), (0.8, 1.06)], 0.85)] as [([(Float, Float)], Float)] {
                let p = way.map { (s * $0.0, $0.1 - 0.05 * cross) }
                stroke(p[0], p[1], 0.35 * wide, to: wide * 0.85, 0x3F5596); stroke(p[1], p[2], wide * 0.85, to: 0.25, 0x3F5596)
                stroke((p[0].0, p[0].1 + 0.11), (p[1].0, p[1].1 + 0.11), 0.4 * wide, to: wide * 0.8, 0x86A0E4); stroke((p[1].0, p[1].1 + 0.11), (p[2].0, p[2].1 + 0.1), wide * 0.8, to: 0.25, 0x86A0E4)
            }
        }
        stroke((0, 0.02), (0, -0.3), 1.2, to: 1.9, light)
        let open = max(call, max(dizzy * 0.35, strike))
        if open > 0.05 { stroke((-0.16, -0.62), (0.16, -0.62), 1 + 2.4 * open, ink); stroke((-0.08, -0.74), (0.08, -0.74), 1.3 * open, 0xE0566E) }
        else if pound > 0.5 { stroke((-0.22, -0.6), (0.22, -0.6), 1.5, ink); stroke((-0.2, -0.6), (0.2, -0.6), 0.8, 0xFFF6E4) }   // grits its teeth
        else { stroke((-0.3, -0.66), (0, -0.55), 0.65, ink); stroke((0, -0.55), (0.3, -0.66), 0.65, ink) }
        // Two feelers at its chin, of its own skin, each with a gold ring.
        for s: Float in [-1, 1] where facing(s * 0.75, -0.6) > -0.25 {
            let sway = sin(time * 1.3 + s) * 0.5 + sin(phase) * step, drag = blown[2] * 5
            let root = inHead([5, s * 5.6, -8.2]), b = inHead([5.2 - drag * 0.4, s * 7 + sway * 0.3, -11.8]), c = inHead([4.4 - drag, s * 6.4 + sway, -16 + drag * 0.5])
            // Grows out of the corner of its jaw: broad at the root, and no line where it joins.
            out.pieces += [Piece([b, c], 1.35, to: 0.45, skin, line: 0.8, part: s > 0 ? 35 : 36), Piece([root, b], 2, to: 1.35, skin, line: 0.8, part: s > 0 ? 37 : 38), Piece([root + SIMD2(0, -1.4), root + (b - root) * 0.35], 2.2, to: 1.75, skin), Piece([b, b + (c - b) * 0.15], 1.35, to: 1.25, skin), Piece([b, b], 1.5, gold)]
        }
        // Sweat: drops that fly off its head, and one that runs down each temple.
        if sweat > 0.05 {
            let crown = inHead([0, 0, 5])
            for i in 0..<6 {
                let v = time * 1.25 + Float(i) / 6, u = v - floor(v), s: Float = i % 2 == 0 ? 1 : -1, size = sweat * min(1, u * 6) * min(1, (1 - u) * 4) * 1.7; guard size > 0.25 else { continue }
                let wide = 9 + Float(i) * 0.9, way = SIMD2(s * (wide + 13 * u), -7 - Float(i % 3) * 2 - 13 * u + 30 * u * u), go = simd_normalize(SIMD2(s * 13, -13 + 60 * u)), p = crown + way
                out.pieces += [Piece([p - go * size * 1.7, p], 0.3, to: size, 0x7FD4FF, line: 0.5, part: 46), Piece([p + SIMD2(-0.3, -0.2), p + SIMD2(-0.3, -0.2)], size * 0.35, 0xFFFFFF)]
            }
            for s: Float in [-1, 1] { let v = time * 0.7 + (s > 0 ? 0.5 : 0), u = v - floor(v); stroke((s * 0.98, 0.3 - 0.75 * u), (s * 0.98, 0.16 - 0.75 * u), 0.5, to: 1.15, 0x9FE0FF, sweat * min(1, (1 - u) * 5)) }
        }
        if pound > 0.02 {
            let half = floor(haul / .pi), run = 6.5 * (1 - cos(haul - half * .pi)) + 13 * half, gap: Float = 6.2, from = -run - floor(-run / gap) * gap
            // A chain out of hell: black iron, red-hot where it leaves the burning ground, darker as it cools on its way up.
            func warm(_ z: Float, _ cold: Int, _ hot: Int) -> Int {
                let k = min(max(1 - (z - 4) / 34, 0), 1) * (0.85 + 0.15 * sin(time * 5 + z)); func part(_ n: Int) -> Int { Int(lerp(Float(cold >> n & 255), Float(hot >> n & 255), k)) << n }
                return part(16) | part(8) | part(0)
            }
            let grown = smooth(pound * 1.4), foot = at(square, [chainAt.x, chainAt.y, 0])
            var links: [Piece] = []
            for (wide, hex, line) in [(8.6, 0x2C1A20, 0.8), (6.6, 0xE8361A, 0), (4.4, 0xFFB03A, 0)] as [(Float, Int, Float)] {   // the ground breaks open
                links.append(Piece((0..<10).map { i in let a = Float(i) * .pi / 5, w = wide * grown * (i % 2 == 0 ? 1.12 : 0.78); return foot + SIMD2(cos(a) * w, sin(a) * w * 0.42) }, 0.4, hex, line: line * grown, part: line > 0 ? 47 : 0))
            }
            func tongue(_ x: Float, _ y: Float, _ tall: Float, _ n: Float) {
                let t = tall * grown * (0.8 + 0.2 * sin(time * 11 + n * 2)), a = foot + SIMD2(x, y), sway = sin(time * 7 + n) * 1.2, b = a + SIMD2(sway * 0.4, -t * 0.5), c = a + SIMD2(sway, -t)
                for (w, hex) in [(2.3, 0xE8361A), (1.2, 0xFFC24A)] as [(Float, Int)] { links += [Piece([a, b], w * grown, to: w * 0.75 * grown, hex, line: w > 2 ? 0.05 : 0, part: 48), Piece([b, b + (c - b) * (w > 2 ? 1 : 0.6)], w * 0.75 * grown, to: 0.25, hex, line: w > 2 ? 0.05 : 0, part: 48)] }
            }
            tongue(-5.4, -0.6, 10, 0); tongue(5.2, -0.8, 11.5, 1)
            for i in 0..<9 {
                let z = 1 + from + Float(i) * gap, faint = min(1, min((z + 1) / 4, (54 - z) / 7)) * grown; guard faint > 0.02 else { continue }
                let sway = sin(haul * 2 + z * 0.12) * 0.7, c = at(square, [chainAt.x, chainAt.y + sway, z]), flat = (i + Int(floor(-run / gap))) % 2 != 0
                let a = c + SIMD2(0, -2), b = c + SIMD2(0, 2), iron = warm(z, 0x3B3038, 0x7A2A22), glow = warm(z, 0xD8361C, 0xFFC24A)
                if flat { links += [Piece([a - SIMD2(0, 1), b + SIMD2(0, 1)], 1.3 * faint, iron, line: 0.8 * faint, part: 44), Piece([a, b], 0.5 * faint, glow)] }
                else {
                    for s: Float in [-1, 1] { links.append(Piece([c + SIMD2(s * 2 * faint, 0), c + SIMD2(s * 5.2 * faint, -1.6 * faint)], 1.2 * faint, to: 0.3, iron, line: 0.7 * faint, part: 44)) }   // barbs
                    links += [Piece([a, b], 3 * faint, iron, line: 0.8 * faint, part: 44), Piece([a, b], 1.75 * faint, glow), Piece([a, b], 1 * faint, 0x22141A)]
                }
            }
            tongue(-2.4, 1.6, 7, 2); tongue(2.6, 1.8, 8, 3)
            for i in 0..<5 {   // embers
                let v = time * 0.9 + Float(i) / 5, u = v - floor(v), x = (i % 2 == 0 ? 1 : -1) * (3.5 + Float(i)) + sin(time * 3 + Float(i) * 2) * 1.5, q = foot + SIMD2(x, -6 - 34 * u), size = 1.1 * grown * min(1, (1 - u) * 2)
                if size > 0.2 { links.append(Piece([q, q], size, u < 0.5 ? 0xFFB03A : 0xF0481E, line: 0.05, part: 49)) }
            }
            out.pieces += links
        }
        out.pieces += last
        out.top = inHead([0, 0, 15])
        return out
    }

    /// Black rock split by fire, with great horns, thorns and skulls; it rises from the ground, `k` 0...1. The rock is most of the
    /// picture and stands still once it is up: it is kept, and only the glow in its cracks and the fire are worked out each time.
    private func throne(_ k: Float, turned: SIMD2<Float>, _ at: (SIMD3<Float>) -> SIMD2<Float>) -> [Piece] {
        let key = SIMD3(k, turned.x, turned.y), fire = 0xE8361A, heart = 0xFFB03A
        if kept.key != key { (kept.rock, kept.glowing) = rock(k, at); kept.key = key }
        var out = kept.rock; out.reserveCapacity(out.count + 8)
        let glow = 0.8 + 0.2 * sin(time * 1.9)
        for (i, r) in kept.glowing { out[i].more.y = r * glow; out[i].more.z = r * glow; out[i].place.z += r * glow }   // it was made without any radius
        let wide = 0.5 + 0.5 * k
        for (s, tall, n) in [(-17, 7, 0), (17, 7.5, 1), (-14.5, 4.5, 2), (14.8, 5, 3)] as [(Float, Float, Float)] {   // fire licks out from under it
            let a = at([8, s * wide, 0]), t = tall * k * (0.8 + 0.2 * sin(time * 6 + n * 2)), sway = sin(time * 4 + n) * 0.9
            for (w, hex) in [(1.9, fire), (1, heart)] as [(Float, Int)] { out += [Piece([a, a + SIMD2(sway, -t * (w > 1.5 ? 1 : 0.65))], w * k, to: 0.25, hex, line: w > 1.5 ? 0.05 : 0, part: 48)] }
        }
        return out
    }
    /// The throne as it was last worked out, for how far it was up and which way it stood.
    final class Kept { fileprivate var key = SIMD3<Float>(repeating: .nan), rock: [Piece] = [], glowing: [(at: Int, radius: Float)] = [] }

    /// The shape with nothing kept, for the tests.
    func freshShape() -> Shape { kept.key = SIMD3(repeating: .nan); return shape() }

    /// All of it but the fire. What glows is there without a radius; `glowing` says which pieces, and how wide at full glow.
    private func rock(_ k: Float, _ at: (SIMD3<Float>) -> SIMD2<Float>) -> ([Piece], [(at: Int, radius: Float)]) {
        let wide = 0.5 + 0.5 * k, rock = 0x2F2932, pale = 0x483E4A, bone = 0xD9CDB4, shade = 0x9C8D78, fire = 0xE8361A, heart = 0xFFB03A
        var out: [Piece] = [], glowing: [(at: Int, radius: Float)] = []
        func put(_ f: Float, _ s: Float, _ z: Float) -> SIMD2<Float> { at([f, s * wide, z * k]) }
        func block(_ f: (Float, Float), _ s: (Float, Float), _ z: (Float, Float), _ hex: Int) -> Piece { Piece(Self.outline([f.0, f.1].flatMap { a in [s.0, s.1].flatMap { b in [put(a, b, z.0), put(a, b, z.1)] } }), 0.4, hex, line: 0.9, part: 45) }
        func plane(_ p: [(Float, Float)], _ f: Float, _ hex: Int, line: Float = 0) -> Piece { Piece(p.map { put(f, $0.0, $0.1) }, 0.3, hex, line: line, part: line > 0 ? 45 : 0) }
        func spike(_ f: Float, _ p: [(Float, Float)], _ r: Float, _ hex: Int) -> [Piece] {   // tapers to a point along its corners, with no line at the joints
            let n = Float(p.count - 1); return [Float(0.9), 0].flatMap { line in zip(p, p.dropFirst()).enumerated().map { i, e in Piece([put(f, e.0.0, e.0.1), put(f, e.1.0, e.1.1)], r * k * (1 - Float(i) / n) + 0.25, to: r * k * (1 - Float(i + 1) / n) + 0.25, hex, line: line, part: line > 0 ? 45 : 0) } }
        }
        func crack(_ f: Float, _ p: [(Float, Float)], _ r: Float) {
            for (w, hex) in [(r, fire), (r * 0.45, heart)] { for (a, b) in zip(p, p.dropFirst()) { glowing.append((out.count, w * k)); out.append(Piece([put(f, a.0, a.1), put(f, b.0, b.1)], 0, hex)) } }
        }
        func skull(_ f: Float, _ s: Float, _ z: Float, _ r: Float) {
            let c = put(f, s, z), r = r * k
            out += [Piece([c + SIMD2(0, r * 0.75), c + SIMD2(0, r * 1.1)], r * 0.62, bone, line: 0.8, part: 45), Piece([c, c], r, bone, line: 0.8, part: 45), Piece([c + SIMD2(0, r * 0.6), c + SIMD2(0, r * 1.1)], r * 0.55, bone)]
            for e: Float in [-1, 1] { let o = c + SIMD2(e * r * 0.42, r * 0.18); out.append(Piece([o, o], r * 0.32, 0x241A20)); glowing.append((out.count, r * 0.17)); out.append(Piece([o, o], 0, 0xFF7A22)) }
            for t: Float in [-0.3, 0, 0.3] { out.append(Piece([c + SIMD2(t * r, r * 1.05), c + SIMD2(t * r, r * 1.6)], 0.25, 0x5A4C44)) }
        }
        for s: Float in [-1, 1] {   // two pairs of horns behind the back
            out += spike(-7, [(s * 11, 30), (s * 18, 33), (s * 21.5, 41), (s * 19.5, 51)], 3.4, bone) + spike(-7, [(s * 11, 17), (s * 18, 18.5), (s * 21, 25)], 2.7, shade)
        }
        out.append(plane([(-13, 0), (13, 0), (14.5, 27), (17, 42), (11.5, 37), (10, 53), (5, 45), (0, 49), (-5, 44), (-9, 55), (-12, 38), (-16.5, 45), (-14.5, 28)], -6.5, rock, line: 0.9))
        out += [plane([(-12, 8), (-8, 8), (-7, 40), (-9, 49), (-10.8, 36), (-13.4, 39)], -6.4, pale), plane([(8, 8), (10.5, 8), (12.6, 28), (14.6, 37), (10.8, 34), (9.4, 47), (6.4, 41)], -6.4, pale)]
        crack(-6.3, [(-9, 50), (-8, 43), (-10.6, 36), (-9.4, 30), (-12.4, 23), (-11.4, 15)], 0.95); crack(-6.3, [(9.6, 47), (10.8, 40), (9, 34), (12, 27), (10.8, 18)], 0.95); crack(-6.3, [(10.6, 38), (14.4, 38.5)], 0.6)
        // A horned skull keeps watch over its head.
        for s: Float in [-1, 1] { out += spike(-6, [(s * 2.5, 55.5), (s * 7, 56.5), (s * 8.5, 61)], 1.6, shade) }
        skull(-6, 0, 54, 4.2)
        out += [block((-6.5, 7), (-13.5, 13.5), (0, 8), rock), plane([(-11.5, 0.8), (-2, 1.4), (-4, 6.8), (-12, 6.4)], 7.1, pale)]
        crack(7.2, [(-12.5, 5), (-7, 3), (-3, 5), (2, 2.4), (7, 5), (12, 3)], 0.9)
        for s: Float in [-1, 1] {
            out += spike(2, [(s * 14, 5), (s * 19, 8.5)], 1.8, shade) + [block((-6, 7), (s * 11.4, s * 15.4), (0, 12), rock)]
            crack(7.1, [(s * 14.4, 9), (s * 12.8, 6), (s * 14, 3), (s * 13, 0.5)], 0.7); skull(7, s * 13.4, 13, 2.9)
        }
        return (out, glowing)
    }
}
