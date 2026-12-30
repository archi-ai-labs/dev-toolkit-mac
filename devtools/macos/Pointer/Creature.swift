import CoreGraphics
import Foundation
import simd

/// The cat that lives beside the pointer: a small solid body of balls and bones that turns, stretches, steps and swings its tail
/// without a jump, worked out here and drawn flat by Creature.metal. Knows nothing about the Mac. Points, y down. The real pointer
/// stays the system's own, so aiming is never late; only the cat follows.
///
/// Its own space: f forward, s sideways, z up from the ground. Seen from in front and a little above, so what is nearer to the
/// viewer is lower on the screen: x = X, y = 0.6 D - z, where X and D are f and s turned by the way it looks (0 right, 90° to the viewer).
struct Creature {
    /// `scrolled`: how far since the last time, in points, less than 0 on the way down a page.
    /// `knob`: the middle of the knob, while what is dragged is a slider or a scroll bar.
    struct Input { var at: SIMD2<Float>; var pressed = false; var knob: SIMD2<Float>?; var scrolled: Float = 0; var louder = false; var waiting = false; var text = false; var link = false }

    /// Two balls and everything between them. Same layout as in Creature.metal.
    struct Bone { var a: SIMD4<Float>, b: SIMD4<Float>; var skin: SIMD4<Float> }   // x, y, depth, radius; skin: how softly it melts in, whether it is the head
    /// Something flat on the head: an eye or the mouth.
    struct Spot { var place: SIMD4<Float>, way: SIMD4<Float>, look: SIMD4<Float> }  // x, y, radius, how much is seen; its lean, kind; glad, shut, turning, angle

    enum Kind: String, CaseIterable { case cat, robot, archi }
    var kind = Kind.cat
    enum Doing { case rest, sit, sleep, go, pat, carry, dizzy, roll, call, wait }

    /// The spot on the ground between its feet.
    private(set) var body: SIMD2<Float>
    private(set) var speed = SIMD2<Float>.zero
    private(set) var clicks = 0
    private(set) var idle: Float = 0
    private(set) var doing = Doing.rest
    /// The way it looks: head first, then chest, then hips.
    private(set) var head: Float, chest: Float, hips: Float
    /// How long it is: 1 at rest, more in a hurry.
    private(set) var length: Float = 1
    /// Makes room for what is under the pointer: when the hand slows down, stops or is on something to click, it steps farther away and turns faint.
    var yields = false
    private(set) var shy: Float = 0
    private var aside = false, slowFor: Float = 0, asideAt = SIMD2<Float>.zero
    /// 0...1: how dizzy it is, from a hand that goes round and round.
    private(set) var dizzy: Float = 0
    private(set) var reeling: Float = 0
    /// Archi does not reel: it roars, and then strikes the pointer with lightning. How often it did, and when in its anger.
    private(set) var strikes = 0
    static let strikeAt: Float = 1.7
    /// Which arm Archi points with: less than 0 the one on the left of the picture. Changes only when the pointer is clearly on the other side.
    private(set) var arm: Float = 0.3
    private var armTo: Float = 0.3
    /// 0...1: how much it sweats from hauling the chain; dries slowly.
    private(set) var sweat: Float = 0
    /// Archi while a slider is dragged: stands where it is and orders the golem (CreatureGolem.swift) about. How far it is into that
    /// (0...1), and the side it points to: it lowers its arm before it changes sides.
    private(set) var orders: Float = 0, ordersWay: Float = 1
    /// Archi's throne, worked out once (CreatureArchi.swift).
    let kept = Kept()
    private var leash = Self.reach
    private(set) var wound: Float = 0
    /// Archi strikes at a click: seconds left of that. It steps back for it, or there is no room to see the bolt.
    private(set) var striking: Float = 0
    private var handWay = SIMD2<Float>.zero, handWas: SIMD2<Float>?
    static let turnsToReel: Float = 3, reelTime: Float = 3.2
    /// How often it called of its own accord, which can be heard: twice when it is stroked (the hand goes quickly to and fro), once when
    /// the hand comes back after a long rest, and once in a long while. Not more than one of the last two in `quiet` seconds.
    private(set) var calls = 0
    private var owed = 0, sinceCall: Float = 2, wave: Float = 0, waveWay: Float = 0, turnsOfHand: [Float] = [], xWas: Float?
    static let quiet: Float = 120, awhile: Float = 600
    /// 0...1 while it says meow, with a swell in the middle.
    private(set) var call: Float = 0

    private(set) var lengthSpeed: Float = 0, time: Float = 0, phase: Float = 0, step: Float = 0, going = false, was: Input
    private(set) var sit: Float = 0, lie: Float = 0, pat: Float = 0, carry: Float = 0, roll: Float = 0, wait: Float = 0
    private(set) var patting: Float = 0, rolling: Float = 0, calling: Float = 0, pressedAt = SIMD2<Float>.zero, carries = false
    private(set) var tail: [Float]                       // the way each piece points, every one after the one before
    private(set) var blown: [Float]                       // how far each piece is blown back, every one after the one before
    /// A ball that rolls while the hand scrolls: which way (1 down the page), how fast, how far round, and from where beside the pointer.
    private(set) var rollWay: Float = 1, rollSpeed: Float = 0, spin: Float = 0, spinRate: Float = 0, shift: Float = 0, home = SIMD2<Float>.zero, side: Float = -1
    private(set) var hand = SIMD2<Float>.zero             // the pointer on the ground, as the paws follow it
    private(set) var turnRate: Float = 0, glance: Float = 0.4   // how much farther than the body the head turns to the viewer

    static let sitAfter: Float = 2.5, sleepAfter: Float = 9, goneAfter: Float = 25
    static let ball: Float = 15.5
    static let patTime: Float = 0.42, strikeTime: Float = 0.62
    static let reach: Float = 120                    // never farther from the pointer than this
    static let side: CGFloat = 176                  // the square it is drawn in; the ground spot is at `foot`
    static let foot = SIMD2<Float>(88, 108)

    init(at: SIMD2<Float>, kind: Kind = .cat) {
        self.kind = kind
        body = at + SIMD2(30, -2); was = Input(at: at)
        head = 2.6; chest = 2.6; hips = 2.6; tail = Array(repeating: 2.6, count: 9); blown = Array(repeating: 0, count: 9)
    }

    var gone: Bool { idle > Self.goneAfter }
    var strength: Float { gone ? 0 : min(was.text ? 0.3 : 1, 1 - 0.88 * shy * (1 - 0.5 * pat) * (was.link ? 1 : 1 - 0.8 * lie)) }
    /// Pictures a second it needs: as many as the screen has while anything but the tail moves, few for the tail alone, none once gone.
    /// Asleep enough to breathe evenly: that is all there is to see then, and it is gone in a quarter of a minute.
    var pace: Float {
        if gone { return 0 }
        let settled = !going && simd_length(speed) < 3 && doing != .pat && doing != .carry && doing != .dizzy && doing != .roll && spin == 0 && orders == 0 && doing != .call && abs(turnRate) < 0.05 && abs(length - 1) < 0.01 && blown.allSatisfy { $0 < 0.02 }
            && [sit, lie, pat, carry, roll, wait, dizzy, shy].allSatisfy { $0 < 0.01 || $0 > 0.99 }
        return !settled ? 120 : lie > 0.5 ? 60 : 20   // the tail goes about a pixel in a picture
    }

    /// Nothing but its tail and its breath would move now.
    var holds: Bool { pace > 0 && pace < 120 && sweat == 0 && !was.waiting }
    /// Seconds until it does something else if the hand stays still: turns round, sits down, sleeps, is gone.
    var changesIn: Float? { [0.4, Self.sitAfter, Self.sleepAfter, Self.goneAfter].first { $0 >= idle }.map { $0 - idle } }

    // MARK: Moving

    mutating func step(_ dt: Float, _ input: Input) {
        if simd_distance(input.at, was.at) > 0.5 || input.pressed || input.scrolled != 0 || input.louder || input.waiting {
            if gone, sinceCall > Self.quiet, owed == 0 { owed = 1 }
            idle = 0
        } else { idle += dt }
        if input.pressed && !was.pressed { clicks += 1; patting = Self.patTime; pressedAt = input.at; if kind == .archi, reeling == 0 { striking = Self.strikeTime } }
        if input.scrolled != 0 {
            if roll < 0.05 && spin == 0 { home = body - input.at; side = cos(head) < 0 ? -1 : 1; shift = 0 }
            rolling = 0.3; rollWay = input.scrolled < 0 ? 1 : -1; rollSpeed = min(15, 6 + abs(input.scrolled) / max(dt, 0.004) * 0.006) * (kind == .archi ? 0.5 : 1)   // the chain is heavy
        }
        if input.louder { calling = calling > 0 ? max(calling, 0.7) : 1.2 }
        carries = input.pressed && (carries || simd_distance(input.at, pressedAt) > 6)
        let from = was.at; was = input
        var left = min(max(dt, 0.001), 0.1); let whole = left
        while left > 0 {   // small even steps, whatever the screen does
            let h = min(left, 1 / 120); left -= h
            move(h, at: from + (input.at - from) * (1 - left / whole))
        }
    }

    private static func turn(_ from: Float, _ to: Float) -> Float { let d = (to - from).truncatingRemainder(dividingBy: 2 * .pi); return d > .pi ? d - 2 * .pi : d < -.pi ? d + 2 * .pi : d }
    private func eased(_ v: Float, _ to: Float, _ rate: Float, _ dt: Float) -> Float { v + (to - v) * (1 - exp(-rate * dt)) }

    private mutating func move(_ dt: Float, at: SIMD2<Float>) {
        time += dt; patting = max(0, patting - dt); striking = max(0, striking - dt); rolling = max(0, rolling - dt); calling = max(0, calling - dt)

        let commands = kind == .archi && was.pressed && was.knob != nil
        if commands || orders > 0 {
            let side: Float = commands ? (was.knob!.x < body.x - 6 ? -1 : was.knob!.x > body.x + 6 ? 1 : ordersWay) : ordersWay
            orders = commands && side == ordersWay ? min(1, orders + dt / 0.3) : max(0, orders - dt / 0.22)
            if orders == 0 { ordersWay = side }
        }

        // Its own calls.
        sinceCall += dt
        wave += ((at.x - (xWas ?? at.x)) / dt - wave) * (1 - exp(-45 * dt)); xWas = at.x
        if abs(wave) > 350, wave * waveWay <= 0 { waveWay = wave > 0 ? 1 : -1; turnsOfHand = turnsOfHand.filter { time - $0 < 0.9 } + [time] }
        if turnsOfHand.count >= 5 { turnsOfHand = []; if !was.pressed, sinceCall > 1.5 { owed = 2 } }
        if sinceCall > Self.awhile, idle < 1, owed == 0 { owed = 1 }
        if owed > 0, calling == 0 { owed -= 1; calls += 1; calling = 0.9; sinceCall = 0 }

        // Goes the hand round and round? Only a steady curve counts; going back unwinds it, a rest lets it fade.
        let handWent = (at - (handWas ?? at)) / dt, wayBefore = handWay; handWas = at
        handWay += (handWent - handWay) * (1 - exp(-30 * dt))
        if simd_length(handWay) > 150, simd_length(wayBefore) > 150 { let d = Self.turn(atan2(wayBefore.y, wayBefore.x), atan2(handWay.y, handWay.x)); if abs(d) < 0.5 { wound += d }; wound *= exp(-0.12 * dt) } else { wound *= exp(-2.5 * dt) }
        let reeled = reeling; reeling = max(0, reeling - dt)
        if kind == .archi, reeled > Self.strikeAt, reeling <= Self.strikeAt, !carries, !commands { strikes += 1 }
        sweat = eased(sweat, rolling > 0 ? 1 : 0, rolling > 0 ? 1.6 : 0.8, dt); if rolling == 0, sweat < 0.02 { sweat = 0 }
        if reeling > 0 || was.pressed { wound = 0 } else if abs(wound) > Self.turnsToReel * 2 * .pi { wound = 0; reeling = Self.reelTime; if kind == .archi { owed = 0; calls += 1; calling = 1.2; sinceCall = 0 } }
        dizzy = eased(dizzy, reeling > 0 && roll < 0.05 ? 1 : 0, 7, dt); if reeling == 0, dizzy < 0.005 { dizzy = 0 }

        if abs(at.x - body.x) > 8 { armTo = at.x > body.x ? 0.3 : -0.3 }
        arm += min(max(armTo - arm, -5 * dt), 5 * dt)

        // Aside or not: a short slow moment is enough; only a quick or a long way brings it back, so it does not come and go between two buttons.
        slowFor = simd_length(handWay) < 90 ? slowFor + dt : 0
        if !yields || carries || calling > 0 || reeling > 0 || rolling > 0 || spin != 0 || was.waiting { aside = false }
        else if aside { if !was.link, simd_length(handWay) > 380 || simd_distance(at, asideAt) > 90 { aside = false } }
        else if was.link || slowFor > 0.15 { aside = true; asideAt = at }
        if was.link { asideAt = at }
        shy = eased(shy, aside ? 1 : 0, aside ? 12 : 11, dt); if !aside, shy < 0.005 { shy = 0 }

        // On a leash: it goes where the pointer went, and stops so that the pointer is just before its paws, never under it.
        let to = at - body, l = max(simd_length(to), 0.01), way = to / l
        let back = kind == .archi ? max(shy, dizzy) : shy   // steps back to strike
        let strikes = striking > 0 && !carries && !commands ? max(0, 1 - 2 * back) : 0
        let room = SIMD2<Float>(35 + 44 * back + 26 * strikes, way.y < 0 ? 33 + 21 * way.y * way.y + 24 * back + 12 * strikes : 21 + 32 * back + 16 * strikes)
        let far = 1 / simd_length(way / room), clear = abs(home.x) > 18 || home.y * rollWay > 0
        shift = eased(shift, rolling > 0 && clear ? rollWay * 30 : 0, 5, dt)
        var goal = roll > 0.05 ? at + home + SIMD2(0, shift) : at - way * far + SIMD2(sin(time * 3.7), 0.4 * cos(time * 2.9)) * 9 * (kind == .archi ? 0 : dizzy)   // rolls some way up or down beside the pointer
        if commands { goal = body }   // it does not run along
        let off = simd_distance(goal, body)
        if carries && !commands || off > 9 { going = true } else if off < 1 && simd_length(speed) < 12 { going = false }
        let firm: Float = carries ? 3600 : 420
        if going { speed += ((goal - body) * firm - speed * 2 * sqrt(firm) * 0.95) * dt } else { speed *= exp(-14 * dt) }
        if leash > Self.reach, simd_length(speed) > 1100 { speed *= 1100 / simd_length(speed) }
        body += speed * dt
        let d = body - at, m = simd_length(d)
        leash = commands ? max(Self.reach, m) : max(Self.reach, min(leash, m))   // left behind, it walks back
        if m > leash { let n = d / m, out = simd_dot(speed, n); body = at + n * leash; if out > 0 { speed -= n * out } }
        let fast = simd_length(speed)

        // What it does, and how far it is into each posture.
        doing = commands ? .rest : kind == .archi && reeling > 0 && !carries ? .dizzy : calling > 0 ? .call : carries ? .carry : reeling > 0 ? .dizzy : was.waiting ? .wait : rolling > 0 ? .roll : going && fast > 25 && !(striking > 0 && patting > 0 && simd_dot(speed, way) < 0) ? .go : was.pressed || patting > 0 ? .pat
            : idle > Self.sleepAfter ? .sleep : idle > Self.sitAfter ? .sit : .rest
        let calm = !going || fast < 60
        sit = eased(sit, calm && (doing == .sit || doing == .wait) ? 1 : 0, calm ? 7 : 16, dt)
        lie = eased(lie, doing == .sleep ? 1 : 0, idle > Self.sleepAfter ? 3.5 : 12, dt)
        pat = eased(pat, doing == .pat ? 1 : 0, 26, dt); carry = eased(carry, carries && !commands ? 1 : 0, 14, dt)
        roll = eased(roll, doing == .roll || spin != 0 ? 1 : 0, 12, dt); wait = eased(wait, was.waiting ? 1 : 0, 9, dt)
        // Rolls as long as the hand scrolls, then on to the next time its feet are down.
        if doing == .roll { spinRate = eased(spinRate, rollWay * side * rollSpeed * roll, 12, dt); spin += spinRate * dt } else if spin != 0 {
            let whole = 2 * Float.pi, end = (spinRate > 0 ? ceil(spin / whole) : floor(spin / whole)) * whole, left = end - spin
            let go = min(abs(left) * 9 + 1, kind == .archi ? 7 : 13) * dt
            if go >= abs(left) { spin = 0; spinRate = 0 } else { spin += left > 0 ? go : -go }
        }
        let u = 1.2 - calling
        call = calling > 0 ? min(1, u / 0.16) * min(1, calling / 0.22) : 0

        // Turning: the head first, the rest of the body after it. Looks at the pointer; at rest a little to the viewer.
        var look = SIMD2(to.x, to.y / 0.6)
        look.y += abs(look.x) * (going ? 0.16 : 0.55)
        if !going && idle > 0.3 && look.y < 0 { look = SIMD2(cos(head) < 0 ? -1 : 1, 0.55) * 10 }   // stopped with its back to the viewer: comes round again
        var aim = simd_length(look) > 4 ? atan2(look.y, look.x) : head
        if sit > 0.4 || lie > 0.1 { let s: Float = way.x < 0 ? 1 : -1; aim = .pi / 2 + s * (lie > 0.1 ? (kind == .archi ? 0.2 : 0.75) : 0.3) }
        if roll > 0.05 { aim = side < 0 ? .pi / 2 + 0.2 : .pi / 2 - 0.2 }
        if commands { aim = .pi / 2 - 0.35 * ordersWay }   // half to the golem it orders about
        if dizzy > 0.3 { aim = .pi / 2 + (kind == .archi ? 0 : sin(time * 4.3) * 0.5) }   // Archi does not reel, it is furious
        var rest = Self.turn(head, aim)
        if abs(rest) > 2.5 { rest = Self.turn(head, .pi / 2) >= 0 ? abs(rest) : -abs(rest) }   // straight back: turns with its face to the viewer
        let quick: Float = 9.5
        turnRate += ((rest * quick * quick) - turnRate * 2 * quick * 0.92) * dt
        head += turnRate * dt
        glance = eased(glance, !going && sit < 0.5 && roll < 0.2 ? (calling > 0 ? 0.75 : 0.42) : 0, 8, dt)
        chest += Self.turn(chest, head) * (1 - exp(-15 * dt)); hips += Self.turn(hips, chest) * (1 - exp(-12 * dt))
        let bend = Self.turn(hips, chest); if abs(bend) > 0.8 { hips = chest - (bend > 0 ? 0.8 : -0.8) }
        for i in tail.indices { tail[i] += Self.turn(tail[i], i == 0 ? hips : tail[i - 1]) * (1 - exp(-24 * dt)) }
        var before: Float = min(fast / 520, 1) * (1 - 0.6 * carry)
        for i in blown.indices { blown[i] = eased(blown[i], before, 30, dt); before = blown[i] }

        var wish = SIMD2(at.x - body.x, (at.y - body.y) / 0.6); let w = simd_length(wish); if w > 28 { wish *= 28 / w }
        hand += (wish - hand) * (1 - exp(-24 * dt))

        // Stretches in a hurry and springs back a little shorter when it stops.
        lengthSpeed += ((1 + 0.55 * min(max(fast - 120, 0) / 800, 1) - length) * 260 - lengthSpeed * 17) * dt
        length += lengthSpeed * dt
        step = eased(step, min(fast / 150, 1), 16, dt)
        phase += (kind == .archi ? min(fast * 0.058, 15) : min(fast * 0.075, 21)) * dt   // Archi takes long, heavy steps
    }

    // MARK: Body

    private typealias Joint = SIMD3<Float>   // f, s, z
    private func mix(_ a: Joint, _ b: Joint, _ t: Float) -> Joint { a + (b - a) * t }
    func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    struct Frame { var f: SIMD2<Float>, s: SIMD2<Float>; init(_ yaw: Float) { f = SIMD2(cos(yaw), sin(yaw)); s = SIMD2(-sin(yaw), cos(yaw)) } }
    /// From the ground (X, D) and a height to the picture: x, y, nearness.
    static func seen(_ g: SIMD2<Float>, _ z: Float) -> SIMD3<Float> { SIMD3(foot.x + g.x, foot.y + 0.6 * g.y - z, 0.8 * g.y + 0.6 * z) }

    /// -1...1, slowly, while it sleeps: in a little quicker than out, as sleepers breathe.
    var belly: Float { let a = time * 2; return sin(a + 0.35 * sin(a)) * lie * (1 - roll) }

    /// Leaning about its feet.
    func reeled(_ p: SIMD2<Float>) -> SIMD2<Float> {
        let a = sin(time * 5.1) * 0.17 * dizzy, d = p - Self.foot
        return Self.foot + SIMD2(d.x * cos(a) - d.y * sin(a), d.x * sin(a) + d.y * cos(a))
    }

    /// A cat has bones and spots, the others pieces.
    struct Shape { var bones: [Bone] = [], spots: [Spot] = [], pieces: [Piece] = [], top = SIMD2<Float>.zero, muzzle = SIMD2<Float>.zero }   // muzzle: the hand Archi's lightning leaves from

    /// Whether somebody could tell this picture from `other`, drawn with `strength` (0...1) at `scale` pixels a point. An edge that moves a
    /// tenth of a pixel changes the pixels on it by a tenth at most, and less the fainter it is: that is not worth a new picture.
    static let seen: Float = 0.1
    static func differs(_ a: Shape, _ b: Shape, strength: Float, scale: Float) -> Bool {
        guard a.pieces.count == b.pieces.count, a.bones.count == b.bones.count, a.spots.count == b.spots.count else { return true }
        let far = seen / max(strength * scale, 0.001)   // in points
        func moved(_ p: SIMD4<Float>, _ q: SIMD4<Float>, _ by: Float) -> Bool { simd_reduce_max(abs(p - q)) > by }
        for (p, q) in zip(a.pieces, b.pieces) {
            if p.more.x != q.more.x || moved(p.more, q.more, far) || moved(p.colour, q.colour, seen / max(strength, 0.001) / 8) { return true }
            if moved(p.a, q.a, far) { return true }   // two corners are enough for most
            if p.more.x > 2, moved(p.b, q.b, far) || moved(p.c, q.c, far) || moved(p.d, q.d, far) || moved(p.e, q.e, far) || moved(p.f, q.f, far) || moved(p.g, q.g, far) || moved(p.h, q.h, far) { return true }
        }
        for (p, q) in zip(a.bones, b.bones) where moved(p.a, q.a, far) || moved(p.b, q.b, far) || p.skin != q.skin { return true }
        for (p, q) in zip(a.spots, b.spots) {
            var u = p.look, v = q.look
            if u.z < 0.01, v.z < 0.01, p.way.w < 0.5, q.way.w < 0.5 { u.w = 0; v.w = 0 }   // the angle shows only while something in the eye turns
            if moved(p.place, q.place, min(far, 0.05)) || moved(p.way, q.way, 0.02) || moved(u, v, 0.02) { return true }
        }
        return false
    }

    func shape() -> Shape { switch kind { case .cat: catShape(); case .robot: robotShape(); case .archi: archiShape() } }

    private func catShape() -> Shape {
        var out = Shape()
        let hipsFrame = Frame(hips), chestFrame = Frame(chest), face = head + glance * cos(head), headFrame = Frame(face)
        func ground(_ frame: Frame, _ j: Joint) -> SIMD2<Float> { frame.f * j.x + frame.s * j.y }
        let round = SIMD2(cos(spin), sin(spin)), middleOfBall = SIMD2(Self.foot.x, Self.foot.y - Self.ball)
        /// The picture of the ball turns as it rolls, and all of it leans to and fro when it is dizzy.
        func turned(_ p: SIMD3<Float>) -> SIMD3<Float> {
            if dizzy > 0 { let q = reeled(SIMD2(p.x, p.y)); return SIMD3(q.x, q.y, p.z) }
            if spin == 0 { return p }
            let d = SIMD2(p.x, p.y) - middleOfBall; return SIMD3(middleOfBall.x + d.x * round.x - d.y * round.y, middleOfBall.y + d.x * round.y + d.y * round.x, p.z)
        }
        func add(_ a: SIMD2<Float>, _ az: Float, _ ra: Float, _ b: SIMD2<Float>, _ bz: Float, _ rb: Float, soft: Float, head: Float = 0) {
            out.bones.append(Bone(a: SIMD4(turned(Self.seen(a, az)), ra), b: SIMD4(turned(Self.seen(b, bz)), rb), skin: SIMD4(soft, roll > 0.5 ? 0 : head, 0, 0)))
        }
        let hurry = min(max(length - 1, 0) / 0.5, 1) * (1 - roll), step = self.step * (1 - roll), breath = sin(time * 2.6) * 0.3 * (1 - lie), belly = self.belly
        let bob = abs(sin(phase)) * 1.6 * step
        /// One posture over the other.
        func posed(_ stand: Joint, sit a: Joint, lie b: Joint, carry c: Joint) -> Joint { mix(mix(mix(stand, a, sit), c, carry), b, lie) }

        var hip = posed([-8.5 * length, 0, 14.5 + bob - 1.5 * hurry], sit: [-3, 0, 9.5], lie: [-7, 0, 7.4], carry: [-9 * length, 0, 16.5 + bob])
        var breast = posed([6.5 * length, 0, 15.5 + bob - 2.5 * hurry], sit: [2, 0, 17], lie: [5, 0, 7], carry: [6.5 * length, 0, 11 + bob * 0.5])
        var skull = posed([10.5 * length + 1.5 * hurry, 0, 29.5 + bob * 1.2 - 5 * hurry], sit: [4.5, 0, 33], lie: [11.5, 0, 12], carry: [10 * length, 0, 24.5 + bob])
        if roll > 0.001 { let ball: Joint = [0, 0, Self.ball]; hip = mix(hip, ball, roll); breast = mix(breast, ball, roll); skull = mix(skull, ball, roll) }   // one round ball, only the ears out
        skull.z += call * 1.5 - pat * 1.5 + belly * 0.35; hip.z += belly * 0.9; breast.z += belly * 0.5
        let hipAt = ground(hipsFrame, hip), breastAt = ground(chestFrame, breast), headAt = ground(chestFrame, [skull.x - 3 * (1 - roll), 0, 0]) + headFrame.f * 3 * (1 - roll)
        let hipR = lerp(lerp(lerp(10.2, 11.2, sit), 10, lie) - 0.9 * hurry + breath + belly * 1.1, Self.ball, roll), breastR = lerp(lerp(10, 9, sit) - 0.8 * hurry + breath + belly * 0.5, Self.ball, roll)
        let middle = (hipAt + breastAt) / 2, arch = bob * 0.4 - 0.5 * hurry
        add(hipAt, hip.z, hipR, middle, (hip.z + breast.z) / 2 + arch, (hipR + breastR) / 2 - 0.3, soft: 0.5)
        add(middle, (hip.z + breast.z) / 2 + arch, (hipR + breastR) / 2 - 0.3, breastAt, breast.z, breastR, soft: 3)
        add(breastAt, breast.z, breastR * 0.9, headAt, skull.z - 2, 8.4, soft: 4)

        // Legs: a trot; in a hurry the two of each pair come closer to moving together.
        for front in [true, false] { for s: Float in [-1, 1] {
            let together = front ? Float(0) : 2.5, trot: Float = (s > 0) == front ? 0 : .pi
            let ph = phase + lerp(trot, together + s * 0.35, hurry), swing = (5 + 7 * hurry) * step
            let frame = front ? chestFrame : hipsFrame, x: Float = front ? 7.5 * length : -9 * length
            var top: Joint = front ? [breast.x + 0.5, s * 3.8, breast.z - 3] : [hip.x, s * 4.2, hip.z - 2]
            var paw: Joint = posed([x + cos(ph) * swing, s * 4.3, 3.4 + max(0, -sin(ph)) * (3 + 3 * hurry) * step],
                                   sit: front ? [6.6, s * 3.5, 3.2] : [3, s * 8.6, 3.6], lie: front ? [10, s * 4, 3.4] : [1, s * 7.5, 4], carry: [x - 1 + cos(ph) * swing * 0.8, s * 4.6, 3.4 + max(0, -sin(ph)) * 3 * step])
            if roll > 0.001 { paw = mix(paw, [front ? 5 : -5, s * 4, 12], roll); top = mix(top, [0, s * 3, Self.ball], roll) }
            var pawAt = ground(frame, paw)
            if front {   // reaches for the pointer: both paws while it drags, one for a pat
                let holds = max(carry, pat * min(max(0.5 + s * chestFrame.s.y * 2, 0), 1)), shoulder = ground(frame, top)   // the paw on the viewer's side pats
                if holds > 0.001 {
                    let d = hand + frame.s * s * 2.6 * carry - shoulder, m = max(simd_length(d), 0.01), spot = shoulder + d * min(1, lerp(20, 16, carry) / m)
                    let lift = pat * 9 * max(0, sin(min(patting / Self.patTime, 1) * .pi))
                    pawAt += (spot - pawAt) * holds; paw.z += (3.2 + lift - paw.z) * holds
                }
            }
            add(ground(frame, top), top.z, front ? 4.4 : 5.2, pawAt, paw.z, 3.5, soft: 2)
            let toe = pawAt + frame.f * 1.8 * (1 - roll)
            add(pawAt, paw.z, 3.5, toe, paw.z - 0.2, 3.3, soft: 0.6)
        } }

        // The tail: up and swaying, more level in a hurry, round its feet when it sits, round itself when it sleeps.
        var p = hipAt - hipsFrame.f * (hipR - 3.5), z = hip.z + lerp(3.5, -4, max(sit, lie)), r: Float = 3.1
        var shown = p, shownZ = z
        let swish = time * lerp(lerp(2.3, 1.2, lie), 6, wait)
        for i in tail.indices {
            let t = Float(i) / Float(tail.count - 1), sway = sin(swish - t * 2.6)
            var rise = lerp(0.75, 1.62, sqrt(t)) - blown[i] * (0.62 - 0.1 * t) + sin(swish * 0.7 - t * 2) * 0.12
                + sin(phase * 0.5 - t * 3.6) * (0.1 + 0.62 * t) * step   // a wave runs out to the tip with the steps
            var aside = sway * (0.12 + 0.38 * t)
            rise = lerp(rise, max(0, t - 0.6) * 1.5, sit); aside = lerp(aside, 1.15 + t * 2.5 + sway * 0.25 * t, sit)
            rise = lerp(rise, 0, lie); aside = lerp(aside, 0.95 + t * 2.1 + sway * 0.05, lie)
            let way = Frame(tail[i] + .pi + aside), long: Float = lerp(3.7, 3.9, max(sit, lie))
            let q = p + way.f * cos(rise) * long, qz = max(2.4, z + sin(rise) * long), rr = 3.1 - 1.7 * t
            let a = .pi + t * 2.4, ball = hipsFrame.f * cos(a) * 9, tip = q + (ball - q) * roll, tipZ = lerp(qz, Self.ball + sin(a) * 9, roll)   // round the ball
            add(shown, shownZ, r, tip, tipZ, rr, soft: i == 0 ? 3 : 0.4)
            shown = tip; shownZ = tipZ
            p = q; z = qz; r = rr
        }

        // The head, wide and round, with two short, broad ears that lie back a little in a hurry.
        func onHead(_ f: Float, _ s: Float) -> SIMD2<Float> { headAt + headFrame.f * f + headFrame.s * s }
        let hz = skull.z
        add(onHead(-0.5, -2.6), hz, 10.5, onHead(-0.5, 2.6), hz, 10.5, soft: 0.5, head: 1)
        add(onHead(3.6, -1.4), hz - 2.8, 7.6, onHead(3.6, 1.4), hz - 2.8, 7.6, soft: 3, head: 1)
        let twitch: Float = time.truncatingRemainder(dividingBy: 5.3) < 0.2 ? sin(time * 34) * 0.9 : 0
        for s: Float in [-1, 1] {
            add(onHead(-1 * (1 - roll), s * lerp(5.6, 7, roll)), hz + lerp(4.8, 7.8, roll), lerp(6.8, 6.6, roll),
                onHead((-1.4 - 3 * hurry) * (1 - roll), s * lerp(8.9, 9.8, roll) + twitch * (s > 0 ? 1 : 0)), hz + lerp(14 - 1.5 * hurry - 1.2 * lie, 14.8, roll), 1.8, soft: 1.2, head: 1)
        }
        let blink: Float = time.truncatingRemainder(dividingBy: 4.1) < 0.13 ? 1 : 0, glad = max(call, pat) * (1 - roll)
        for s: Float in [-1, 1] {
            let a = face + s * 0.5, n = SIMD3(cos(a), sin(a), -0.02), at = turned(Self.seen(headAt + SIMD2(n.x, n.y) * 11.8 + headFrame.f * 0.5, hz - 0.6)), lean = SIMD2(n.x, 0.45 * n.y)
            let facing = 0.86 * n.y + 0.5 * 0.32   // how much of it is turned to the viewer
            guard facing > 0.05 else { continue }
            out.spots.append(Spot(place: SIMD4(at.x, at.y, 3.1, min(facing, 1)), way: SIMD4(lean.x * round.x - lean.y * round.y, lean.x * round.y + lean.y * round.x, 0, dizzy > 0.5 ? 1 : 0), look: SIMD4(glad, max(lie, blink * (1 - glad)) * (1 - roll), wait, time * 7)))
        }
        if call > 0.02 {
            let at = turned(Self.seen(headAt + headFrame.f * 11.3, hz - 6)), facing = 0.86 * headFrame.f.y + 0.3
            if facing > 0.05 { out.spots.append(Spot(place: SIMD4(at.x, at.y, 3.3 * call, min(facing, 1)), way: SIMD4(headFrame.f.x, 0.45 * headFrame.f.y, 1, 0), look: .zero)) }
        }
        let crown = turned(Self.seen(headAt, hz + 17)); out.top = SIMD2(crown.x, crown.y)
        return out
    }
}
