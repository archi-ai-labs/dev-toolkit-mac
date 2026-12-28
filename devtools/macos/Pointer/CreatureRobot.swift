import simd

/// The robot: the same moves as the cat, another body. It is Dev Buddy's own "Screen": a cream box with a dark glass for a face, an
/// aerial that bends behind it, thin arms and orange feet. A real box that turns, painted flat piece by piece, the far ones first.
extension Creature {
    /// One flat piece: two balls and what is between them, or a filled outline of up to 16 corners. Same layout as in Creature.metal.
    struct Piece {
        var a = SIMD4<Float>.zero, b = SIMD4<Float>.zero, c = SIMD4<Float>.zero, d = SIMD4<Float>.zero, e = SIMD4<Float>.zero, f = SIMD4<Float>.zero, g = SIMD4<Float>.zero, h = SIMD4<Float>.zero
        var more: SIMD4<Float>     // how many corners, radius, radius at the other end, width of the dark line round it (0: none, and it adds nothing to the outline)
        var colour: SIMD4<Float>
        var place: SIMD4<Float>    // middle x, y, reach; which part it is, for the tests

        init(_ p: [SIMD2<Float>], _ r: Float, to r2: Float? = nil, _ hex: Int, alpha: Float = 1, line: Float = 0, part: Float = 0) {
            func pair(_ i: Int) -> SIMD4<Float> { let u = p[min(i, p.count - 1)], v = p[min(i + 1, p.count - 1)]; return SIMD4(u.x, u.y, v.x, v.y) }
            a = pair(0); b = pair(2); c = pair(4); d = pair(6); e = pair(8); f = pair(10); g = pair(12); h = pair(14)
            more = SIMD4(Float(min(p.count, 16)), r, r2 ?? r, line)
            colour = SIMD4(Float(hex >> 16 & 255) / 255, Float(hex >> 8 & 255) / 255, Float(hex & 255) / 255, alpha)
            let low = p.reduce(p[0], simd_min), high = p.reduce(p[0], simd_max), middle = (low + high) / 2
            place = SIMD4(middle.x, middle.y, simd_distance(middle, high) + max(r, r2 ?? r), part)
        }
    }

    /// The outline round all of them, in order.
    static func outline(_ all: [SIMD2<Float>]) -> [SIMD2<Float>] { hull(all) }
    private static func hull(_ all: [SIMD2<Float>]) -> [SIMD2<Float>] {
        let p = all.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        func half(_ p: [SIMD2<Float>]) -> [SIMD2<Float>] {
            var h: [SIMD2<Float>] = []
            for q in p { while h.count > 1, simd_cross(h[h.count - 1] - h[h.count - 2], q - h[h.count - 2]).z <= 0.01 { h.removeLast() }; h.append(q) }
            return Array(h.dropLast())
        }
        return half(p) + half(p.reversed())
    }
    /// A box with round corners, three points to a corner.
    private static func ring(_ w: Float, _ h: Float, _ r: Float) -> [SIMD2<Float>] {
        [(1, 1, 0), (-1, 1, 1), (-1, -1, 2), (1, -1, 3)].flatMap { (x: Float, y: Float, quarter: Float) in
            [0.26, 0.785, 1.31].map { (a: Float) in let t = a + quarter * .pi / 2; return SIMD2(x * (w - r) + cos(t) * r, y * (h - r) + sin(t) * r) }
        }
    }

    func robotShape() -> Shape {
        var out = Shape()
        let ball = roll, hurry = min(max(length - 1, 0) / 0.5, 1) * (1 - ball), step = self.step * (1 - ball), down = max(sit, lie)
        let yaw = chest + (glance * 1.3 + 0.3) * cos(chest)   // always a little to the viewer: its face is all it has
        let frame = Frame(yaw), under = Frame(hips + glance * cos(hips))
        let breath = sin(time * 2.6) * 0.35 * (1 - lie) + belly * 1.1, bob = abs(sin(phase)) * 1.8 * step
        // Half its width, height and depth; rolled up all three are the same and it is a ball.
        let w = lerp(16 + belly * 0.6, 14.5, ball), h = lerp(13 + breath - pat * 0.5, 14.5, ball), deep = lerp(8 + 1.5 * hurry, 14.5, ball), edge = lerp(1.6, 14, ball)
        let middle = lerp(lerp(6.4, 1.4, down) + h + bob - 1.5 * carry, Self.ball, ball)
        let pitch = (0.17 * hurry + 0.32 * (blown[0] - blown[8]) + 0.14 * carry + 0.06 * pat) * (1 - ball), rock = (sin(phase) * 0.09 * step + sin(time * 1.9) * 0.05 * wait) * (1 - ball)
        let round = SIMD2(cos(spin), sin(spin)), centre = SIMD2(Self.foot.x, Self.foot.y - Self.ball)
        func picture(_ g: SIMD2<Float>, _ z: Float) -> SIMD2<Float> {
            let q = Self.seen(g, z), p = SIMD2(q.x, q.y)
            if dizzy > 0 { return reeled(p) }
            if spin == 0 { return p }
            let d = p - centre; return centre + SIMD2(d.x * round.x - d.y * round.y, d.x * round.y + d.y * round.x)
        }
        /// From the body's own space (forward, sideways, up from its middle) to the ground and a height.
        func solid(_ f: Float, _ s: Float, _ z: Float) -> (SIMD2<Float>, Float) {
            let f1 = f * cos(pitch) + z * sin(pitch), z1 = z * cos(pitch) - f * sin(pitch), s1 = s * cos(rock) - z1 * sin(rock)
            return (frame.f * f1 + frame.s * s1, middle + z1 * cos(rock) + s * sin(rock))
        }
        func on(_ f: Float, _ s: Float, _ z: Float) -> SIMD2<Float> { let (g, u) = solid(f, s, z); return picture(g, u) }
        let line: Float = 0.9, cream = 0xFFEBCB, shade = 0xDDB588, tan = 0xCDA274, orange = 0xEE5F2F, dark = 0x12302A
        let green = lie > 0.5 ? 0x4FA57A : 0x7DFFB5

        // Legs and arms, each with how near it is; the arms behind the body are painted before it.
        var before: [(Float, [Piece])] = [], after: [(Float, [Piece])] = []
        if ball < 0.7 {
            for s: Float in [-1, 1] {
                let ph = phase + (s > 0 ? 0 : .pi), swing = (5 + 6 * hurry) * step
                let x = lerp(cos(ph) * swing, 10, down), up = lerp(2.9 + max(0, -sin(ph)) * (3.5 + 3 * hurry) * step, Self.ball, ball)
                let hip = under.f * (lerp(0, 5, down)) + under.s * s * 6.8, foot = under.f * x * (1 - ball) + under.s * s * lerp(7, 8.2, down) * (1 - ball)
                let from = picture(hip * (1 - ball), lerp(lerp(9, 4, down), Self.ball, ball)), to = picture(foot, up), toe = picture(foot + under.f * 3.4 * (1 - ball), up - 0.2)
                before.append((foot.y - 40, [Piece([from, to], 2.6, 0xC9441F, line: line, part: s > 0 ? 1 : 2), Piece([to, toe], 3.3, to: 3.1, orange, line: line, part: s > 0 ? 3 : 4)]))

                let (shoulder, sz) = solid(0, s * (w - 0.5), -0.5)
                let cheer = max(call, 0) * 13 + dizzy * (4 + 4 * sin(time * 6 + s)), back = blown[2] * 9 * (1 - carry)
                var (palm, pz) = solid(1.5 - cos(ph) * 6 * step - back, s * (w + 4.4 + 1.5 * call), -7.5 + cheer + 4 * hurry)
                palm = simd_mix(palm, frame.f * 9 + frame.s * s * 11, SIMD2(repeating: down * (1 - call))); pz = lerp(pz, 6, down * (1 - call))
                let holds = max(carry, pat * min(max(0.5 + s * frame.s.y * 2 + s * simd_dot(hand, frame.s) * 0.06, 0), 1))   // the arm nearer to the pointer taps
                if holds > 0.001 {
                    let d = hand + frame.s * s * 3 * carry - shoulder, m = max(simd_length(d), 0.01), spot = shoulder + d * min(1, lerp(20, 16, carry) / m)
                    palm += (spot - palm) * holds; pz += (4 + pat * 9 * max(0, sin(min(patting / Self.patTime, 1) * .pi)) - pz) * holds
                }
                palm *= 1 - ball; pz = lerp(pz, Self.ball, ball)
                let bent = (shoulder * (1 - ball) + palm) / 2 + frame.s * s * 1.6 * (1 - ball), a = picture(shoulder * (1 - ball), lerp(sz, Self.ball, ball)), b = picture(bent, (lerp(sz, Self.ball, ball) + pz) / 2 - 1.2 * (1 - holds)), c = picture(palm, pz)
                let near = palm.y + shoulder.y, arm = [Piece([a, b], 2.1, tan, line: line, part: s > 0 ? 5 : 6), Piece([b, c], 2.1, tan, line: line, part: s > 0 ? 7 : 8), Piece([c, c], 3.3, orange, line: line, part: s > 0 ? 9 : 10)]
                if near > -2 && ball < 0.05 || holds > 0.5 && hand.y > 0 { after.append((near, arm)) } else { before.append((near, arm)) }
            }
        }
        for (_, p) in before.sorted(by: { $0.0 < $1.0 }) { out.pieces += p }

        // The box: its outline, then the faces that are seen.
        let corner = lerp(6.5, 14.4, ball), rim = Self.ring(w - edge, h - edge, max(corner - edge, 0.1))
        out.pieces.append(Piece(Self.hull(rim.map { on(deep - edge, $0.x, $0.y) } + rim.map { on(-deep + edge, $0.x, $0.y) }), edge, ball > 0.5 ? cream : shade, line: line, part: 11))
        let lid = max(0, 1 - ball * 3)
        if lid > 0 { out.pieces.append(Piece(Self.ring(deep - 1.2, w - 4.6, 3).map { on($0.x, $0.y, h - 0.3) }, 0.6, 0xFFF8EA, alpha: lid)) }
        let front = frame.f.y > 0.02, facing = abs(frame.f.y), at = lerp(deep, 6.5, ball) * (front ? 1 : -1)
        let open = min(max((facing - 0.02) / 0.1, 0), 1)
        func face(_ s: Float, _ z: Float) -> SIMD2<Float> { on(at, s, z) }
        func plate(_ wide: Float, _ high: Float, _ r: Float, _ s: Float, _ z: Float, _ hex: Int, alpha: Float = 1, soft: Float = 0.5) {
            let q = soft * facing; out.pieces.append(Piece(Self.ring(wide - soft, high - soft, max(min(r, min(wide, high)) - soft, 0.05)).map { face($0.x + s, $0.y + z) }, q, hex, alpha: alpha * open))
        }
        if ball < 0.95 { plate(lerp(w - 0.7, 12.5, ball), lerp(h - 0.7, 12.5, ball), lerp(6, 12.4, ball), 0, 0, cream, alpha: 1 - ball, soft: 2) }
        if front {
            let up = lerp(1.9, 0, ball), gw = lerp(12.4, 11.4, ball), gh = lerp(8.9, 11.4, ball)
            plate(gw + 1, gh + 1, lerp(5.2, 12.3, ball), 0, up, tan, soft: lerp(2.5, 9, ball)); plate(gw, gh, lerp(4.4, 11.3, ball), 0, up, dark, soft: lerp(2.5, 9, ball))
            func stroke(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ r: Float, _ hex: Int, _ alpha: Float = 1) { out.pieces.append(Piece([face(a.x, a.y), face(b.x, b.y)], r * max(facing, 0.45), hex, alpha: alpha * open)) }
            stroke([9.4, up + 5.6], [6.4, up + 6.4], 0.7, 0xFFFFFF, 0.22)
            let blink: Float = time.truncatingRemainder(dividingBy: 4.1) < 0.13 ? 1 : 0, glad = max(call, pat) * (1 - ball)
            if wait > 0.5 {   // three dots that run
                for i in 0..<3 { let n = max(0, sin(time * 7 - Float(i) * 1.1)); stroke([5.6 - Float(i) * 5.6, up + n * 1.6], [5.6 - Float(i) * 5.6, up + n * 1.6], 1.4 + n * 0.8, green) }
            } else if dizzy > 0.5 {   // spirals that turn, and a wavy mouth
                for s: Float in [-1, 1] {
                    func at(_ i: Int) -> SIMD2<Float> { let t = Float(i) / 10, a = t * 10.5 - time * 7; return SIMD2(s * 5 + cos(a) * (0.3 + 3.2 * t), up + 1.4 + sin(a) * (0.3 + 3.2 * t)) }
                    for i in 0..<10 { stroke(at(i), at(i + 1), 0.55, green) }
                }
                for i in 0..<4 { let y = { (i: Int) in up - 4.4 + (i % 2 == 0 ? 0.6 : -0.6) as Float }; stroke([Float(i) * 1.5 - 3, y(i)], [Float(i) * 1.5 - 1.5, y(i + 1)], 0.6, green) }
            } else {
                for s: Float in [-1, 1] {
                    let x = s * 5, y = up + 1.6
                    if glad > 0.4 { stroke([x - 2.2, y - 0.8], [x, y + 1.6], 0.9, green); stroke([x, y + 1.6], [x + 2.2, y - 0.8], 0.9, green) }
                    else { plate(1.8, lerp(2.9, 0.75, max(lie, blink)), 0.7, x, y, green, soft: 0.4) }
                    plate(1.5, 0.8, 0.5, s * 8.7, up - 3.2, 0xFF7E9C, alpha: 0.75 * (1 - lie), soft: 0.3)
                }
                if call > 0.05 { plate(2.4, 0.6 + 1.8 * call, 1, 0, up - 3.8, green, soft: 0.4) }
                else if lie < 0.5 { stroke([-2.1, up - 3.2], [0, up - 4.2], 0.65, green); stroke([0, up - 4.2], [2.1, up - 3.2], 0.65, green) }
            }
            if ball < 0.3 { for (x, hex) in [(-6, 0x3AA6FF), (-10.4, 0xFF6A3D)] as [(Float, Int)] { stroke([x, -9.9], [x, -9.9], 1.5, hex, 1 - ball * 3) }; stroke([10, -9.9], [3.5, -9.9], 0.6, tan, 1 - ball * 3) }
        } else if ball < 0.95 {
            for z: Float in [4.5, 1, -2.5] { out.pieces.append(Piece([face(-7, z), face(7, z)], 0.7, tan, alpha: open)) }
        }

        // The aerial bends back in a hurry and swings on.
        var f: Float = 0, z = h - 0.4, p = on(f, 0, z)
        for i in 0..<3 {
            let lean = blown[1 + i * 3] * 0.95 * Float(i + 1) * 0.62 + sin(time * lerp(2.3, 6, wait) - Float(i) * 0.8) * 0.12 * Float(i + 1) + sin(phase - Float(i)) * 0.16 * step
            let long = lerp(lerp(3.5, 2.6, lie), 1.7, ball)
            f -= sin(lean) * long; z += cos(lean) * long
            let q = on(f, 0, z); out.pieces.append(Piece([p, q], 1.1, 0xA97C4E, line: line, part: Float(12 + i))); p = q
        }
        let glow = max(wait * (0.5 + 0.5 * sin(time * 7)), call)
        out.pieces.append(Piece([p, p], 3.5 + 0.7 * glow, glow > 0.5 ? 0xFFB23E : orange, line: line, part: 15))
        out.pieces.append(Piece([p + SIMD2(-1.1, -1.2), p + SIMD2(-1.1, -1.2)], 0.9, 0xFFFFFF, alpha: 0.8))
        for (_, p) in after.sorted(by: { $0.0 < $1.0 }) { out.pieces += p }
        out.top = picture(.zero, middle + h + 9)
        return out
    }
}
