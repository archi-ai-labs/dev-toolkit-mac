import CoreGraphics
import simd

/// The cat that lives beside the pointer: where it is and which picture it shows, without drawing it (CreatureArt does) and
/// without knowing the Mac. Points, y down. The real pointer stays the system's own, so aiming is never late; only the cat follows.
struct Creature {
    enum Pose: CaseIterable {
        case stand, sit, sleep, walk, dash, up, down, pat, carry, climb, meow, wait
        var frames: Int { switch self { case .walk: 4; case .wait: 8; case .dash, .up, .down, .climb: 2; default: 1 } }
        var beat: Float { switch self { case .walk: 0.08; case .up, .down: 0.12; default: 0.1 } }
    }

    /// What the pointer does. `text`: over something to read or write, so the cat goes faint. `scrolled`, `louder`: since the last look.
    /// `room`: where there is space for the body: x -1 near the right edge, 1 near the left one, else 0; y 1 near the top, else -1.
    struct Input { var at: SIMD2<Float>; var pressed = false; var scrolled = false; var louder = false; var waiting = false; var text = false; var room = SIMD2<Float>(0, -1) }

    private(set) var body: SIMD2<Float>
    private(set) var pose = Pose.stand
    private(set) var facesRight = false
    /// Clicks so far: each leaves a mark for a moment.
    private(set) var clicks = 0
    /// Seconds since the pointer last did anything.
    private(set) var idle: Float = 0
    private var speed = SIMD2<Float>.zero, age: Float = 0
    private var patting: Float = 0, climbing: Float = 0, calling: Float = 0
    private var going = false, carries = false, pressedAt = SIMD2<Float>.zero, was: Input

    static let sitAfter: Float = 2.5, sleepAfter: Float = 9, goneAfter: Float = 25
    static let reach: Float = 95     // the body is never farther from the pointer than this
    static let slack: Float = 12     // small moves of the hand do not make it get up
    static let beside = SIMD2<Float>(25, 26), mouth = SIMD2<Float>(23, 8)   // from its middle to the pointer

    init(at: SIMD2<Float>) { body = at + SIMD2(Self.beside.x, -Self.beside.y); was = Input(at: at) }

    var gone: Bool { idle > Self.goneAfter }
    var strength: Float { gone ? 0 : was.text ? 0.3 : 1 }
    var frame: Int { Int(age / pose.beat) % pose.frames }
    /// Seconds until there is another picture to show; nil while it moves over the screen, endless once it is gone.
    var pause: Float? {
        if going || carries { return nil }
        if gone { return .infinity }
        if pose.frames > 1 { return max(0.02, pose.beat - age.truncatingRemainder(dividingBy: pose.beat)) }
        let short = [patting, climbing, calling].filter { $0 > 0 }.min()
        let next = short ?? ([Self.sitAfter, Self.sleepAfter, Self.goneAfter].first { $0 >= idle } ?? idle) - idle
        return max(0.02, next + 0.01)
    }

    mutating func step(_ dt: Float, _ input: Input) {
        let dt = max(dt, 0.001), before = pose
        age += dt; patting = max(0, patting - dt); climbing = max(0, climbing - dt); calling = max(0, calling - dt)
        if simd_distance(input.at, was.at) > 0.5 || input.pressed || input.scrolled || input.louder || input.waiting { idle = 0 } else { idle += dt }
        if input.pressed && !was.pressed { clicks += 1; patting = 0.24; pressedAt = input.at }
        if input.scrolled { climbing = 0.35 }
        if input.louder { calling = 1.1 }
        carries = input.pressed && (carries || simd_distance(input.at, pressedAt) > 6)
        was = input
        move(min(dt, 0.05))
        pose = carries ? .carry : calling > 0 ? .meow : input.waiting ? .wait : going ? gait() : climbing > 0 ? .climb : input.pressed || patting > 0 ? .pat
            : idle > Self.sleepAfter ? .sleep : idle > Self.sitAfter ? .sit : .stand
        if pose != before { age = 0 }
    }

    /// From behind on the way up, from the front on the way down, stretched out when it has to hurry.
    private func gait() -> Pose {
        let x = abs(speed.x), y = abs(speed.y), quick = simd_length(speed)
        let steep = pose == .up || pose == .down ? y > x * 0.9 : y > x * 1.4   // does not flicker between two views
        if steep { return speed.y < 0 ? .up : .down }
        return quick > (pose == .dash ? 420 : 620) ? .dash : .walk
    }

    private mutating func move(_ dt: Float) {
        let at = was.at, side: Float = was.room.x != 0 ? was.room.x : body.x >= at.x ? 1 : -1
        if carries {   // the thing is in its mouth, so it goes where the hand goes
            let goal = at + SIMD2(Self.mouth.x * side, -Self.mouth.y)
            body += (goal - body) * (1 - exp(-30 * dt)); facesRight = side < 0; going = false; speed = .zero
        } else {
            let goal = at + Self.beside * SIMD2(side, was.room.y), way = goal - body, d = simd_length(way)
            if d > Self.slack { going = true } else if d < 1.5 { going = false }
            if going {
                speed += (way / max(d, 0.001) * min(d * 11, 2600) - speed) * (1 - exp(-20 * dt))
                body += speed * dt
                if abs(speed.x) > 25 { facesRight = speed.x > 0 }
            } else { speed = .zero; facesRight = at.x > body.x }
        }
        let away = body - at, l = simd_length(away)
        if l > Self.reach { body = at + away / l * Self.reach }
    }
}
