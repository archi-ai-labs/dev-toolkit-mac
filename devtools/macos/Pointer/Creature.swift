import CoreGraphics
import Foundation
import simd

/// The animal that lives beside the pointer: how it moves, without drawing it (Creature.metal does) and without knowing the Mac.
/// Points, y down, z towards the viewer. The real pointer stays the system's own, so aiming is never late; only the body follows.
struct Creature {
    enum Kind: String, CaseIterable { case octopus, cat }

    /// What the pointer does. `text`: over something to read or write, so the animal goes faint.
    /// `room`: which way there is space for the body, -1 near the right or the lower edge of the screen.
    struct Input { var at: SIMD2<Float>; var pressed = false; var waiting = false; var text = false; var room = SIMD2<Float>(1, 1) }

    /// One round bone: two balls and everything between them. Same layout as in Creature.metal.
    struct Bone {
        var a: SIMD4<Float>, b: SIMD4<Float>       // x, y, z, radius
        var colour: SIMD4<Float>                   // and how much it covers
        var skin: SIMD4<Float>                     // stripes, suckers, fur, gloss
    }

    let kind: Kind
    private(set) var body: SIMD2<Float>
    private(set) var speed = SIMD2<Float>.zero
    private(set) var time: Float = 0
    /// Seconds since the pointer last did anything.
    private(set) var idle: Float = 0
    /// 1 right after a click, falling to 0.
    private(set) var tap: Float = 0
    private(set) var hold: Float = 0, wait: Float = 0, sleep: Float = 0, faint: Float = 0
    private(set) var seen: Float = 0
    private var target: SIMD2<Float>, was = Input(at: .zero)
    private var side: Float = -1, sit: Float = 1, stride: Float = 0
    private var feet: [(at: SIMD2<Float>, goal: SIMD2<Float>)] = []
    private var tail: [SIMD2<Float>] = []
    private var marks: [(at: SIMD2<Float>, age: Float)] = []

    /// How large one of its points is on the screen: big enough to see it live, small enough to leave the page readable.
    static func size(_ kind: Kind) -> CGFloat { kind == .octopus ? 0.78 : 0.95 }
    static let sleepAfter: Float = 9, goneAfter: Float = 25
    static let reach: Float = 95   // the body is never farther from the pointer than this

    init(_ kind: Kind, at: SIMD2<Float>) {
        self.kind = kind; target = at; was.at = at
        body = at + SIMD2(kind == .cat ? 34 : 24, 26)
    }

    /// Nothing moves any more: no need to draw until the pointer does something.
    var still: Bool { seen < 0.01 && idle > Self.goneAfter }

    // MARK: Moving

    mutating func step(_ dt: Float, _ input: Input) {
        let dt = min(max(dt, 0.001), 0.05)
        time += dt
        let moved = simd_distance(input.at, was.at) > 0.5
        if moved || input.pressed || input.waiting { idle = 0 } else { idle += dt }
        if input.pressed && !was.pressed { tap = 1; marks.append((input.at, 0)); if marks.count > 5 { marks.removeFirst() } }
        was = input; target = input.at
        func ease(_ v: inout Float, _ to: Float, _ rate: Float) { v += (to - v) * (1 - exp(-rate * dt)) }
        tap = max(0, tap - dt * 2.8)
        ease(&hold, input.pressed ? 1 : 0, 14); ease(&wait, input.waiting ? 1 : 0, 7)
        ease(&sleep, idle > Self.sleepAfter ? 1 : 0, idle > Self.sleepAfter ? 1.5 : 12)
        ease(&faint, input.text ? 1 : 0, 6)
        ease(&seen, idle > Self.goneAfter ? 0 : 1, idle > Self.goneAfter ? 2 : 10)
        marks = marks.map { ($0.at, $0.age + dt * 1.5) }.filter { $0.age < 1 }
        if kind == .cat { stepCat(dt) } else { stepOctopus(dt) }
        // However fast the hand is, the body stays near.
        let away = body - target, d = simd_length(away)
        if d > Self.reach {
            let pull = target + away / d * Self.reach - body
            body += pull
            for i in feet.indices {
                let far = feet[i].at - body, l = simd_length(far)
                if l > 52 { feet[i].at = body + far / l * 52 }
            }
        }
    }

    private mutating func stepOctopus(_ dt: Float) {
        let goal = target + SIMD2(22, 27) * was.room
        speed += ((goal - body) * 130 - speed * 15) * dt
        body += speed * dt
        for i in 0..<7 {
            let a = -0.15 + Float(i) / 6 * 3.45
            var home = body + SIMD2(cos(a) * 33, 9 + sin(a) * 24) + speed * 0.045
            if wait > 0.05 {   // while waiting its arms turn like a wheel
                let w = time * 4 + Float(i) / 7 * 2 * .pi
                home += (body + SIMD2(cos(w) * 31, 5 + sin(w) * 27) - home) * wait
            }
            if feet.count <= i { feet.append((home, home)) }
            // An arm holds its spot until the body has gone too far, then reaches for a new one.
            if simd_distance(feet[i].goal, home) > (wait > 0.05 ? 0 : 15 + Float(i * 5 % 7) * 2) { feet[i].goal = home }
            feet[i].at += (feet[i].goal - feet[i].at) * (1 - exp(-17 * dt))
            let far = feet[i].at - body, l = simd_length(far)
            if l > 52 { feet[i].at = body + far / l * 52 }
        }
    }

    private mutating func stepCat(_ dt: Float) {
        var goal = target + SIMD2(was.room.x < 0 ? -34 : body.x > target.x ? 34 : -28, 22 * was.room.y)
        if wait > 0.3 { goal = target + SIMD2(cos(time * 4.6) * 34, 14 + sin(time * 4.6) * 20) }   // runs after its own tail
        let way = goal - body, d = simd_length(way)
        let want: SIMD2<Float> = d > 5 ? way / d * min(d * 7.5, 1500) : .zero
        speed += (want - speed) * (1 - exp(-16 * dt))
        body += speed * dt
        let pace = simd_length(speed)
        stride += min(pace, 420) * dt * 0.115
        if abs(speed.x) > 14 { side += ((speed.x > 0 ? 1 : -1) - side) * (1 - exp(-15 * dt)) }
        let sits: Float = pace < 22 && d < 12 && wait < 0.3 ? 1 : 0
        sit += (sits - sit) * (1 - exp(-(sits > 0 ? 9 : 22) * dt))
    }

    // MARK: Bones

    /// A little more than the space it can ever need, around `body`.
    static let side: CGFloat = 270

    /// All its bones, far ones first, around the middle of its own square.
    func bones() -> [Bone] {
        var out: [Bone] = []
        for m in marks where simd_length(m.at - body) < 100 { mark(&out, m.at - body, m.age) }
        if kind == .cat { cat(&out) } else { octopus(&out) }
        return out
    }
    /// How strongly it is drawn.
    var strength: Float { seen * (1 - 0.68 * faint) }
    /// Eyes: shut in sleep, a blink now and then, tight for a moment at a click.
    private var lids: Float { max(sleep, tap > 0.72 ? 0.8 : 0, time.truncatingRemainder(dividingBy: 4.3) < 0.13 ? 1 : 0) }

    private static func rgb(_ hex: Int, _ a: Float = 1) -> SIMD4<Float> { SIMD4(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255), 255 * a) / 255 }
    private func add(_ out: inout [Bone], _ a: SIMD3<Float>, _ ra: Float, _ b: SIMD3<Float>? = nil, _ rb: Float? = nil, _ colour: SIMD4<Float>, _ skin: SIMD4<Float> = .zero) {
        out.append(Bone(a: SIMD4(a, ra), b: SIMD4(b ?? a, rb ?? ra), colour: colour, skin: skin))
    }
    private func chain(_ out: inout [Bone], _ p: [SIMD3<Float>], _ r0: Float, _ r1: Float, _ c0: SIMD4<Float>, _ c1: SIMD4<Float>, _ skin: SIMD4<Float>) {
        for i in 1..<p.count {
            let t = Float(i - 1) / Float(p.count - 1), u = Float(i) / Float(p.count - 1)
            add(&out, p[i - 1], r0 + (r1 - r0) * t, p[i], r0 + (r1 - r0) * u, c0 + (c1 - c0) * u, skin)
        }
    }
    private func curve(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>, _ n: Int) -> [SIMD3<Float>] {
        (0...n).map { i in let t = Float(i) / Float(n), u = 1 - t; return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t) }
    }

    /// What a click leaves for a moment: drops of ink, or the print of a paw.
    private func mark(_ out: inout [Bone], _ p: SIMD2<Float>, _ age: Float) {
        let fade = (1 - age) * (1 - age)
        if kind == .octopus {
            for i in 0..<9 {
                let a = Float(i) / 9 * 2 * .pi + 0.3, far = 6 + (1 - fade) * (17 + Float(i * 5 % 4) * 3)
                add(&out, SIMD3(p.x + cos(a) * far, p.y + sin(a) * far, -40), 1.1 + 2.2 * fade, nil, nil, Self.rgb(0x5A2E9E, min(1, fade * 1.5)), SIMD4(0, 0, 0, 1))
            }
        } else {
            let c = Self.rgb(0xD9712A, min(1, fade * 1.6)), q = SIMD2(p.x + 1, p.y + 3)
            add(&out, SIMD3(q.x - 1.4, q.y + 3, -40), 3.1, SIMD3(q.x + 1.4, q.y + 3, -40), 3.1, c)
            for (x, y) in [(-5.4, -0.8), (-2, -4), (2, -4), (5.4, -0.8)] as [(Float, Float)] { add(&out, SIMD3(q.x + x, q.y + y, -40), 1.7, nil, nil, c) }
        }
    }

    private func octopus(_ out: inout [Bone]) {
        let deep = Self.rgb(0x7A3FC4), light = Self.rgb(0xC58BF0), skin = SIMD4<Float>(0, 1, 0, 1)
        let tip = target - body, v = simd_clamp(speed * 0.02, SIMD2(repeating: -14), SIMD2(repeating: 14)), breath = sin(time * (sleep > 0.5 ? 1.6 : 2.6)) * 0.5
        let press = tap * tap * 3 + hold * 2.5
        let hip = SIMD3<Float>(0, 5 + press * 0.6, 0)
        let order = [0, 6, 1, 5, 2, 4, 3]   // those in front come last
        for i in order where i < feet.count {
            let f = feet[i].at - body, a = -0.15 + Float(i) / 6 * 3.45, z: Float = -14 + sin(a) * 15
            let wave = sin(time * 2.4 + Float(i) * 1.7) * (2.5 - 1.8 * sleep), out2 = f.x >= 0 ? Float(1) : -1
            let end = SIMD3(f.x, f.y, z)
            var line = curve(hip + SIMD3(cos(a) * 7, sin(a) * 3, z * 0.4), SIMD3(cos(a) * 21, 7 + sin(a) * 8 + wave, z), SIMD3(f.x + wave, f.y - 7, z + 2), end, 8)
            // The end curls up.
            let curl = 3.4 + wave * 0.4
            line += [end + SIMD3(out2 * curl * 0.7, 0.7, 0.5), end + SIMD3(out2 * curl * 1.25, 0.2, 1), end + SIMD3(out2 * curl * 1.6, -1.5, 1.5), end + SIMD3(out2 * curl * 1.45, -3.2, 2), end + SIMD3(out2 * curl * 0.9, -3.8, 2.5)]
            chain(&out, line, 5.4, 1.1, deep, light, skin)
        }
        // The arm that holds the pointer. It lets go when the pointer rushes off.
        let grip = curve(hip + SIMD3(-7, 1, 6), SIMD3(-17, 9, 9), SIMD3(tip.x + 4, tip.y + 24, 9), SIMD3(tip.x + 8 - hold * 2, tip.y + 15 - hold * 3, 9), 9)
        chain(&out, grip, 5.2, 1.7, deep, light, skin)
        // The mantle leans away from where it goes.
        let top = SIMD3<Float>(-v.x * 0.9 + 2.5, -14 - breath + press - abs(v.y) * 0.1 + sleep * 3, -1)
        add(&out, SIMD3(0, 1 + press * 0.7, 3), 10.2 + press * 0.4, top, 14.6 + breath * 0.4 + press * 0.3, Self.rgb(0x9A5BDD), SIMD4(0, 0, 0, 1))
        for (x, y, r) in [(6.0, -9.0, 1.8), (1.0, -13.5, 1.3), (9.0, -3.5, 1.1), (-7.0, -8.0, 1.2)] as [(Float, Float, Float)] {   // spots
            add(&out, top + SIMD3(x, y + 9, 10.6 - abs(x) * 0.4), r, nil, nil, Self.rgb(0xE3BFFF), SIMD4(0, 0, 0, 1))
        }
        eyes(&out, middle: SIMD3(-v.x * 0.15, 0.5 + press, 13), apart: 5.8, size: 3.9, white: Self.rgb(0xFFF9EC), pupil: Self.rgb(0x1C1030), lid: Self.rgb(0x8A4CCF), tip)
    }

    private func eyes(_ out: inout [Bone], middle m: SIMD3<Float>, apart: Float, size: Float, white: SIMD4<Float>, pupil: SIMD4<Float>, lid: SIMD4<Float>, _ to: SIMD2<Float>) {
        let l = max(simd_length(to), 1), look = to / l * min(l / 40, 1) * size * 0.3
        for s: Float in [-1, 1] {
            let e = m + SIMD3(s * apart, 0, 0)
            if lids > 0.6 {
                add(&out, e + SIMD3(0, 0, -1), size, nil, nil, lid, SIMD4(0, 0, 0, 0.4))
                add(&out, e + SIMD3(-size * 0.6, 0.6, size), 0.6, e + SIMD3(size * 0.6, 0.6, size), 0.6, pupil)
            } else {
                add(&out, e, size, nil, nil, white, SIMD4(0, 0, 0, 1))
                add(&out, e + SIMD3(look.x, look.y - 0.4, size), size * 0.55, e + SIMD3(look.x, look.y + 0.4, size), size * 0.55, pupil, SIMD4(0, 0, 0, 1))
                add(&out, e + SIMD3(look.x - size * 0.2, look.y - size * 0.32, size * 1.9), size * 0.18, nil, nil, SIMD4(1, 1, 1, 1))
            }
        }
    }

    /// Two poses with the same bones, walking (seen from the side) and sitting, and everything between them.
    private func cat(_ out: inout [Bone]) {
        let coat = Self.rgb(0xF0953F), dark = Self.rgb(0xD9742A), cream = Self.rgb(0xFFF0DA), fur = SIMD4<Float>(0, 0, 1, 0), striped = SIMD4<Float>(1, 0, 1, 0)
        let tip = target - body, s = side, gallop = min(simd_length(speed) / 260, 1), up = abs(sin(stride)) * 3 * gallop * (1 - sit)
        let breath = sin(time * (sleep > 0.5 ? 1.7 : 2.8)) * 0.35, low = sleep * 5 * sit
        func pose(_ walk: SIMD3<Float>, _ sits: SIMD3<Float>) -> SIMD3<Float> {
            let w = SIMD3(walk.x * s, walk.y - up, walk.z), q = SIMD3(sits.x, sits.y + low, sits.z)
            return w + (q - w) * sit
        }
        // Tail: sways while it sits, streams behind while it runs.
        let sway = sin(time * (1.8 + wait * 4)) * (5 - 3 * sleep)
        let t0 = pose(SIMD3(-15, 0, -4), SIMD3(8, 19, -10)), t1 = pose(SIMD3(-25, 1, -5), SIMD3(22, 24, -9))
        let t2 = pose(SIMD3(-31, -6 + sway * 0.5, -5), SIMD3(27 + sway * 0.4, 12, -7)), t3 = pose(SIMD3(-36, -17 + sway, -5), SIMD3(20 + sway * 1.3, 2, -6))
        chain(&out, curve(t0, t1, t2, t3, 9), 3.6, 2.5, coat, dark, striped)
        // Legs: far side first. While it sits the front ones stand together and the back ones fold beside the body.
        let swing = 10 * max(gallop, 0.35)
        let legs: [(x: Float, phase: Float, z: Float)] = [(-10, 0.6, -7), (9, 3.6, -7), (-12, 0, 5), (11, 3, 5)]
        for (i, leg) in legs.enumerated() {
            let k = sin(stride * 2 + leg.phase) * swing, lift = max(0, cos(stride * 2 + leg.phase)) * 5 * gallop, back = leg.x < 0, near = leg.z > 0
            let at: Float = near ? -1 : 1
            let hip = pose(SIMD3(leg.x, 5, leg.z), back ? SIMD3(at * 7, 17, -3) : SIMD3(at * 3.6, 12, 5))
            let knee = pose(SIMD3(leg.x + k * 0.35 + (back ? -2 : 1), 11, leg.z), back ? SIMD3(at * 11, 22, 0) : SIMD3(at * 3.8, 19, 7))
            var foot = pose(SIMD3(leg.x + k, 19 + up - lift, leg.z), back ? SIMD3(at * 9.5, 26.5, 5) : SIMD3(at * 3.8, 26 - low, 8))
            if i == 3, tap + hold > 0.02 {   // the near front paw pats the pointer
                let far = tip - SIMD2(hip.x, hip.y), l = max(simd_length(far), 1), touch = SIMD2(hip.x, hip.y) + far / l * min(l, 38)
                let pat: Float = min(1, max(hold, sin(min(tap * 1.6, 1) * Float.pi / 2))), there = SIMD3<Float>(touch.x + 4, touch.y + 9, 20)
                foot += (there - foot) * pat
            }
            add(&out, hip, back ? 5.6 : 4, knee, 3.4, coat, fur)
            add(&out, knee, 3.4, foot, 3, coat, fur)
            add(&out, foot + SIMD3(0, 0, 1), 3.3, foot + SIMD3((1 - sit) * s * 2, 0.4, 1), 3, cream, fur)
        }
        // Trunk and chest.
        add(&out, pose(SIMD3(-11, 0, 0), SIMD3(0, 18, -2)), 8 + breath + sit * 2.4, pose(SIMD3(10, -0.5, 1), SIMD3(0, 5, 0)), 7.4 + breath, coat, striped)
        add(&out, pose(SIMD3(9, 4, 3), SIMD3(0, 9, 5)), 5, pose(SIMD3(0, 5, 3), SIMD3(0, 17, 5)), 4.4, cream, fur)
        // Head: turned to the pointer.
        let l = max(simd_length(tip), 1), turn = tip / l * min(l / 60, 1) * (1 - sleep), nod = tap * 1.5
        let head = pose(SIMD3(19, -9, 9), SIMD3(-1, -8, 9)) + SIMD3(turn.x * 1.5, turn.y + nod, 0)
        for e: Float in [-1, 1] {
            let flick = sin(time * 17) * (time.truncatingRemainder(dividingBy: 5.1) < 0.25 ? 1 : 0)
            add(&out, head + SIMD3(e * 6.6, -6, -2), 4, head + SIMD3(e * (8.9 + flick) , -14.2 + sleep * 1.5, -2), 0.9, coat, fur)
            add(&out, head + SIMD3(e * 6.8, -6.6, 1.4), 2.4, head + SIMD3(e * (8.5 + flick), -11.8 + sleep * 1.5, 0.6), 0.6, Self.rgb(0xF6A3A0))
        }
        add(&out, head + SIMD3(-2.4, 0, 0), 9.6, head + SIMD3(2.4, 0, 0), 9.6, coat, fur)
        for x: Float in [-3, 0, 3] { add(&out, head + SIMD3(x * 0.9, -8.6, 5.6), 0.8, head + SIMD3(x, -5 - abs(x) * 0.25, 8.9), 0.7, Self.rgb(0xB9551A)) }
        let nose = head + SIMD3(turn.x * 2, 3.4 + turn.y, 8.6)
        for e: Float in [-1, 1] { add(&out, nose + SIMD3(e * 2.2, 1, -1), 3.1, nil, nil, cream, fur) }
        add(&out, nose + SIMD3(-0.7, -1.2, 2.6), 0.9, nose + SIMD3(0.7, -1.2, 2.6), 0.9, Self.rgb(0xE8707F), SIMD4(0, 0, 0, 1))
        for e: Float in [-1, 1] { for d: Float in [-1, 1] { add(&out, nose + SIMD3(e * 4, 0.8 + d * 0.8, 1), 0.32, nose + SIMD3(e * 13, d * 2.2, -1), 0.18, Self.rgb(0xFFFFFF, 0.85)) } }
        eyes(&out, middle: head + SIMD3(turn.x * 2, -0.6 + turn.y, 8.6), apart: 4.9, size: 2.9, white: Self.rgb(0xC8E07A), pupil: Self.rgb(0x17110B), lid: coat, tip)
    }
}
