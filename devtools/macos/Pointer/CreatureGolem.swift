import simd

/// The little golem Archi calls out of the ground while a slider or a scroll bar is dragged: two round stones with green fire inside,
/// big eyes and short legs. It stands between Archi and the pointer, hugs the knob of the slider and pushes or pulls it along.
extension Creature {
    /// The middle of the golem from the middle of Archi, and the pointer from there: how far aside, and how high above the ground.
    static let golemAway: Float = 38, golemReach = SIMD2<Float>(64, 20)
    /// How far the pointer goes in one shove.
    static let shove: Float = 20

    /// `k`: how far out of the ground it is, 0...1. It shoves once for every half turn of `tug`, as far as the pointer is dragged.
    func golemShape(_ k: Float) -> [Piece] {
        let way = golemWay, rock = 0x666C7C, light = 0x8C93A5, dim = 0x4C5160, fire = 0x34B52F, hot = 0x9DFF6E, white = 0xF4FFE4, dark = 0x20262A, line: Float = 0.9
        let heave = abs(sin(tug)), base = Self.foot + SIMD2(way * Self.golemAway, 0), glow = 0.85 + 0.15 * sin(time * 5)
        let bob = abs(sin(phase)) * 1.5 * step + sin(time * 3) * 0.35, shut: Float = time.truncatingRemainder(dividingBy: 3.7) < 0.13 ? 1 : 0
        var out: [Piece] = []
        /// x: towards the pointer, z: up. The feet stay, the body leans into it when it pushes and back when it pulls, the head a little more.
        func at(_ x: Float, _ z: Float) -> SIMD2<Float> { base + SIMD2(way * x * (0.55 + 0.45 * k), -z * k) }
        func up(_ x: Float, _ z: Float) -> SIMD2<Float> { at(x + (3.2 * push * (0.6 + 0.4 * heave)) * min(z / 24, 1.6), z + bob - 1.6 * heave * min(z / 20, 1)) }
        func stone(_ p: [(Float, Float)], _ r: Float, _ hex: Int, _ line: Float = 0, part: Float = 0) { out.append(Piece(p.map { up($0.0, $0.1) }, r * k, hex, line: line * k, part: line > 0 ? part : 0)) }
        func ball(_ c: SIMD2<Float>, _ r: Float, _ hex: Int, _ line: Float = 0, part: Float = 0) { out.append(Piece([c, c], r * k, hex, line: line * k, part: part)) }
        func crack(_ p: [(Float, Float)], _ r: Float) { for (w, hex) in [(r, fire), (r * 0.5, hot)] { for (a, b) in zip(p, p.dropFirst()) { out.append(Piece([up(a.0, a.1), up(b.0, b.1)], w * glow * k, hex)) } } }
        func tongue(_ a: SIMD2<Float>, _ wide: Float, _ tall: Float, _ n: Float) {
            let t = tall * k * (0.82 + 0.18 * sin(time * 9 + n * 2)), s = sin(time * 6 + n) * 1.4 - way * step * 2, b = a + SIMD2(s * 0.4, -t * 0.5), c = a + SIMD2(s, -t)
            for (w, hex) in [(wide, fire), (wide * 0.58, hot)] {
                let whole = w == wide
                out += [Piece([a, b], w * k, to: w * 0.72 * k, hex, line: whole ? 0.05 : 0, part: 51), Piece([b, b + (c - b) * (whole ? 1 : 0.55)], w * 0.72 * k, to: 0.3, hex, line: whole ? 0.05 : 0, part: 51)]
            }
        }

        // The ground glows where it came out; hardly while it walks along.
        let open = k * (1 - 0.75 * step)
        for (wide, hex, line) in [(18, dark, 0.8), (15.5, fire, 0), (11, hot, 0)] as [(Float, Int, Float)] {
            out.append(Piece((0..<12).map { i in let a = Float(i) * .pi / 6, w = wide * open * (i % 2 == 0 ? 1.06 : 0.86); return base + SIMD2(cos(a) * w, sin(a) * w * 0.3) }, 0.4, hex, line: line * open, part: line > 0 ? 50 : 0))
        }
        // A tuft of fire on its head, and a small one on its back.
        tongue(up(-4.5, 44), 3.4, 11, 4); tongue(up(4.5, 44), 3.2, 10, 5); tongue(up(0, 45), 4.4, 16, 2); tongue(up(-15, 19), 3, 10, 3)

        // Short legs with round feet.
        for s: Float in [-1, 1] {
            let ph = phase + (s > 0 ? 0 : .pi), foot = at(s * 6.8 + cos(ph) * 3.5 * step, 3.6 + max(0, -sin(ph)) * 3.5 * step)
            out += [Piece([up(s * 6, 10), foot], 4.6 * k, to: 4.8 * k, dim, line: line * k, part: s > 0 ? 52 : 53), Piece([foot + SIMD2(-2.4, -0.4) * k, foot + SIMD2(2.4, -0.4) * k], 3.6 * k, rock)]
        }
        // The body: one round stone with a warm heart.
        stone([(-7, 11), (7, 11), (8.5, 17), (6, 22), (-6, 22), (-8.5, 17)], 6.5, rock, line, part: 54)
        stone([(-7, 21), (3, 22.5), (-7.5, 17)], 3, light); stone([(-3, 7), (7, 7.5), (10, 12)], 1.6, dim)
        ball(up(1, 15), 4.6, fire); ball(up(1, 15), 3.2 * glow, hot); ball(up(1, 15), 1.5 * glow, white)
        crack([(4.5, 16.5), (8, 19), (11, 17.5)], 0.8); crack([(-2.5, 13), (-6, 11.5), (-9, 12.5)], 0.8)

        // The head, rounder and wider than the body.
        stone([(-10, 31), (10, 31), (11, 36), (7, 41), (-7, 41), (-11, 36)], 6.5, rock, line, part: 55)
        stone([(-8, 41), (4, 42), (-2, 39), (-11, 36.5)], 3, light); stone([(-5, 26.2), (7, 26.2), (13.5, 30.5)], 1.2, dim)
        crack([(9, 46), (8, 42.5), (11.5, 40.5)], 0.7)
        // Big eyes that look where the pointer is, and a mouth that opens with the pull.
        let to = SIMD2(was.at.x - body.x, was.at.y - body.y) + Self.foot - up(1, 34), look = to / max(simd_length(to), 1) * 1.1 * k
        for s: Float in [-1, 1] {
            let c = up(1.2 + s * 6.4, 34.5)
            if shut > 0.5 { out.append(Piece([c - SIMD2(2.6, 0) * k, c + SIMD2(2.6, 0) * k], 0.8 * k, dark)) }
            else { out += [Piece([c - SIMD2(0, 0.9) * k, c + SIMD2(0, 0.9) * k], 4 * k, dark), Piece([c + look * 0.6 - SIMD2(0, 0.7) * k, c + look * 0.6 + SIMD2(0, 0.7) * k], 3 * k, hot), Piece([c + look, c + look], 1.7 * k, dark), Piece([c + look + SIMD2(-1.2, -1.5) * k, c + look + SIMD2(-1.2, -1.5) * k], 1 * k, white)] }
            out.append(Piece([up(1.2 + s * 11.2, 29.6), up(1.2 + s * 9.6, 29.6)], 1.3 * k, fire, alpha: 0.75))   // glowing cheeks
        }
        if heave > 0.45 { let m = up(1.2, 28.6); ball(m, 1 + 0.9 * heave, dark); ball(m + SIMD2(0, 0.7) * k, 0.9 * heave, hot) }
        else { let m = [up(-1.4, 29.2), up(1.2, 28.2), up(3.8, 29.2)]; for (a, b) in zip(m, m.dropFirst()) { out.append(Piece([a, b], 0.65 * k, dark)) } }

        // Short round arms round the knob, one above and one below. The knob itself is the app's own, right under the pointer.
        let knob = Self.foot + (was.at - body)
        for s: Float in [-1, 1] {
            let shoulder = up(8, s > 0 ? 24 : 16), grip = shoulder + (knob + SIMD2(way * 3, -s * 9.5) - shoulder) * k, elbow = (shoulder + grip) / 2 + SIMD2(-way * 1.5, -s * 4) * k
            ball(shoulder, 3.6, fire)
            out += [Piece([shoulder, elbow], 3 * k, to: 3.3 * k, rock, line: line * k, part: s > 0 ? 56 : 57), Piece([elbow, grip], 3.3 * k, to: 3.8 * k, rock, line: line * k, part: s > 0 ? 58 : 59),
                    Piece([grip, grip], 4.4 * k, rock, line: line * k, part: s > 0 ? 60 : 61), Piece([elbow, grip], 2.9 * k, rock), Piece([grip + SIMD2(-1.4, -1.8) * k, grip + SIMD2(1, -2.1) * k], 1.3 * k, light)]
        }
        for i in 0..<4 {   // sparks
            let v = time * 0.8 + Float(i) / 4, u = v - floor(v), q = base + SIMD2((i % 2 == 0 ? 1 : -1) * (13 + Float(i) * 1.6) + sin(time * 3 + Float(i) * 2) * 2, -10 - 40 * u * k), size = 1.2 * k * min(1, u * 5) * min(1, (1 - u) * 2)
            if size > 0.2 { out.append(Piece([q, q], size, u < 0.5 ? hot : fire, line: 0.05, part: 49)) }
        }
        return out
    }
}
