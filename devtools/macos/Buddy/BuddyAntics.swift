import CoreGraphics
import Foundation

// Thrown about, dizzy, sulking, won back with a biscuit: the rules as numbers. No AppKit, no clock. Tested in Tests/Buddy.

/// How fast the pointer was going when it let go: from the last moves only, so a drag that stops before the release
/// throws nothing.
struct ThrowSense {
    private var samples: [(p: CGPoint, t: Double)] = []
    /// Moves older than this, before the release, do not count.
    static let window = 0.08
    mutating func reset() { samples = [] }
    mutating func add(_ p: CGPoint, at t: Double) {
        samples.append((p, t))
        samples.removeAll { t - $0.t > 0.25 }
    }
    /// Points a second at the moment `t` (the release).
    func velocity(at t: Double) -> CGVector {
        let recent = samples.filter { t - $0.t <= Self.window }
        guard let a = recent.first, let b = recent.last, b.t - a.t > 0.008 else { return .zero }
        return CGVector(dx: (b.p.x - a.p.x) / (b.t - a.t), dy: (b.p.y - a.p.y) / (b.t - a.t))
    }
}

/// How hard it was thrown.
enum Toss: Equatable {
    case none, strong, wild
    /// Points a second at the release.
    static let strongSpeed = 1500.0, wildSpeed = 3200.0
    /// A wall hit at least this hard (points a second) also makes it dizzy.
    static let wildHit = 2000.0
    static func of(speed: Double) -> Toss { speed >= wildSpeed ? .wild : speed >= strongSpeed ? .strong : .none }
}

/// The window in the air after a throw: it slows down, falls, and bounces off the edges of the screen.
struct Flight {
    private(set) var at: CGPoint
    private(set) var v: CGVector
    let size: CGSize, area: CGRect
    /// How many edges it hit, and the hardest hit (points a second, across the edge).
    private(set) var hits = 0, hardest = 0.0
    private(set) var time = 0.0
    static let gravity = 2400.0, drag = 1.6, bounce = 0.55, floorBounce = 0.35, longest = 4.0

    init(at: CGPoint, v: CGVector, size: CGSize, area: CGRect) {
        self.size = size; self.area = area
        // Never faster than this: a flick of a trackpad can report anything.
        let speed = hypot(v.dx, v.dy), most = 6000.0, k = speed > most ? most / speed : 1
        self.v = CGVector(dx: v.dx * k, dy: v.dy * k)
        self.at = Flight.inside(at, size, area)
    }

    private static func inside(_ p: CGPoint, _ s: CGSize, _ a: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, a.minX), max(a.minX, a.maxX - s.width)), y: min(max(p.y, a.minY), max(a.minY, a.maxY - s.height)))
    }

    /// On the floor and nearly still, or out of time.
    var done: Bool { time >= Self.longest || (at.y <= area.minY + 0.5 && abs(v.dx) < 30 && abs(v.dy) < 30) }

    mutating func step(_ dt: Double) {
        guard dt > 0, !done else { return }
        time += dt
        let slow = exp(-Self.drag * dt)
        v.dx *= slow; v.dy = v.dy * slow - Self.gravity * dt
        var x = at.x + v.dx * dt, y = at.y + v.dy * dt
        let lo = area.minX, hi = max(area.minX, area.maxX - size.width), bottom = area.minY, top = max(area.minY, area.maxY - size.height)
        func hit(_ across: Double) { hits += 1; hardest = max(hardest, abs(across)) }
        if x < lo { x = lo; hit(v.dx); v.dx = -v.dx * Self.bounce }
        if x > hi { x = hi; hit(v.dx); v.dx = -v.dx * Self.bounce }
        if y > top { y = top; hit(v.dy); v.dy = -v.dy * Self.bounce }
        if y < bottom {
            y = bottom
            // Landing on the floor is not a hit unless it comes down hard.
            if abs(v.dy) > 900 { hit(v.dy) }
            v.dy = abs(v.dy) < 260 ? 0 : -v.dy * Self.floorBounce
            v.dx *= 0.82   // it slides along the floor and stops
        }
        at = CGPoint(x: x, y: y)
    }
}

/// What it is going through after rough handling or too much fuss. Each phase ends by itself in time, except that a
/// sulk wants three clicks (three bites of a biscuit), or gives up after a long while.
struct Antics: Equatable {
    enum Phase: Equatable {
        case calm, dizzy, hurt
        /// `fed`: clicks so far, 0...2. 0 is its back to you; 1 a glance over the shoulder; 2 half turned round.
        case sulking(fed: Int)
        case eating
        /// Stroked on and on: it giggles, then sneezes.
        case giggling, sneezing
        /// Poked in its sleep: it jumps, then dozes off again; the third time it pulls a pillow over its head.
        case startled, pillow
        /// Poked eight times in a row: it runs to the side of the screen and hides there, ducking when the pointer comes
        /// near, and comes back when left alone.
        case fleeing, hiding(ducked: Bool), returning
        /// Circled round by the pointer: dizzy for a moment, no hard feelings.
        case woozy
        /// Put down on the floor by hand: lying in the sun a while.
        case basking
        /// After midnight while you still work: a yawn, then a cup of coffee.
        case yawning, coffee
        /// Fed a lot of files in a row: a full belly, and a burp.
        case full
    }
    private(set) var phase = Phase.calm
    private(set) var since = 0.0
    static let dizzyFor = 3.0, hurtFor = 1.3, eatFor = 2.6, sulkAtMost = 300.0
    static let bites = 3

    var busy: Bool { phase != .calm }

    /// Back on the ground after a throw.
    mutating func landed(_ toss: Toss, now: Double) { if toss == .wild { go(.dizzy, now) } }

    /// A click on it while it is busy. Returns true when the click belongs to the antics (so it must not open the chat).
    mutating func click(now: Double) -> Bool {
        switch phase {
        case .calm: return false
        case .sulking(let fed): go(fed + 1 >= Self.bites ? .eating : .sulking(fed: fed + 1), now); return true
        case .startled: _ = poke(now: now, asleep: true, canHide: false); return true
        case .hiding: phase = .hiding(ducked: true); hush = now; return true   // ducks
        case .basking, .yawning, .coffee: go(.calm, now); return false   // gets up, and the click is yours
        default: return true
        }
    }

    // MARK: Pokes

    /// What a click on a calm buddy comes to.
    enum Poke: Equatable {
        /// An ordinary click: it opens or closes the chat. `fuss`: the second or third in a row.
        case chat(fuss: Bool)
        /// The fourth in a row and on: cross, and no more chat.
        case cross
        /// The eighth in a row: it runs off and hides.
        case hide
        /// Asleep: it jumps; `again` is the second time.
        case startled(again: Bool)
        case pillow
    }
    private(set) var streak = 0
    private var lastPoke = -Double.infinity, sleepPokes: [Double] = []
    /// Clicks less than this apart are one streak.
    static let streakGap = 1.6, crossAt = 4, hideAt = 8
    static let startledFor = 1.3, pillowAt = 3, pillowFor = 12.0, sleepPokesWithin = 25.0

    /// A click on it while calm, or asleep. `canHide`: not in quiet or focus mode or with Reduce Motion.
    mutating func poke(now: Double, asleep: Bool, canHide: Bool) -> Poke {
        if asleep {
            sleepPokes = sleepPokes.filter { now - $0 < Self.sleepPokesWithin } + [now]
            if sleepPokes.count >= Self.pillowAt { sleepPokes = []; go(.pillow, now); return .pillow }
            go(.startled, now)
            return .startled(again: sleepPokes.count > 1)
        }
        streak = now - lastPoke < Self.streakGap ? streak + 1 : 1
        lastPoke = now
        if streak >= Self.hideAt, canHide { streak = 0; go(.fleeing, now); return .hide }
        if streak >= Self.crossAt { return .cross }
        return .chat(fuss: streak >= 2)
    }

    // MARK: Stroked

    /// What a stroke over its head comes to.
    enum Pet: Equatable { case heart, blush, giggle, sneeze, none }
    private(set) var pets = 0
    private var lastPet = -Double.infinity
    /// Strokes (PetSense gives one every 3 seconds at most) less than this apart are one streak.
    static let petGap = 4.8, blushAt = 3, giggleAt = 4, sneezeAt = 6
    /// It stops giggling this long after the last stroke; the sneeze takes this long.
    static let giggleTail = 3.2, sneezeFor = 1.5

    mutating func pet(now: Double) -> Pet {
        guard phase == .calm || phase == .giggling else { return .none }
        pets = now - lastPet <= Self.petGap ? pets + 1 : 1
        lastPet = now
        if pets >= Self.sneezeAt { pets = 0; go(.sneezing, now); return .sneeze }
        if pets >= Self.giggleAt { if phase != .giggling { go(.giggling, now) }; return .giggle }
        return pets >= Self.blushAt ? .blush : .heart
    }

    // MARK: Circled, put down, a late night, fed

    static let woozyFor = 2.6, baskFor = 25.0, yawnFor = 2.4, coffeeFor = Workout.drink, fullFor = 3.2
    /// The burp, this long into a full belly.
    static let burpAt = 1.4
    /// Files dropped on it within `feedWithin` seconds that fill it up.
    static let feedsToFill = 4, feedWithin = 120.0
    private var feeds: [Double] = []

    /// Only from calm: none of these cut into another story.
    mutating func circled(now: Double) { if phase == .calm { go(.woozy, now) } }
    mutating func putDown(now: Double) { if phase == .calm { go(.basking, now) } }
    mutating func lateNight(now: Double) { if phase == .calm { go(.yawning, now) } }
    /// A file, a picture or words dropped on it. True when that filled it up.
    mutating func fed(now: Double) -> Bool {
        feeds = feeds.filter { now - $0 < Self.feedWithin } + [now]
        guard feeds.count >= Self.feedsToFill, phase == .calm else { return false }
        feeds = []; go(.full, now)
        return true
    }

    // MARK: Hiding

    /// The pointer this close (points, from the middle of the window) makes it duck.
    static let near = 190.0
    /// Left alone this long, it comes out; it never hides longer than `hideAtMost`.
    static let comeOutAfter = 5.0, unduckAfter = 1.2, hideAtMost = 60.0
    /// When the pointer last came near, or it was clicked.
    private var hush = 0.0

    /// Where the pointer is while it hides.
    mutating func pointer(near: Bool, now: Double) {
        guard case .hiding(let ducked) = phase else { return }
        if near { hush = now; if !ducked { phase = .hiding(ducked: true) } }
    }

    /// Got where it was running to.
    mutating func arrived(now: Double) {
        switch phase {
        case .fleeing: go(.hiding(ducked: false), now); hush = now
        case .returning: go(.calm, now)
        default: break
        }
    }

    /// Moves on when a phase has had its time. True when the phase changed.
    @discardableResult mutating func update(now: Double) -> Bool {
        let t = now - since
        switch phase {
        case .calm: return false
        case .dizzy where t >= Self.dizzyFor: go(.hurt, now)
        case .hurt where t >= Self.hurtFor: go(.sulking(fed: 0), now)
        case .sulking where t >= Self.sulkAtMost: go(.calm, now)   // forgives you in the end
        case .eating where t >= Self.eatFor: go(.calm, now)
        case .giggling where now - lastPet >= Self.giggleTail: pets = 0; go(.calm, now)
        case .sneezing where t >= Self.sneezeFor: go(.calm, now)
        case .startled where t >= Self.startledFor: go(.calm, now)
        case .pillow where t >= Self.pillowFor: go(.calm, now)
        case .hiding where now - hush >= Self.comeOutAfter || t >= Self.hideAtMost: go(.returning, now)
        case .hiding(true) where now - hush >= Self.unduckAfter: phase = .hiding(ducked: false)   // peeks out again
        case .fleeing where t >= 10, .returning where t >= 10: go(.calm, now)   // never stuck on the way
        case .woozy where t >= Self.woozyFor: go(.calm, now)
        case .basking where t >= Self.baskFor: go(.calm, now)
        case .yawning where t >= Self.yawnFor: go(.coffee, now)
        case .coffee where t >= Self.coffeeFor: go(.calm, now)
        case .full where t >= Self.fullFor: go(.calm, now)
        default: return false
        }
        return true
    }

    /// Stops whatever it was going through (it was switched off, or put away, or picked up).
    mutating func end(now: Double) { if phase != .calm { go(.calm, now) } }

    private mutating func go(_ p: Phase, _ now: Double) { phase = p; since = now }

    /// Running off, hiding or coming back.
    var away: Bool { switch phase { case .fleeing, .hiding, .returning: true; default: false } }
    /// Asleep through it: a jump in its sleep, or under a pillow.
    var napping: Bool { phase == .startled || phase == .pillow }

    /// The face for this phase; nil when calm.
    var mood: Mood? {
        switch phase {
        case .calm: nil
        case .dizzy: .dizzy
        case .hurt: .worried
        case .sulking: .sulking
        case .eating: .eating
        case .giggling: .giggling
        case .sneezing: .sneezing
        case .startled: .startled
        case .pillow: .sleepy
        case .fleeing, .returning: .walking
        case .hiding(let ducked): ducked ? .worried : .curious
        case .woozy: .dizzy
        case .basking: .basking
        case .yawning: .yawning
        case .coffee: .drinking
        case .full: .full
        }
    }

    /// How far its face is turned away: 1 is its back to you.
    var turned: Double {
        guard case .sulking(let fed) = phase else { return 0 }
        return [1, 0.62, 0.3][min(fed, 2)]
    }
}

/// Asleep, it does not wake at every nudge of the mouse, so you can creep up and poke it: only when the pointer keeps
/// moving for a while (you are back at work).
struct Stir: Equatable {
    private var start: Double?, last = -Double.infinity
    static let gap = 0.6, wakeAfter = 2.5
    /// The pointer moved. True when that is enough to wake it.
    mutating func moved(now: Double) -> Bool {
        if now - last > Self.gap { start = now }
        last = now
        return now - (start ?? now) >= Self.wakeAfter
    }
    mutating func reset() { start = nil; last = -.infinity }
}

/// A run of the window from one spot to another, easing in and out.
struct Dash: Equatable {
    let from: CGPoint, to: CGPoint, length: Double
    private(set) var time = 0.0
    init(from: CGPoint, to: CGPoint, speed: Double) {
        self.from = from; self.to = to
        length = min(2.5, max(0.35, hypot(to.x - from.x, to.y - from.y) / speed))
    }
    var done: Bool { time >= length }
    var at: CGPoint {
        let k = Walking.along(time / length)
        return CGPoint(x: from.x + (to.x - from.x) * k, y: from.y + (to.y - from.y) * k)
    }
    /// Which way it runs.
    var right: Bool { to.x >= from.x }
    mutating func step(_ dt: Double) { time = min(length, time + max(0, dt)) }
}

/// Where it hides: against the nearer side of the screen, at the same height. `right`: the right-hand side.
enum Hide {
    static let run = 900.0, walk = 260.0
    static func spot(_ frame: CGRect, area: CGRect) -> (at: CGPoint, right: Bool) {
        let right = frame.midX >= area.midX
        let x = right ? max(area.minX, area.maxX - frame.width) : area.minX
        let y = min(max(frame.minY, area.minY), max(area.minY, area.maxY - frame.height))
        return (CGPoint(x: x, y: y), right)
    }
    /// How far the figure slides past the side of the window (and so out of sight): a share of the window's width.
    static func tuck(ducked: Bool) -> Double { ducked ? 0.56 : 0.4 }
}

/// The pointer going round and round it: twice round within a few seconds, at a fair distance, makes it dizzy.
struct Circling: Equatable {
    private var turns: [(t: Double, total: Double)] = []
    private var last: Double?, total = 0.0
    static let inner = 60.0, outer = 360.0, rounds = 2.0, within = 5.0
    static func == (a: Circling, b: Circling) -> Bool { a.total == b.total && a.last == b.last }
    /// The pointer at `dx, dy` from its middle. True when it has gone round enough.
    mutating func move(dx: Double, dy: Double, now: Double) -> Bool {
        let r = hypot(dx, dy)
        guard r >= Self.inner, r <= Self.outer else { reset(); return false }
        let a = atan2(dy, dx)
        if let l = last {
            var d = a - l
            if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
            total += d
        }
        last = a
        turns = turns.filter { now - $0.t <= Self.within } + [(now, total)]
        // Round the same way: the angle covered over the last few seconds.
        guard let first = turns.first, abs(total - first.total) >= Self.rounds * 2 * .pi else { return false }
        reset()
        return true
    }
    mutating func reset() { turns = []; last = nil; total = 0 }
}

/// Where it was put down by hand.
enum Edge {
    /// The top of the window this close to the top of the screen: it grabs the edge and hangs there.
    static let reach = 36.0
    /// Put down by hand with its feet this close to the floor: it lies in the sun.
    static let floor = 6.0
    static func top(_ frame: CGRect, area: CGRect) -> Bool { frame.maxY >= area.maxY - reach }
    static func bottom(_ frame: CGRect, area: CGRect) -> Bool { frame.minY <= area.minY + floor }
    /// Hanging from the top of the screen: the window goes up until its bar is at the edge (the hands may go a little
    /// past it, onto the menu bar).
    static func hang(_ frame: CGRect, area: CGRect, bar: CGFloat) -> CGPoint {
        CGPoint(x: frame.minX, y: area.maxY - bar)
    }
}

/// Left alone: nobody clicked, stroked, carried, fed or talked to it for an hour while you were at the Mac.
enum Lonely {
    static let after = 3600.0
    static func now(touched: Double, now: Double, awake: Bool) -> Bool { awake && now - touched >= after }
}

/// After midnight and still working: a yawn and a coffee, once a night.
struct NightOwl: Equatable {
    /// The small hours, and how recently the keyboard or mouse was used to count as working.
    static let hours = 0..<5, busyWithin = 60.0
    private(set) var lastNight: Int?
    /// `day`: the date's day number; `hour`: 0...23; `idle`: seconds since the last key or mouse event. True once a night.
    mutating func due(day: Int, hour: Int, idle: Double) -> Bool {
        guard Self.hours.contains(hour), idle < Self.busyWithin, lastNight != day else { return false }
        lastNight = day
        return true
    }
}
