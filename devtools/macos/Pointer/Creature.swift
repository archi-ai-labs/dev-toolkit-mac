import CoreGraphics
import simd

/// The animal that lives beside the pointer: where it is and which picture it shows, without drawing it (CreatureArt does) and
/// without knowing the Mac. Points, y down. The real pointer stays the system's own, so aiming is never late; only the animal follows.
struct Creature {
    enum Kind: String, CaseIterable { case octopus, cat }

    /// What it does. Every picture stays for one beat.
    enum Pose: CaseIterable {
        case rest, go, pat, wait, sleep
        var frames: Int { switch self { case .rest: 4; case .go: 6; case .pat: 1; case .wait: 6; case .sleep: 2 } }
        var beat: Float { switch self { case .rest: 0.3; case .go: 0.07; case .pat: 10; case .wait: 0.1; case .sleep: 1.1 } }
    }

    /// What the pointer does. `text`: over something to read or write, so the animal goes faint.
    /// `room`: which way there is space for the body, -1 near the right or the lower edge of the screen, 0 for either side.
    struct Input { var at: SIMD2<Float>; var pressed = false; var waiting = false; var text = false; var room = SIMD2<Float>(0, 1) }

    let kind: Kind
    private(set) var body: SIMD2<Float>
    private(set) var pose = Pose.rest
    private(set) var facesRight = false
    /// Clicks so far: each leaves a mark for a moment.
    private(set) var clicks = 0
    /// Seconds since the pointer last did anything.
    private(set) var idle: Float = 0
    private var speed = SIMD2<Float>.zero, age: Float = 0, time: Float = 0, patting: Float = 0
    private var going = false, was: Input

    static let sleepAfter: Float = 9, goneAfter: Float = 25
    static let reach: Float = 95   // the body is never farther from the pointer than this
    static let slack: Float = 22   // small moves of the hand do not make it get up

    init(_ kind: Kind, at: SIMD2<Float>) { self.kind = kind; body = at + SIMD2(32, 24); was = Input(at: at) }

    var gone: Bool { idle > Self.goneAfter }
    var strength: Float { gone ? 0 : was.text ? 0.32 : 1 }
    var frame: Int { Int(age / pose.beat) % pose.frames }
    /// Eyes shut for one beat now and then.
    var blinks: Bool { pose == .rest && Int(age / pose.beat) % 14 == 13 }
    /// Seconds until there is another picture to show; nil while it moves over the screen, endless once it is gone.
    var pause: Float? {
        if going { return nil }
        if gone { return .infinity }
        let next = pose.beat - age.truncatingRemainder(dividingBy: pose.beat)
        return max(0.02, patting > 0 ? min(patting, next) : next)
    }

    mutating func step(_ dt: Float, _ input: Input) {
        let dt = max(dt, 0.001), before = pose
        time += dt; age += dt; patting = max(0, patting - dt)
        if simd_distance(input.at, was.at) > 0.5 || input.pressed || input.waiting { idle = 0 } else { idle += dt }
        if input.pressed && !was.pressed { clicks += 1; patting = 0.24 }
        was = input
        move(min(dt, 0.05))
        let busy = input.waiting && kind == .octopus
        pose = going && !busy ? .go : busy ? .wait : input.pressed || patting > 0 ? .pat : idle > Self.sleepAfter ? .sleep : .rest
        if pose != before { age = 0 }
        if going && abs(speed.x) > 25 { facesRight = speed.x > 0 } else if !going { facesRight = input.at.x > body.x }
    }

    private mutating func move(_ dt: Float) {
        let at = was.at, side: Float = was.room.x != 0 ? was.room.x : body.x >= at.x ? 1 : -1
        var goal = at + SIMD2(32 * side, 24 * was.room.y)
        let circles = was.waiting && kind == .cat   // runs round the pointer
        if circles { goal = at + SIMD2(cos(time * 4.4) * 40, 10 + sin(time * 4.4) * 26) }
        let way = goal - body, d = simd_length(way)
        if circles || d > Self.slack { going = true } else if d < 2 { going = false }
        if going {
            speed += (way / max(d, 0.001) * min(d * 9, 2000) - speed) * (1 - exp(-16 * dt))
            body += speed * dt
        } else { speed = .zero }
        let away = body - at, l = simd_length(away)
        if l > Self.reach { body = at + away / l * Self.reach }
    }
}
