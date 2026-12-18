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

/// What it is going through after rough handling. Each phase ends by itself in time, except that a sulk wants three
/// clicks (three bites of a biscuit), or gives up after a long while.
struct Antics: Equatable {
    enum Phase: Equatable {
        case calm, dizzy, hurt
        /// `fed`: clicks so far, 0...2. 0 is its back to you; 1 a glance over the shoulder; 2 half turned round.
        case sulking(fed: Int)
        case eating
    }
    private(set) var phase = Phase.calm
    private(set) var since = 0.0
    static let dizzyFor = 3.0, hurtFor = 1.3, eatFor = 2.6, sulkAtMost = 300.0
    static let bites = 3

    var busy: Bool { phase != .calm }

    /// Back on the ground after a throw.
    mutating func landed(_ toss: Toss, now: Double) { if toss == .wild { go(.dizzy, now) } }

    /// A click on it. Returns true when the click belongs to the sulk (so it must not open the chat).
    mutating func click(now: Double) -> Bool {
        switch phase {
        case .calm: return false
        case .sulking(let fed): go(fed + 1 >= Self.bites ? .eating : .sulking(fed: fed + 1), now); return true
        case .dizzy, .hurt, .eating: return true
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
        default: return false
        }
        return true
    }

    /// Stops whatever it was going through (it was switched off, or put away).
    mutating func end(now: Double) { if phase != .calm { go(.calm, now) } }

    private mutating func go(_ p: Phase, _ now: Double) { phase = p; since = now }

    /// The face for this phase; nil when calm.
    var mood: Mood? {
        switch phase {
        case .calm: nil
        case .dizzy: .dizzy
        case .hurt: .worried
        case .sulking: .sulking
        case .eating: .eating
        }
    }

    /// How far its face is turned away: 1 is its back to you.
    var away: Double {
        guard case .sulking(let fed) = phase else { return 0 }
        return [1, 0.62, 0.3][min(fed, 2)]
    }
}
