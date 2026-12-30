import simd

/// Which picture of Archi shows, from what the figure beside the pointer does (Creature.swift). Knows nothing about the Mac or the pictures
/// themselves. Every act begins or ends with the picture next to it, so nothing jumps: standing, crossing the arms, the watch, the throne.
struct ArchiActor {
    struct Picture: Equatable { var act: ArchiAct, index: Int, left: Bool }   // left: mirrored, it looks to the left
    private(set) var now = Picture(act: .stand, index: 0, left: false)
    /// Seconds since the click it strikes for, and how often it did.
    private(set) var hit: Float = 9, shots = 0
    private var crossed: Float = 0, seat: Float = 0, clock: Float = 0, playing: Float?, clicks: Int?, chainLeft: Bool?

    /// Where the lightning leaves the hand, from the ground spot: x to the side it looks to, y down.
    static let hand = SIMD2<Float>(26, -26)
    var muzzle: SIMD2<Float> { SIMD2(now.left ? -Self.hand.x : Self.hand.x, Self.hand.y) }
    var bolt: Bool { hit < ArchiZap.long && now.act == .strike }
    /// Nothing but its breath moves.
    var settled: Bool { [.stand, .watch, .throne, .hold].contains(now.act) }
    /// The top of what shows, above the ground.
    var top: Float { let u = min(max(seat, 0), 1); return 60 + 10 * u }

    /// `here`: whether the pictures of an act are loaded; until they are, it goes on with what it did.
    mutating func step(_ dt: Float, _ c: Creature, here: (ArchiAct.Group) -> Bool = { _ in true }) {
        clock += dt; hit = min(hit + dt, 9)
        let fury = c.reeling > 0 && !c.carries, orders = c.orders > 0, moves = c.going && simd_length(c.speed) > 25
        if let clicks, c.clicks != clicks, !fury, !orders { hit = hit < ArchiZap.long ? min(hit, ArchiZap.jump) : 0; shots += 1 }
        clicks = c.clicks
        let hauls = c.doing == .roll || c.spin != 0
        let sleeps = c.doing == .sleep && here(.throne), guards = c.doing == .sit || c.doing == .wait || c.doing == .sleep || seat > 0
        seat = min(max(seat + (sleeps ? dt / 0.6 : -dt / 0.25), 0), 1)
        crossed = min(max(crossed + (guards ? dt : -dt) * 3, 0), 1)
        if orders, here(.play) { playing = (playing ?? 0) + dt * 20 } else if let p = playing { playing = p + dt * 60 }   // done with it, it closes the hand soon
        if let p = playing, !orders, p >= Float(ArchiAct.play.count) || moves || hit < ArchiZap.long { playing = nil }

        // It looks to the pointer, also while it steps back from it. Kept while that is nearly straight above or below.
        var left = now.left; let aside = c.was.at.x - c.body.x
        if abs(aside) > 6 { left = aside < 0 }
        func turn(_ u: Float, _ act: ArchiAct) -> Int { let n = act.count; return min(Int((u - floor(u)) * Float(n)), n - 1) }
        func along(_ u: Float, _ act: ArchiAct) -> Int { min(max(Int(u * Float(act.count)), 0), act.count - 1) }
        func show(_ act: ArchiAct, _ i: Int, _ left: Bool) { if act != now.act, act == .stand || act == .watch { clock = 0; now = Picture(act: act, index: 0, left: left) } else { now = Picture(act: act, index: i, left: left) } }
        if !hauls { chainLeft = nil }

        if fury, here(.rage) {
            // The lightning itself is that of the app (BoltStrike): it comes when the finger points.
            let t = Creature.reelTime - c.reeling, strike = Creature.reelTime - Creature.strikeAt, whole: Float = 3.3, points: Float = 1.8
            show(.rage, along((t < strike ? t * points / strike : points + t - strike) / whole, .rage), left)
        } else if hit < ArchiZap.long, !(c.carries && moves) {
            let last = ArchiZap.long - 0.17, i = hit < 0.1 ? 1 + hit * 30 : hit < last ? 6 : 6 + (hit - last) * 30
            show(.strike, min(Int(i), ArchiAct.strike.count - 1), left)
        } else if let p = playing {
            show(.play, Int(p) % ArchiAct.play.count, orders ? c.ordersWay < 0 : now.left)
        } else if hauls, here(.chain) {
            // The chain hangs on the side away from the pointer. It goes as the page does, backwards too.
            if chainLeft == nil { chainLeft = abs(c.home.x) > 6 ? c.home.x < 0 : c.side > 0 }
            show(.chain, turn(c.spin * c.side / (2 * .pi), .chain), chainLeft!)
        } else if c.carries {
            if moves { show(.carry, turn(c.phase / (2 * .pi), .carry), left) } else { show(.hold, 0, left) }
        } else if moves {
            crossed = 0; seat = 0; show(.run, turn(c.phase / (2 * .pi), .run), left)
        } else if seat > 0 {
            if seat < 1 { show(.rise, along(seat, .rise), left) } else { if now.act != .throne { clock = 0 }; show(.throne, turn(clock / 2, .throne), left) }
        } else if c.call > 0, crossed == 0 {
            show(.call, along(c.call, .call), left)
        } else if crossed == 1 { show(.watch, turn(clock / 2, .watch), left)
        } else if crossed > 0 { show(.cross, along(crossed, .cross), left)
        } else { show(.stand, turn(clock / 2, .stand), left) }
    }

    /// Pictures a second it needs: as many as the screen has only while it goes somewhere.
    func pace(_ c: Creature) -> Float {
        if c.gone { return 0 }
        if c.going || simd_length(c.speed) > 3 { return 120 }
        if bolt || c.shy > 0.01 && c.shy < 0.99 { return 60 }
        return now.act == .stand || now.act == .watch ? 20 : 30
    }
    /// What to load, and what to have at hand because it may come soon.
    func wants(_ c: Creature) -> Set<ArchiAct.Group> {
        var out: Set<ArchiAct.Group> = [now.act.group]
        if c.idle > Creature.sleepAfter - 1.5, !c.gone { out.insert(.throne) }
        if c.doing == .roll || c.spin != 0 { out.insert(.chain) }
        if c.reeling > 0 || abs(c.wound) > 2 * 2 * .pi { out.insert(.rage) }
        if c.orders > 0 { out.insert(.play) }
        return out
    }
}

extension Golem {
    /// It stands there and waits for the hand.
    var settled: Bool { risen == 1 && toil < 0.02 && abs(way) == 1 }
    /// Which of its pictures shows, and how far its feet are from `ground` (points, y down): its fists are on the knob.
    func picture(_ clock: Float) -> (picture: ArchiActor.Picture, off: SIMD2<Float>) {
        let left = way < 0, off = SIMD2(way * 6 * (toil - 1), 0.75 - (1 - way * way) * Self.vault)
        func turn(_ u: Float, _ n: Int) -> Int { min(Int((u - floor(u)) * Float(n)), n - 1) }
        let (act, i): (ArchiAct, Int) = risen < 1 ? (.golemrise, Int(risen * 9)) : toil < 0.08 ? (.golemrest, turn(clock / 2.2, 24)) : toil < 0.92 ? (.golemlean, min(Int(toil * 8), 7)) : (.golempush, turn(tug / (2 * .pi), 24))
        return (.init(act: act, index: i, left: left), off)
    }
}
