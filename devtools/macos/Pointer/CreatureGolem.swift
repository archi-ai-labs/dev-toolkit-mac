import simd

/// The little golem Archi calls out of the ground while a slider or a scroll bar is dragged: dark boulders held together by green
/// fire, a round bald head with a stern brow, a low mane of flames and glowing claws. It stands behind the knob, whichever way that goes,
/// throws itself at it with both hands and toils: leans, grits its teeth, sweats and digs in its heels. When the hand turns back it vaults
/// over the knob to the other side. Knows nothing about the Mac. Points, y down, as Creature.
struct Golem {
    typealias Piece = Creature.Piece
    /// The middle of the knob from the middle of the golem: how far aside, and how high above the ground.
    static let reach = SIMD2<Float>(25, 13)
    /// Smaller than the work it is given.
    static let size: Float = 0.74
    /// How far the knob goes in one shove, how high it vaults, and how wide the vault is in time.
    static let shove: Float = 20, vault: Float = 24, turn: Float = 0.3

    /// How far out of the ground it is, 0...1.
    private(set) var risen: Float = 0
    /// The side it is on: 1 pushes to the right, -1 to the left, in between it is over the knob.
    private(set) var way: Float = 1
    /// The middle of the knob, and the ground under the golem, which comes after it.
    private(set) var knob = SIMD2<Float>.zero, ground = SIMD2<Float>.zero
    /// How hard the work is (0...1), and how far it has shoved: a half turn for every shove.
    private(set) var toil: Float = 0, tug: Float = 0
    private var wayTo: Float = 0, tugTo: Float = 0, went: Float = 0, stays: Float = 0, holds = false
    private var time: Float = 0, phase: Float = 0, step: Float = 0

    var here: Bool { risen > 0 }
    /// Which side it is going to, 0 while nothing has moved yet.
    var side: Float { wayTo }

    /// `knob`: where the middle of the knob is, nil when nothing is dragged. `upright`: a slider that goes up and down; then it stands on the
    /// side with more room, `room` being the width of the screen.
    mutating func step(_ dt: Float, knob at: SIMD2<Float>?, upright: Bool = false, room: Float = .infinity) {
        var left = min(max(dt, 0.001), 0.1); let from = knob, whole = left
        if let at, !holds {   // a new knob: it comes out of the ground there
            if simd_distance(at, knob) > 12 || risen == 0 { risen = 0; wayTo = 0; tug = 0; tugTo = 0; toil = 0; knob = at }
            went = 0; holds = true
        } else if at == nil { holds = false }
        let start = holds && risen == 0 && wayTo == 0 ? knob : from
        while left > 0 { let h = min(left, 1 / 120); left -= h; move(h, at.map { start + ($0 - start) * (1 - left / whole) }, upright, room) }
    }
    private mutating func move(_ dt: Float, _ at: SIMD2<Float>?, _ upright: Bool, _ room: Float) {
        func eased(_ v: Float, _ to: Float, _ rate: Float) -> Float { v + (to - v) * (1 - exp(-rate * dt)) }
        time += dt
        let d = (at ?? knob) - knob, gone = upright ? d.y : d.x
        if let at {
            knob = at
            went = went * gone < 0 ? gone : went + gone
            if abs(went) > (wayTo == 0 ? 1.5 : 4) {
                let first = wayTo == 0
                wayTo = upright ? (first ? (at.x > 130 || room < 260 ? 1 : -1) : wayTo) : went > 0 ? 1 : -1
                if first { way = wayTo; ground = at + SIMD2(-way * Self.reach.x, Self.reach.y) }
            }
        }
        stays = at != nil && wayTo != 0 ? 0.25 : max(0, stays - dt)
        risen = stays > 0 ? min(1, risen + dt / 0.3) : max(0, risen - dt / 0.3)
        if risen == 0, at == nil { wayTo = 0 }
        guard wayTo != 0 else { return }
        way = wayTo > way ? min(wayTo, way + 2 * dt / Self.turn) : max(wayTo, way - 2 * dt / Self.turn)
        // It walks as the knob goes; its hands are there already.
        let goal = knob + SIMD2(-way * Self.reach.x, Self.reach.y), was = ground
        ground += (goal - ground) * (1 - exp(-32 * dt)); let late = goal - ground, m = simd_length(late); if m > 9 { ground = goal - late * (9 / m) }
        let fast = abs(way) < 1 ? 0 : simd_distance(ground, was) / dt
        step = eased(step, min(fast / 90, 1), 14); phase += min(fast * 0.13, 17) * dt
        toil = eased(toil, at != nil ? min(abs(gone) / dt / 60, 1) : 0, 7)
        tugTo = min(tugTo + abs(gone) * .pi / Self.shove, tug + 2.5); tug += min((tugTo - tug) * (1 - exp(-14 * dt)), 13 * dt)
    }

    func shape() -> Creature.Shape { var out = Creature.Shape(); if risen > 0.01 { out.pieces = pieces() }; return out }

    private func pieces() -> [Piece] {
        let risen = self.risen * self.risen * (3 - 2 * self.risen), m = Self.size, k = risen * m   // every size is measured in `k`
        let rock = 0x5A5554, light = 0x858080, dim = 0x3E3A3A, fire = 0x35C92B, hot = 0xB9FF3A, white = 0xF6FFD2, dark = 0x1E1B1C, line: Float = 1.1
        let floor_ = Creature.foot, over = (1 - way * way) * Self.vault, base = floor_ - SIMD2(0, over), heave = abs(sin(tug)), glow = 0.88 + 0.12 * sin(time * 5)
        let bob = abs(sin(phase)) * 1.5 * step + sin(time * 3) * 0.35, shut = time.truncatingRemainder(dividingBy: 3.7) < 0.13
        var out: [Piece] = []
        /// x: towards the knob, z: up. The feet stay, the body leans into it, the head a little more.
        func at(_ x: Float, _ z: Float) -> SIMD2<Float> { base + SIMD2(way * x * m * (0.55 + 0.45 * risen), -z * k) }
        let lean = toil * (7 + 4.5 * heave) + 1.5, shake = toil * heave * sin(time * 46) * 0.35
        func up(_ x: Float, _ z: Float) -> SIMD2<Float> { at(x + lean * min(z / 24, 1.7) + shake, z + bob - (1 + 2.2 * heave * toil) * min(z / 20, 1.3)) }
        func stone(_ p: [(Float, Float)], _ r: Float, _ hex: Int, _ line: Float = 0, part: Float = 0) { out.append(Piece(p.map { up($0.0, $0.1) }, r * k, hex, line: line * k, part: line > 0 ? part : 0)) }
        func ball(_ c: SIMD2<Float>, _ r: Float, _ hex: Int, _ line: Float = 0, part: Float = 0) { out.append(Piece([c, c], r * k, hex, line: line * k, part: part)) }
        /// One lick of fire: broad at its root, bent outwards and up again, with a slow wave that runs to its tip. Three of them, one in the other,
        /// from green to nearly white; all of the green ones are painted first, so that they melt into one fire.
        var flames: [[Piece]] = [[], [], []]
        func lick(_ root: SIMD2<Float>, _ side: Float, _ wide: Float, _ tall: Float, _ n: Float) {
            let breath = 0.94 + 0.06 * sin(time * 2.6 + n * 1.7)
            for (tone, (w, h, hex)) in [(Float(1), Float(1), fire), (0.72, 0.8, 0x8FEF35), (0.44, 0.6, 0xEBFF7C)].enumerated() {
                func middle(_ u: Float) -> SIMD2<Float> {
                    let v = u * h, bend = side * (1.5 * v - 0.9 * v * v), wave = 0.18 * pow(v, 1.4) * sin(time * 3.4 - 3.6 * v + n * 2.1)
                    return root + SIMD2(way * bend * wide * k + (wave - way * step * 0.22 * v * v) * tall * k, -v * tall * breath * k)
                }
                func half(_ u: Float) -> Float { wide * w * pow(max(1 - u, 0), 0.8) * (1 + 0.45 * sin(.pi * min(u * 1.25, 1))) * k }
                let steps: [Float] = [0, 0.14, 0.3, 0.46, 0.62, 0.78, 0.91]
                let low = SIMD2<Float>(0, wide * w * 0.5) * k
                let left = steps.map { middle($0) - SIMD2(half($0), 0) }, right = steps.reversed().map { middle($0) + SIMD2(half($0), 0) }
                flames[tone].append(Piece([middle(0) + low] + left + [middle(1)] + right, 0.25 * k, hex, line: tone == 0 ? 0.05 : 0, part: tone == 0 ? 51 : 0))
            }
        }

        let knob = floor_ + (self.knob - ground)

        // The ground glows where it came out; hardly while it walks along.
        let open = k * (1 - 0.75 * step) * abs(way) * 1.1
        for (wide, hex, line) in [(18, dark, 0.8), (15.5, fire, 0), (11, hot, 0)] as [(Float, Int, Float)] {
            out.append(Piece((0..<12).map { i in let a = Float(i) * .pi / 6, w = wide * open * (i % 2 == 0 ? 1.06 : 0.86); return floor_ + SIMD2(cos(a) * w, sin(a) * w * 0.3) }, 0.4, hex, line: line * open, part: line > 0 ? 50 : 0))
        }

        // A low, quiet fire behind its head, highest in the middle, and a smaller one on each shoulder.
        for (x, z, side, wide, tall, n) in [(-10.5, 37, -0.9, 4, 13, 1), (10.5, 37, 0.9, 4, 13, 2), (-6.5, 42, -0.6, 4.6, 15, 3), (7, 42, 0.65, 4.4, 13.5, 4), (0.8, 44, 0.4, 5.6, 18, 5),
                                            (-15.5, 27, -0.5, 2.8, 9.5, 6), (-12, 28, 0.3, 2.2, 7, 7), (15.5, 27, 0.5, 2.8, 9.5, 8), (12, 28, -0.3, 2.2, 7, 9)] as [(Float, Float, Float, Float, Float, Float)] { lick(up(x, z), side, wide, tall, n) }
        for (tone, (r, hex)) in [(Float(12.4), fire), (11.5, 0x8FEF35), (10.6, 0xEBFF7C)].enumerated() { out.append(Piece([up(0, 38.6), up(0, 38.6)], r * k, hex, line: tone == 0 ? 0.05 : 0)); out += flames[tone]
            if tone == 0 { out += flames[0].map { var p = $0; p.more.w = 0; p.place.w = 0; return p } }   // once more without the line that gives them the white edge
        }

        // Thick legs: a thigh, fire at the knee, a boot of rock with three toes.
        for s: Float in [-1, 1] {
            let ph = phase + (s > 0 ? 0 : .pi), foot = at(s * 9 - toil * 5 + cos(ph) * 4 * step, 2.6 + max(0, -sin(ph)) * 3.5 * step), knee = foot + SIMD2(0, -4.6 * k)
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
        let hold = 0.6 * heave
        for (shoulder, place, d, part) in [(up(-12, 20), SIMD2(-way * 7, 5), SIMD2(way * 0.97, 0.24), 56), (up(14.5, 21), SIMD2(-way * 6, -5.5), SIMD2(way * 0.9, 0.44), 57)] as [(SIMD2<Float>, SIMD2<Float>, SIMD2<Float>, Float)] {
            let hand = shoulder + (knob + place - shoulder) * risen, n = SIMD2(-d.y * way, abs(d.x))
            for t: Float in [1, -1, 0] {   // three fingers over the knob, closing with every shove
                let root = hand + (d * 2.4 + n * t * 3.7) * k, joint = root + (d * (3.4 + (t == 0 ? 0.8 : 0)) + n * t * 0.9) * k
                finger(root, joint, joint + (d * (5.6 - hold) + n * (1 - t * (1.4 + hold))) * k)
            }
            arm(shoulder, hand, part)
        }

        // The head: round, bald and too big for it.
        let to = knob - up(1, 37), look = to / max(simd_length(to), 1) * 1.1 * k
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

        return out
    }
}
