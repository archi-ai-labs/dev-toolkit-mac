import simd

/// The little golem Archi calls out of the ground while a slider or a scroll bar is dragged: dark boulders held together by green
/// fire, a round bald head with a stern brow, a low mane of flames and glowing claws. It stands between Archi and the pointer, throws
/// itself at the knob with both hands and toils: leans, grits its teeth, sweats and digs in its heels.
extension Creature {
    /// The middle of the golem from the middle of Archi, and the pointer from there: how far aside, and how high above the ground.
    static let golemAway: Float = 37, golemReach = SIMD2<Float>(62, 13)
    /// Smaller than the work it is given.
    static let golemSize: Float = 0.74
    /// How far the pointer goes in one shove.
    static let shove: Float = 20

    /// `risen`: how far out of the ground it is, 0...1. It shoves once for every half turn of `tug`, as far as the pointer is dragged.
    func golemShape(_ risen: Float) -> [Piece] {
        let m = Self.golemSize, k = risen * m   // every size is measured in `k`
        let way = golemWay, rock = 0x5A5554, light = 0x858080, dim = 0x3E3A3A, fire = 0x35C92B, hot = 0xB9FF3A, white = 0xF6FFD2, dark = 0x1E1B1C, line: Float = 1.1
        let heave = abs(sin(tug)), base = Self.foot + SIMD2(way * Self.golemAway, 0), glow = 0.88 + 0.12 * sin(time * 5)
        let bob = abs(sin(phase)) * 1.5 * step + sin(time * 3) * 0.35, shut = time.truncatingRemainder(dividingBy: 3.7) < 0.13
        var out: [Piece] = []
        /// x: towards the pointer, z: up. The feet stay, the body leans into it when it pushes and back when it pulls, the head a little more.
        func at(_ x: Float, _ z: Float) -> SIMD2<Float> { base + SIMD2(way * x * m * (0.55 + 0.45 * risen), -z * k) }
        let lean = push * (7 + 4.5 * heave) + 1.5, shake = toil * heave * sin(time * 46) * 0.35
        func up(_ x: Float, _ z: Float) -> SIMD2<Float> { at(x + lean * min(z / 24, 1.7) + shake, z + bob - (1 + 2.2 * heave * toil) * min(z / 20, 1.3)) }
        func stone(_ p: [(Float, Float)], _ r: Float, _ hex: Int, _ line: Float = 0, part: Float = 0) { out.append(Piece(p.map { up($0.0, $0.1) }, r * k, hex, line: line * k, part: line > 0 ? part : 0)) }
        func ball(_ c: SIMD2<Float>, _ r: Float, _ hex: Int, _ line: Float = 0, part: Float = 0) { out.append(Piece([c, c], r * k, hex, line: line * k, part: part)) }
        func tongue(_ a: SIMD2<Float>, _ side: Float, _ wide: Float, _ tall: Float, _ n: Float) {
            let t = tall * k * (0.93 + 0.07 * sin(time * 3.2 + n * 2)), s = sin(time * 2.4 + n) * 0.8 - way * step * 1.2, b = a + SIMD2(way * side * 0.7 + s * 0.4, -t * 0.5), c = a + SIMD2(way * side * 0.5 + s, -t)
            for (w, hex, top) in [(wide, fire, 1), (wide * 0.55, hot, 0.5)] as [(Float, Int, Float)] {
                let l: Float = top == 1 ? 0.05 : 0
                out += [Piece([a, b], w * k, to: w * 0.7 * k, hex, line: l, part: 51), Piece([b, b + (c - b) * top], w * 0.7 * k, to: 0.3, hex, line: l, part: 51)]
            }
        }

        // The ground glows where it came out; hardly while it walks along.
        let open = k * (1 - 0.75 * step) * 1.1
        for (wide, hex, line) in [(18, dark, 0.8), (15.5, fire, 0), (11, hot, 0)] as [(Float, Int, Float)] {
            out.append(Piece((0..<12).map { i in let a = Float(i) * .pi / 6, w = wide * open * (i % 2 == 0 ? 1.06 : 0.86); return base + SIMD2(cos(a) * w, sin(a) * w * 0.3) }, 0.4, hex, line: line * open, part: line > 0 ? 50 : 0))
        }

        // A low, quiet fire behind its head, highest in the middle, and a small flame on each shoulder.
        ball(up(0, 38.4), 12.6, fire); ball(up(0, 38.8), 11.5, hot)
        for (x, z, side, wide, tall, n) in [(-10, 40.4, -2.5, 3.2, 8.5, 1), (10, 40.4, 2.5, 3.2, 8.5, 2), (-4.5, 45.4, -1, 3.4, 8.5, 3), (4, 45.9, 1.5, 4, 11, 4),
                                            (-15, 29, -1.5, 2.4, 7, 5), (15, 29, 1.5, 2.4, 7, 6)] as [(Float, Float, Float, Float, Float, Float)] { tongue(up(x, z), side, wide, tall, n) }

        // Thick legs: a thigh, fire at the knee, a boot of rock with three toes.
        for s: Float in [-1, 1] {
            let ph = phase + (s > 0 ? 0 : .pi), foot = at(s * 9 - push * 5 + cos(ph) * 4 * step, 2.6 + max(0, -sin(ph)) * 3.5 * step), knee = foot + SIMD2(0, -4.6 * k)
            out += [Piece([up(s * 5.6, 12.5), knee], 3.5 * k, to: 3.2 * k, dim, line: line * k, part: s > 0 ? 52 : 53), Piece([knee + SIMD2(-2.7, 0.4) * k, knee + SIMD2(2.7, 0.4) * k], 1.3 * k, hot),
                    Piece([foot + SIMD2(-2, -2.6) * k, foot + SIMD2(2, -2.6) * k, foot + SIMD2(3, 0) * k, foot + SIMD2(-3, 0) * k], 2.4 * k, rock, line: line * 0.7 * k),
                    Piece([foot + SIMD2(-2, -3.4) * k, foot + SIMD2(1, -3.6) * k], 0.9 * k, light)]
            for t: Float in [-1, 0, 1] { let c = foot + SIMD2(t * 3.3, 1 + (t == 0 ? 0.5 : 0)) * k; out.append(Piece([c, c], 1.75 * k, rock, line: 0.5 * k)) }
        }

        // The trunk is fire, and the plates of rock lie on it: hips, belly, two on the chest.
        stone([(-8, 24), (8, 24), (5, 12), (-5, 12)], 3.6, fire, line, part: 54)
        stone([(-7, 24), (7, 24), (4.5, 13), (-4.5, 13)], 2.6 * glow, hot)
        stone([(-5, 10.8), (5, 10.8), (1.6, 8.6), (-1.6, 8.6)], 1.6, rock, 0.45); stone([(-3, 16.8), (3, 16.8), (2, 14.8), (-2, 14.8)], 1.8, rock, 0.45)
        for s: Float in [-1, 1] {
            stone([(s * 3.4, 25.5), (s * 8.4, 25.5), (s * 8.8, 22.2), (s * 6, 20.8), (s * 3.4, 22)], 1.7, rock, 0.45)
            stone([(s * 3.8, 23.6), (s * 7, 23.6), (s * 5.6, 21.6)], 0.8, light); stone([(s * 8.4, 18), (s * 7, 14.6)], 1.7, dim, 0.45)
        }

        // The boulders on its shoulders, with flat faces that catch the light.
        for s: Float in [-1, 1] {
            stone([(s * 11.5, 28), (s * 16, 27), (s * 17.5, 23), (s * 15, 20), (s * 11, 21.5)], 2.8, rock, line, part: s > 0 ? 60 : 61)
            stone([(s * 12.5, 28.6), (s * 15.6, 27.8), (s * 14.6, 25.2), (s * 12.5, 25.6)], 0.9, light); stone([(s * 17.4, 22.2), (s * 15.2, 19.8)], 1.1, dim)
        }

        // Its arms: an upper arm, fire at the elbow, a forearm like a boulder that grows towards the hand. Both hands are at the knob, the
        // far one across the belly. The knob is the app's own, right under the pointer.
        func arm(_ shoulder: SIMD2<Float>, _ hand: SIMD2<Float>, _ part: Float) {
            let whole = simd_length(hand - shoulder), elbow = shoulder + (hand - shoulder) * max(0.34, 1 - 13 * k / max(whole, 1)) + SIMD2(0, 2.5) * k, d = (hand - elbow) / max(simd_length(hand - elbow), 0.01), n = SIMD2(-d.y, d.x) * way, wrist = elbow + d * 2.4 * k
            out += [Piece([shoulder, elbow], 3.2 * k, dim, line: line * k, part: part), Piece([elbow - n * 2.6 * k, elbow + n * 2.6 * k], 1.4 * k, hot),
                    Piece([wrist - n * 1.7 * k, hand - n * 3.6 * k, hand + d * 1.6 * k, hand + n * 3.6 * k, wrist + n * 1.7 * k], 2.4 * k, rock, line: line * k, part: part + 2),
                    Piece([wrist - n * 1.6 * k, hand - n * 3.6 * k, hand - n * 1 * k], 0.9 * k, light), Piece([wrist + n * 2 * k, hand + n * 4 * k], 0.9 * k, dim)]
        }
        func finger(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) {   // a joint of rock, then the claw
            out += [Piece([b, c], 2 * k, to: 0.5 * k, fire, line: 0.7 * k), Piece([b, b + (c - b) * 0.65], 1.25 * k, to: 0.5 * k, hot), Piece([a, b], 2.3 * k, to: 2 * k, rock, line: 0.7 * k)]
        }
        let knob = Self.foot + (was.at - body), hold = 0.6 * heave
        for (shoulder, place, d, part) in [(up(-12, 20), SIMD2(-way * 7, 5), SIMD2(way * 0.97, 0.24), 56), (up(14.5, 21), SIMD2(-way * 6, -5.5), SIMD2(way * 0.9, 0.44), 57)] as [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>, Float)] {
            let hand = shoulder + (knob + place - shoulder) * risen, n = SIMD2(-d.y * way, abs(d.x))
            for t: Float in [1, -1, 0] {   // three fingers over the knob, closing with every shove
                let root = hand + (d * 2.4 + n * t * 3.7) * k, joint = root + (d * (3.4 + (t == 0 ? 0.8 : 0)) + n * t * 0.9) * k
                finger(root, joint, joint + (d * (5.6 - hold) + n * (1 - t * (1.4 + hold))) * k)
            }
            arm(shoulder, hand, part)
        }

        // The head: round, bald and too big for it.
        let to = SIMD2(was.at.x - body.x, was.at.y - body.y) + Self.foot - up(1, 37), look = to / max(simd_length(to), 1) * 1.1 * k
        out.append(Piece([up(-1.6, 40.4), up(1.6, 40.4), up(3.4, 35.8), up(-3.4, 35.8)], 8.8 * k, rock, line: line * k, part: 55))
        stone([(-5, 46), (1.2, 47), (2.6, 43.6), (-2.6, 42.8)], 1, light)
        for p in [[(-9, 42), (-6.8, 45), (-5.6, 41.8)], [(4.6, 46.4), (8, 43.6), (5.4, 42.6)]] as [[(Float, Float)]] { stone(p, 0.7, 0x6E6968) }
        for p in [[(9.4, 40.6), (10.4, 37), (8.4, 38.6)], [(-10, 33), (-7.6, 29.4), (-6.6, 31)], [(6, 28.6), (9, 31), (7.4, 31.4)]] as [[(Float, Float)]] { stone(p, 0.6, 0x4A4645) }
        for s: Float in [-1, 1] {   // eyes full of fire under heavy brows
            let c = up(1 + s * 5.4, 35.8)
            if shut { out.append(Piece([c - SIMD2(2.6, 0) * k, c + SIMD2(2.6, 0) * k], 0.8 * k, dark)) }
            else { out += [Piece([c - SIMD2(0.5, 0) * k, c + SIMD2(0.5, 0) * k], 3.5 * k, dark), Piece([c - SIMD2(0.4, 0) * k, c + SIMD2(0.4, 0) * k], 2.8 * k, fire), Piece([c + look * 0.5, c + look * 0.5], 2.2 * glow * k, hot), Piece([c + look + SIMD2(-0.8, -0.9) * k, c + look + SIMD2(-0.8, -0.9) * k], 0.95 * k, white)] }
            let low = 38.3 - 1.3 * heave * toil
            stone([(1 + s * 2, low), (1 + s * 9, low + 2.3)], 1.55, rock, 0.5); stone([(1 + s * 3.4, low + 1), (1 + s * 7.6, low + 2.4)], 0.5, light)
        }
        if toil > 0.25 {   // gritted teeth
            stone([(-2, 30.6), (4.2, 30.6), (3.8, 28.8), (-1.6, 28.8)], 0.9, dark); stone([(-1.8, 30.5), (4, 30.5), (3.6, 28.9), (-1.4, 28.9)], 0.35, white)
            stone([(-1.8, 29.7), (3.9, 29.7)], 0.22, dark); for x: Float in [-0.2, 1.1, 2.4] { stone([(x, 30.6), (x, 28.8)], 0.22, dark) }
        } else { let mouth = [up(-2, 30.2), up(1, 30.6), up(4, 30.2)]; for (a, b) in zip(mouth, mouth.dropFirst()) { out.append(Piece([a, b], 0.6 * k, dark)) } }
        for i in 0..<3 {   // sweat
            let v = time * 1.3 + Float(i) / 3, u = v - floor(v), x: Float = i == 1 ? 9 : -9 - Float(i), size = 2.3 * k * toil * min(1, u * 6) * min(1, (1 - u) * 3)
            if size > 0.25 { let q = up(x * (1 + 0.75 * u), 42 + 12 * u - 20 * u * u); out += [Piece([q + SIMD2(0, -2.6) * k, q], size * 0.35, to: size, 0x7FD4FF, line: 0.5 * k), Piece([q, q], size * 0.4, 0xE8FAFF)] }
        }

        for i in 0..<3 {   // a few sparks
            let v = time * 0.45 + Float(i) / 3, u = v - floor(v), q = base + SIMD2((i % 2 == 0 ? 1 : -1) * (13 + Float(i) * 1.6) + sin(time * 3 + Float(i) * 2) * 2, -14 - 42 * u * k), size = 1.1 * k * min(1, u * 5) * min(1, (1 - u) * 2)
            if size > 0.2 { out.append(Piece([q, q], size, u < 0.5 ? hot : fire, line: 0.05, part: 49)) }
        }
        return out
    }
}
