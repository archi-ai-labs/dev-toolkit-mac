import CoreGraphics
import Foundation

// The floating buddy's face as numbers: no AppKit, no clock, no screen. Tested in Tests/Buddy.

/// What the buddy is feeling. Each one follows a real state (see BuddyController), never a random show.
enum Mood: String, CaseIterable {
    case bored, curious, sleepy, happy, surprised, annoyed, thinking, working, asking, worried
    /// The answer is coming in. The next three are what thinking looks like when it takes a while (see ThinkingScene).
    case talking, reading, scratching, itching
    /// Picked up and carried to another spot.
    case carried
    /// Out for a stroll, and the two moves it makes when you have worked a long time without a break (see Workout).
    case walking, pullUp, drinking
    /// Thrown too hard: eyes rolling; then its back to you until you win it round with a biscuit (see Antics).
    case dizzy, sulking, eating
    /// Stroked on and on: giggling, then a sneeze. Poked in its sleep: a jump (see Antics).
    case giggling, sneezing, startled
    /// Hanging from the top of the screen; lying in the sun; asleep in your hand; left alone; a yawn; a full belly.
    case hanging, basking, dozing, lonely, yawning, full
}

/// Every number the drawing needs. Moods are points in this space and the face glides between them.
struct FaceParams: Equatable {
    /// 0 = wide open, 1 = shut. At rest the eyes are open and calm.
    var lid: Double = 0.14
    /// Lower lid, pushed up by a smile.
    var lowerLid: Double = 0
    /// Radians, mirrored between the eyes: positive drops the outer corner (worried), negative the inner one (cross).
    var lidTilt: Double = 0
    var pupil: Double = 1
    var browRaise: Double = 0
    /// Extra raise of the left brow only: the "oh really" look.
    var browSkew: Double = 0
    var browTilt: Double = 0
    var mouthWidth: Double = 15
    var mouthOpen: Double = 1
    /// Positive smiles, negative frowns.
    var mouthCurve: Double = 2.5
    var blush: Double = 0
    /// Vertical stretch of the whole body: a small jump when surprised.
    var stretch: Double = 0
    /// 0 = arms hang, 1 = arms up.
    var arms: Double = 0
    /// 1 = slumped and asleep.
    var rest: Double = 0
    /// 1 = an open book in both hands, and reading glasses.
    var book: Double = 0
    /// 1 = the right hand is at the head, or at the ear as far as `ear` goes.
    var scratch: Double = 0
    var ear: Double = 0
    /// 1 = dangling from somebody's hand.
    var held: Double = 0
    /// This moment of the struggle, -1...1: one arm goes up while the other comes down, and the legs kick. Set by `alive`.
    var flail: Double = 0
    var kick: Double = 0
    /// 1 = walking: the legs step and the arms swing. `stride`, -1...1, is where the step is; set by `alive`.
    var walk: Double = 0
    var stride: Double = 0
    /// 1 = hanging from a bar with both hands. `lift`, 0...1, is how far it has pulled itself up; set by `alive`.
    var bar: Double = 0
    var lift: Double = 0
    /// 1 = a glass of water at the mouth in the right hand. `sip`, 0...1, is how far it is tipped; set by `alive`.
    var glass: Double = 0
    var sip: Double = 0
    /// How red the eyes of an angry Archi are: 0 still green, 1 red, more while it works itself up.
    var ire: Double = 1
    /// How far the face is turned away: 1 shows only the back of the head. Sulking.
    var away: Double = 0
    /// 1 = spirals for eyes (dizzy); `roll`, radians, is how far they have turned. Set by `alive`.
    var whirl: Double = 0
    var roll: Double = 0
    /// 1 = hanging from the edge of the screen, not from a bar: the bar is not drawn.
    var ledge: Double = 0
    /// The hand a holiday scene has borrowed (BuddyHoliday): 1 the right one, -1 the left one. The body leaves it out.
    var taken: Double = 0

    static func of(_ mood: Mood) -> FaceParams {
        switch mood {
        case .bored: FaceParams()
        case .curious: FaceParams(lid: 0.08, pupil: 1.1, browRaise: 3, browSkew: 2.5, mouthWidth: 11, mouthOpen: 4, mouthCurve: 0)
        case .sleepy: FaceParams(lid: 0.8, lidTilt: 0.06, pupil: 0.95, browRaise: -3, mouthWidth: 9, mouthOpen: 2.4, mouthCurve: 0, rest: 1)
        case .happy: FaceParams(lid: 0.12, lowerLid: 0.42, pupil: 1.12, browRaise: 4, mouthWidth: 25, mouthOpen: 4.5, mouthCurve: 7, blush: 1, arms: 1)
        case .surprised: FaceParams(lid: -0.05, pupil: 0.72, browRaise: 8, mouthWidth: 13, mouthOpen: 9, mouthCurve: 0, stretch: 0.06, arms: 0.75)
        case .annoyed: FaceParams(lid: 0.42, lidTilt: -0.24, pupil: 0.9, browRaise: -4, browTilt: -0.34, mouthWidth: 17, mouthOpen: 0.8, mouthCurve: -4)
        case .thinking: FaceParams(lid: 0.24, pupil: 0.95, browRaise: 1, browSkew: 5, mouthWidth: 12, mouthOpen: 1, mouthCurve: -1)
        case .working: FaceParams(lid: 0.3, lowerLid: 0.12, lidTilt: -0.1, browRaise: -2, browTilt: -0.14, mouthWidth: 13, mouthOpen: 0.9, mouthCurve: 1.5)
        case .asking: FaceParams(lid: 0.05, pupil: 1.16, browRaise: 5, browSkew: 3, browTilt: 0.14, mouthWidth: 10, mouthOpen: 5, mouthCurve: 0, arms: 0.5)
        case .worried: FaceParams(lid: 0.2, lidTilt: 0.2, browRaise: 4, browTilt: 0.34, mouthWidth: 18, mouthOpen: 1, mouthCurve: -5)
        case .talking: FaceParams(lid: 0.1, pupil: 1.05, browRaise: 3, mouthWidth: 19, mouthOpen: 3.6, mouthCurve: 4, blush: 0.35, arms: 0.25)
        case .reading: FaceParams(lid: 0.24, browRaise: 2, mouthWidth: 10, mouthOpen: 1, mouthCurve: 0.6, book: 1)
        case .scratching: FaceParams(lid: 0.18, pupil: 0.92, browRaise: 3, browSkew: 5, browTilt: 0.12, mouthWidth: 14, mouthOpen: 1, mouthCurve: -3, scratch: 1)
        case .itching: FaceParams(lid: 0.8, browRaise: 2, mouthWidth: 16, mouthOpen: 1, mouthCurve: 4, blush: 0.5, scratch: 1, ear: 1)
        case .carried: FaceParams(lid: -0.03, pupil: 0.82, browRaise: 6, browTilt: 0.2, mouthWidth: 22, mouthOpen: 5.4, mouthCurve: 3, stretch: 0.04, arms: 0.55, held: 1)
        case .walking: FaceParams(lid: 0.1, pupil: 1.05, browRaise: 2, mouthWidth: 16, mouthOpen: 1.2, mouthCurve: 4.5, blush: 0.3, walk: 1)
        case .pullUp: FaceParams(lid: 0.34, lidTilt: -0.08, browRaise: -1, browTilt: -0.16, mouthWidth: 15, mouthOpen: 1, mouthCurve: -1.5, blush: 0.7, bar: 1)
        case .drinking: FaceParams(lid: 0.62, lowerLid: 0.2, browRaise: 2, mouthWidth: 8, mouthOpen: 3, mouthCurve: 0, blush: 0.3, glass: 1)
        case .dizzy: FaceParams(lid: 0.22, pupil: 0.78, browRaise: 3, browSkew: 3, browTilt: 0.22, mouthWidth: 18, mouthOpen: 1.6, mouthCurve: -2.5, stretch: -0.02, arms: 0.3, whirl: 1)
        case .sulking: FaceParams(lid: 0.4, lidTilt: -0.2, pupil: 0.9, browRaise: -3, browTilt: -0.3, mouthWidth: 12, mouthOpen: 1, mouthCurve: -3.5, blush: 0.45, away: 1)
        case .eating: FaceParams(lid: 0.3, lowerLid: 0.36, pupil: 1.05, browRaise: 3, mouthWidth: 14, mouthOpen: 2.6, mouthCurve: 1.5, blush: 0.9, arms: 0.4)
        case .giggling: FaceParams(lid: 0.72, lowerLid: 0.55, pupil: 1.05, browRaise: 5, browTilt: 0.12, mouthWidth: 24, mouthOpen: 6, mouthCurve: 7.5, blush: 1, arms: 0.85)
        case .sneezing: FaceParams(lid: 0.5, lidTilt: 0.1, pupil: 0.9, browRaise: 6, browTilt: 0.2, mouthWidth: 14, mouthOpen: 5, mouthCurve: -0.5, blush: 0.6, stretch: 0.04, arms: 0.2)
        case .startled: FaceParams(lid: -0.1, pupil: 0.55, browRaise: 10, mouthWidth: 12, mouthOpen: 8, mouthCurve: -1, stretch: 0.1, arms: 1)
        case .hanging: FaceParams(lid: 0.04, pupil: 0.9, browRaise: 6, browTilt: 0.26, mouthWidth: 13, mouthOpen: 3.5, mouthCurve: -2, blush: 0.5, bar: 1, ledge: 1)
        case .basking: FaceParams(lid: 1, lowerLid: 0.2, browRaise: 2, mouthWidth: 18, mouthOpen: 1.2, mouthCurve: 6, blush: 0.8, arms: 1, rest: 0.55)
        case .dozing: FaceParams(lid: 1, browRaise: -1, mouthWidth: 8, mouthOpen: 2.4, mouthCurve: 0, blush: 0.4, arms: 0.2, held: 1)
        case .lonely: FaceParams(lid: 0.38, lidTilt: 0.2, pupil: 1.05, browRaise: 3, browTilt: 0.32, mouthWidth: 10, mouthOpen: 1, mouthCurve: -3)
        case .yawning: FaceParams(lid: 0.95, browRaise: 4, mouthWidth: 15, mouthOpen: 8.5, mouthCurve: 0, stretch: 0.07, arms: 1)
        case .full: FaceParams(lid: 0.45, lowerLid: 0.3, browRaise: 1, mouthWidth: 17, mouthOpen: 1, mouthCurve: 3.5, blush: 0.85, stretch: -0.09, arms: 0.15)
        }
    }

    /// With the movement of this moment: a speaking mouth, and a body that bobs along.
    func alive(_ mood: Mood, _ beat: Double) -> FaceParams {
        var p = self
        if mood == .carried { p.flail = held * 0.5 * sin(beat * 15); p.kick = held * sin(beat * 15 + 1.1); return p }
        if walk > 0.02 { p.stride = sin(beat * 2 * .pi * Walking.cadence); p.flail = 0.22 * walk * p.stride }
        if bar > 0.02 { p.lift = Workout.lift(beat) }
        if glass > 0.02 { p.sip = Workout.sip(beat) }
        if whirl > 0.5 { p.roll = -beat * 7 }
        if mood == .eating, beat > 0 { p.mouthOpen = 1 + 2.4 * abs(sin(beat * 9)); return p }   // chewing
        if mood == .giggling, beat > 0 {   // shaking with laughter
            p.mouthOpen = 4.5 + 2.5 * abs(sin(beat * 12)); p.stretch += 0.022 * sin(beat * 19); return p
        }
        if mood == .full, beat >= Antics.burpAt, beat < Antics.burpAt + 0.45 { p.mouthOpen = 6; p.mouthWidth = 11; p.lid = 0.8; p.stretch = -0.04; return p }   // burp
        if mood == .yawning, beat > 0 { p.mouthOpen = 5 + 3.5 * min(1, beat / 0.8) * (beat > 1.9 ? max(0, (2.4 - beat) / 0.5) : 1); return p }
        if mood == .sneezing {
            // Ah... (eyes half shut, breath in, it rises), then choo: screwed shut, squashed down.
            if beat < Sneeze.ah { p.lid = 0.45 + 0.3 * beat / Sneeze.ah; p.mouthOpen = 4 + 3 * beat / Sneeze.ah; p.stretch = 0.03 + 0.04 * beat / Sneeze.ah }
            else { p.lid = 1; p.lowerLid = 0.3; p.browRaise = -2; p.browTilt = -0.1; p.mouthWidth = 17; p.mouthOpen = 2.4; p.mouthCurve = 0; p.stretch = -0.07; p.arms = 0.7 }
            return p
        }
        guard mood == .talking, beat > 0 else { return p }
        p.mouthOpen = Beat.mouth(beat); p.stretch += 0.006 * (p.mouthOpen - 1)
        return p
    }

    private static let fields: [WritableKeyPath<FaceParams, Double>] = [
        \.lid, \.lowerLid, \.lidTilt, \.pupil, \.browRaise, \.browSkew, \.browTilt, \.mouthWidth, \.mouthOpen, \.mouthCurve, \.blush, \.stretch, \.arms, \.rest, \.book, \.scratch, \.ear, \.held,
        \.walk, \.bar, \.glass, \.away, \.whirl, \.ledge,
    ]

    /// Moves a share `k` (0...1) of the way to `target`. Snaps when close, so a settled face stops redrawing.
    func eased(to target: FaceParams, _ k: Double) -> FaceParams {
        var out = self, far = false
        for f in Self.fields {
            let gap = target[keyPath: f] - out[keyPath: f]
            out[keyPath: f] += gap * k
            if abs(gap) > 0.004 { far = true }
        }
        return far ? out : target
    }
}

/// What a long wait looks like: every question opens with another act, and they take turns until the answer comes.
enum ThinkingScene {
    private static let acts: [(mood: Mood, length: Double)] = [(.reading, 6.4), (.scratching, 2.6), (.reading, 6.4), (.itching, 2.6)]
    static let pause = 0.4

    /// `turn`: how many questions came before this one.
    static func pick(after seconds: Double, turn: Int) -> Mood {
        guard seconds >= pause else { return .thinking }
        let round = acts.reduce(0) { $0 + $1.length }
        // The first act may start in the middle of the round; go there, then walk on.
        var left = (seconds - pause).truncatingRemainder(dividingBy: round), i = turn % acts.count
        while left >= acts[i].length { left -= acts[i].length; i = (i + 1) % acts.count }
        return acts[i].mood
    }
}

/// The small repeated movements: the mouth of speech, a hand that scratches, a page that turns. Time comes in steps, so
/// nothing is drawn more often than it has to be.
enum Beat {
    static let page = 2.2, flip = 0.5
    /// Jumps of the eyes along a line, per second.
    static let glances = 1.8
    static let acts: Set<Mood> = [.talking, .reading, .scratching, .itching, .pullUp, .drinking, .eating, .giggling]   // .carried wants every frame; .walking too, for the bob of the window
    /// Seconds since the mood began, in steps. While a page lies still, so does this.
    static func at(_ mood: Mood, _ t: Double) -> Double {
        switch mood {
        case .talking: (t * 10).rounded(.down) / 10
        case .carried: (t * 30).rounded(.down) / 30
        case .scratching, .itching, .walking, .pullUp, .drinking, .eating, .giggling, .sneezing, .full, .yawning: (t * 15).rounded(.down) / 15
        case .dizzy: (t * 24).rounded(.down) / 24   // the eyes roll round
        case .reading: (t / page).rounded(.down) + (min(1, t.truncatingRemainder(dividingBy: page) / flip) * 8).rounded(.down) / 8
        default: 0
        }
    }
    /// The same for a solid character, whose arms swing: every frame while it acts, and a wave when it is glad.
    static let wave = 2.4
    static func smooth(_ mood: Mood, _ t: Double) -> Double {
        switch mood {
        case .happy: (min(t, wave) * 30).rounded(.down) / 30
        case .talking, .scratching, .itching, .walking, .pullUp, .drinking, .eating, .giggling: (t * 30).rounded(.down) / 30
        default: at(mood, t)
        }
    }
    /// A solid character with a manner of its own (Archi) moves a little now and then while it stands about: an act of `idleFor`
    /// seconds, each time the next of `idleActs`, after a rest that is never the same twice running. In a rest it is as still as the others.
    static let idleRests = [12.0, 23, 17, 29, 19, 26, 15], idleFor = 4.0, idleActs = 5
    /// Pictures a second of each act: the breath, the watch and the fists on the hips are slow.
    static let idleRates = [30.0, 20, 20, 30, 20]
    /// When act number `turn` (0...) begins.
    static func idleStart(_ turn: Int) -> Double {
        let n = idleRests.count, round = idleRests.reduce(0, +) + idleFor * Double(n)
        return Double(turn / n) * round + idleRests[...(turn % n)].reduce(0, +) + idleFor * Double(turn % n)
    }
    /// The last act that has begun by `t`, or nil in the first rest.
    private static func idleTurn(_ t: Double) -> Int? {
        let n = idleRests.count, round = idleRests.reduce(0, +) + idleFor * Double(n)
        let from = max(0, Int(t / round)) * n
        return (max(0, from - 1)..<(from + n)).last { idleStart($0) <= t }
    }
    static func idle(_ t: Double) -> Double {
        guard let turn = idleTurn(t) else { return 0 }
        let start = idleStart(turn), into = t - start, rate = idleRates[turn % idleActs]
        return into > 0 && into < idleFor ? ((start + (into * rate).rounded(.down) / rate) * 1000).rounded() / 1000 : 0
    }
    /// Which act that is, and how far along (0...1).
    static func act(_ beat: Double) -> (Int, Double)? {
        guard beat > 0, let turn = idleTurn(beat + 0.001) else { return nil }
        return (turn % idleActs, min(1, max(0, (beat - idleStart(turn)) / idleFor)))
    }
    /// How far the mouth is open while speaking: syllables of different sizes, with a short breath now and then.
    static func mouth(_ beat: Double) -> Double {
        guard beat.truncatingRemainder(dividingBy: 2.3) < 2 else { return 1 }
        return 1.2 + 4 * abs(sin(beat * 8.1) * 0.65 + sin(beat * 13.7 + 1) * 0.35)
    }
    /// Along the line and back to the start of the next one, towards the page.
    static func line(_ t: Double) -> CGVector { CGVector(dx: -4.5 + 3 * (t * glances).rounded(.down).truncatingRemainder(dividingBy: 4), dy: -6) }
}

/// A sneeze: the breath in, then the sneeze itself.
enum Sneeze {
    /// Seconds of "ah...".
    static let ah = 0.85
}

/// A stroll: steps, the bob of each step and the lean into it. The window itself is moved by BuddyLife.
enum Walking {
    /// Whole steps a second (left and right), and how fast the window goes along, in points a second.
    static let cadence = 1.0, speed = 62.0
    /// Up and down with each step, in canvas units: twice a cycle, highest between the steps. A character without legs
    /// hops instead, higher.
    static func bob(_ stride: Double, legs: Bool) -> Double { (legs ? 3.2 : 7) * (1 - abs(stride)) }
    /// Degrees it leans into the way it goes: a little, and a little more mid-step.
    static func lean(toRight: Bool, _ stride: Double) -> Double { (toRight ? -1 : 1) * (4 + 1.5 * abs(stride)) }
    /// Along the way, 0...1 of the distance at 0...1 of the time: eases in and out over the first and last fifth.
    static func along(_ t: Double) -> Double {
        let t = min(1, max(0, t)), e = 0.2, v = 1 / (1 - e)        // top speed, so the whole way is covered
        if t < e { return v * t * t / (2 * e) }
        if t > 1 - e { let r = 1 - t; return 1 - v * r * r / (2 * e) }
        return v * (t - e / 2)
    }
}

/// What it does when you have worked a long time without a break: three pull-ups on a bar, then a glass of water.
/// It shows you rather than tells you; a short line says why.
enum Workout {
    static let reps = 3, rep = 1.7, hang = 0.5, drink = 4.2
    /// How far the body hangs below where it stands, in canvas units, when the arms are straight.
    static let drop = 12.0
    /// Seconds for the whole routine.
    static var length: Double { hang + Double(reps) * rep + drink }
    /// What it is doing `t` seconds in; nil when it is over.
    static func mood(at t: Double) -> Mood? {
        if t < 0 { return nil }
        if t < hang + Double(reps) * rep { return .pullUp }
        if t < length { return .drinking }
        return nil
    }
    /// How far it has pulled up, 0...1: up quickly, a breath at the top, down slowly. `beat` counts from the start.
    static func lift(_ beat: Double) -> Double {
        let t = beat - hang
        guard t > 0, t < Double(reps) * rep else { return 0 }
        let p = t.truncatingRemainder(dividingBy: rep) / rep
        func smooth(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * (3 - 2 * x) }
        if p < 0.35 { return smooth(p / 0.35) }
        if p < 0.5 { return 1 }
        return 1 - smooth((p - 0.5) / 0.5)
    }
    /// How far the glass is tipped, 0...1: raised, three sips, lowered. `beat` counts from the start of drinking.
    static func sip(_ beat: Double) -> Double {
        let t = beat
        guard t > 0 else { return 0 }
        if t < 0.6 { return 0.35 * t / 0.6 }
        if t > drink - 0.6 { return max(0, 0.35 * (drink - t) / 0.6) }
        return 0.35 + 0.65 * abs(sin((t - 0.6) / (drink - 1.2) * 3 * .pi))
    }
}

/// How long you have worked without a break, from how long the keyboard and mouse have been still. Five quiet minutes
/// count as a break. Once you have gone on for `due` without one, it nudges once, then again after another stretch.
struct WorkStreak: Equatable {
    static let rest = 300.0, due = 50 * 60.0
    private(set) var since: Double?
    private(set) var nudged = -Double.infinity
    private var fed: Double?

    /// `idle`: seconds since the last key or mouse event. True when it is time to nudge, which it then counts as done.
    /// A long gap between two feeds is the Mac asleep: that was a break too.
    mutating func feed(idle: Double, now: Double) -> Bool {
        defer { fed = now }
        if idle >= Self.rest || fed.map({ now - $0 >= Self.rest }) == true { since = nil; nudged = -.infinity; if idle >= Self.rest { return false } }
        let start = since ?? now - idle
        since = start
        guard idle < 60, now - start >= Self.due, now - nudged >= Self.due else { return false }
        nudged = now
        return true
    }
    /// Minutes worked so far, for the words.
    func minutes(now: Double) -> Int { since.map { Int((now - $0) / 60) } ?? 0 }
}

/// The body hanging from the hand that carries it: it trails behind, overshoots when the hand stops, and comes to rest.
struct Swing: Equatable {
    /// Radians, counterclockwise. Negative while the hand goes right: the body is left behind.
    private(set) var angle = 0.0
    private var speed = 0.0
    static let limit = 0.42
    private static let pull = 10.0, drag = 4.4

    var still: Bool { angle == 0 && speed == 0 }

    /// `hand`: how fast the hand goes sideways, points per second. `wriggle`: a small push of its own.
    mutating func step(hand: Double, wriggle: Double = 0, dt: Double) {
        let aim = max(-0.36, min(0.36, -hand / 2400)) + wriggle
        // Short steps, so a late frame never throws it off.
        let n = max(1, Int((dt * 120).rounded(.up))), h = dt / Double(n)
        for _ in 0..<n {
            speed += (Self.pull * Self.pull * (aim - angle) - Self.drag * speed) * h
            angle += speed * h
            if abs(angle) > Self.limit { angle = angle < 0 ? -Self.limit : Self.limit; speed = 0 }
        }
        if aim == 0, abs(angle) < 0.006, abs(speed) < 0.05 { self = Swing() }
    }

    /// Turning around the middle instead of the grip keeps the whole body inside its window; moving the window by this much
    /// puts the grip back under the hand. `grip`: from the middle of the body.
    func shift(grip: CGVector) -> CGVector {
        CGVector(dx: grip.dx - (grip.dx * cos(angle) - grip.dy * sin(angle)), dy: grip.dy - (grip.dx * sin(angle) + grip.dy * cos(angle)))
    }
}

/// Where the pupils look.
enum Gaze {
    /// Offset from the eye's centre towards the cursor. Grows with distance, never past `reach`.
    static func offset(eye: CGPoint, cursor: CGPoint, reach: CGSize, softness: Double = 130) -> CGVector {
        let dx = cursor.x - eye.x, dy = cursor.y - eye.y, d = hypot(dx, dy)
        guard d > 0.5 else { return .zero }
        let k = 1 - exp(-d / softness)
        return CGVector(dx: dx / d * k * reach.width, dy: dy / d * k * reach.height)
    }

    /// Frame-rate independent easing: the share of the gap closed after `dt` seconds.
    static func share(dt: Double, time: Double) -> Double { 1 - exp(-max(dt, 0) / time) }

    static func eased(_ from: CGVector, to: CGVector, _ k: Double) -> CGVector {
        let gx = to.dx - from.dx, gy = to.dy - from.dy
        if abs(gx) < 0.03, abs(gy) < 0.03 { return to }
        return CGVector(dx: from.dx + gx * k, dy: from.dy + gy * k)
    }
}

/// How often the buddy looks around. Standing still with nothing moving, ten looks a second are enough to notice the pointer;
/// the first thing that moves brings the full rate back, so a blink or a turn of the eyes is as smooth as ever.
enum Pace {
    static let full = 1.0 / 30, still = 1.0 / 10
    /// Seconds without a change before it slows down.
    static let settle = 0.5
    /// Moods that hold still. The others have steps of their own to keep.
    static let restful: Set<Mood> = [.bored, .sleepy, .curious, .lonely]
    /// Following the pointer while the Mac is in trouble.
    static let eased = 1.0 / 15
    /// `acting`: pictures a second of the little act it is in the middle of, if any. `followed`: the pointer moves, which its eyes follow.
    static func next(_ mood: Mood, stillFor: Double, moving: Bool, ease: Ease = .full, acting: Double? = nil, followed: Bool = false) -> Double {
        guard !moving, restful.contains(mood) else { return full }
        if let acting, !followed, ease == .full { return max(full, 1 / acting) }
        return stillFor >= settle ? still : ease > .full ? eased : full
    }
    /// A turn of the eyes smaller than this, in canvas units, is under a third of a pixel: not worth a new picture.
    static let glance = 0.2
    static func seen(_ a: [CGVector], _ b: [CGVector]) -> Bool {
        a.count != b.count || zip(a, b).contains { abs($0.dx - $1.dx) >= glance || abs($0.dy - $1.dy) >= glance }
    }
}

/// Random blinks, now and then a double one.
struct Blinker {
    static let length = 0.17
    private(set) var next: Double
    private var started: Double?
    private var again = false
    private let random: (ClosedRange<Double>) -> Double

    init(now: Double, random: @escaping (ClosedRange<Double>) -> Double = { .random(in: $0) }) {
        self.random = random
        next = now + random(2...6)
    }

    /// 0 = open, 1 = shut, at time `now`.
    mutating func amount(now: Double) -> Double {
        if started == nil, now >= next { started = now }
        guard let s = started else { return 0 }
        let t = (now - s) / Self.length
        if t >= 1 {
            started = nil
            let double = !again && random(0...1) < 0.18
            again = double
            next = now + (double ? 0.09 : random(2...6))
            return 0
        }
        return t < 0.4 ? t / 0.4 : 1 - (t - 0.4) / 0.6
    }
}

/// Which mood shows when nothing is going on: bored, curious while the pointer is near, asleep after a quiet minute.
/// Standing about: it breathes, and every few seconds gives two little bounces, squashing down and springing up off its
/// feet. One loop of keyframes that Core Animation plays by itself. Pure. Tested in Tests/Buddy.
enum IdleBounce {
    static let period = 7.2
    /// Seconds into the loop, how far up in canvas units, and the squash (below 0 flatter, above 0 taller).
    static let keys: [(t: Double, up: Double, squash: Double)] = [
        (0.0, 0, 0), (1.4, 0, 0.012), (2.8, 0, 0), (4.2, 0, 0.012), (5.4, 0, 0),
        (5.62, 0, -0.06), (5.84, 2.6, 0.04), (6.04, 0, -0.045), (6.24, 1.3, 0.02), (6.46, 0, -0.012), (6.7, 0, 0),
        (period, 0, 0),
    ]
    /// A warrior does not bounce (Archi): it stands its ground and breathes, slow and deep.
    static let steadyPeriod = 5.2
    static let steadyKeys: [(t: Double, up: Double, squash: Double)] = [(0, 0, 0), (2.2, 0, 0.011), (2.7, 0, 0.011), (4.6, 0, 0), (steadyPeriod, 0, 0)]
    /// Quiet mode: slow breaths only, no bounce.
    static let calmPeriod = 9.0
    static let calmKeys: [(t: Double, up: Double, squash: Double)] = [(0, 0, 0), (4.5, 0, 0.008), (calmPeriod, 0, 0)]
}

enum IdleMood {
    /// Heavy lids while it stands about in quiet mode: on the way to sleep.
    static func drowsy(_ p: FaceParams) -> FaceParams { var p = p; p.lid = max(p.lid, 0.55); return p }
    static let nearby = 170.0
    static let sleepAfter = 90.0
    /// Quiet mode: drowsy at once, asleep soon, and it does not perk up when the pointer comes near.
    static let drowseAfter = 30.0
    static func pick(distance: Double, stillFor: Double, quiet: Bool = false) -> Mood {
        if stillFor >= (quiet ? drowseAfter : sleepAfter) { return .sleepy }
        if quiet { return .bored }
        return distance < nearby && stillFor < 4 ? .curious : .bored
    }
}
