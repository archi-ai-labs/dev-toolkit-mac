import CoreGraphics
import Foundation

// Holiday scenes as numbers: which scene belongs to which days, how often one plays, and where everything is at each moment.
// No AppKit, no clock, no screen. Drawn by BuddyHolidayArt, put on the screen by BuddyHolidayStage. Tested in Tests/Buddy.

/// A short scene the buddy plays now and then on a holiday.
enum HolidayScene: String, CaseIterable, Codable {
    /// Christmas: a present to open; a small tree in the snow.
    case gift, snow
    /// New Year: three, two, one, and fireworks over the new year's number.
    case countdown
    /// Lunar New Year: a branch comes into bloom, and a red envelope for you.
    case spring
    /// Mid-Autumn: a star lantern under the full moon, and mooncakes.
    case moon

    var name: String {
        switch self {
        case .gift: L("Christmas: opening a present", "Giáng sinh: mở hộp quà")
        case .snow: L("Christmas: a tree in the snow", "Giáng sinh: cây thông và tuyết")
        case .countdown: L("New Year: countdown and fireworks", "Năm mới: đếm ngược và pháo hoa")
        case .spring: L("Lunar New Year: blossoms and a red envelope", "Tết: cành hoa nở và lì xì")
        case .moon: L("Mid-Autumn: a star lantern under the moon", "Trung thu: đèn ông sao dưới trăng")
        }
    }
    var icon: String { switch self { case .gift: "gift"; case .snow: "snowflake"; case .countdown: "sparkles"; case .spring: "camera.macro"; case .moon: "moon.stars" } }
    /// Seconds from the first thing that shows until everything is gone.
    var length: Double { 10 }
    /// The moment that tells the whole story: the one picture shown with Reduce Motion.
    var still: Double { switch self { case .gift: 7.6; case .snow: 5.4; case .countdown: 5.0; case .spring: 6.4; case .moon: 6.0 } }
    /// How long that picture stays.
    static let stillFor = 5.0
}

/// The days scenes play on. A little wider than the hat's days at Christmas: 20 to 26 December.
enum HolidaySeason {
    static func on(_ date: Date) -> BuddyDay? {
        if let d = BuddyDay.on(date) { return d }
        let c = calendar.dateComponents([.month, .day], from: date)
        return c.month == 12 && (20...26).contains(c.day ?? 0) ? .christmas : nil
    }
    /// The first scene of a day is the first of these; then they take turns.
    static func scenes(_ day: BuddyDay) -> [HolidayScene] {
        switch day {
        case .christmas: [.gift, .snow]
        case .newYear: [.countdown]
        case .tet: [.spring]
        case .midAutumn: [.moon]
        }
    }
    /// The year a countdown leads to: the one whose first day is nearest.
    static func year(_ date: Date) -> Int { calendar.component(.year, from: date.addingTimeInterval(183 * 86_400)) }
    static var calendar: Calendar {
        var g = Calendar(identifier: .gregorian)
        g.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        return g
    }
}

/// When scenes play: the first a few minutes after the buddy is up that day (New Year's at midnight itself, if the Mac is
/// awake), then hours apart, a few a day at most. A scene that has to wait (you type, a call, the chat) waits; it does not pile up. Kept across restarts.
struct HolidayPlan: Equatable, Codable {
    private(set) var day = 0
    private(set) var shown = 0
    /// Not before this (seconds since 1970).
    private(set) var next = 0.0
    /// How many presents were ever opened: each time another thing is inside. Peach and apricot, and the
    /// lanterns' colours, take turns by it too.
    private(set) var gifts = 0
    /// The scene played last, however it came: the next one is another.
    private(set) var last: HolidayScene?
    /// After one you asked for, none by itself before this.
    private(set) var hold: Double?
    static let most = 4, afterAsked = 1800.0, first = 120.0...300, gap = 7200.0...12_600
    /// The hours it plays in. New Year may start at midnight.
    static func hours(_ d: BuddyDay) -> Range<Int> { d == .newYear ? 0..<23 : 7..<23 }

    /// The scene to play now, or nil. `day` counts days; `pick` is 0...1.
    mutating func due(_ season: BuddyDay?, day: Int, hour: Int, now: Double, pick: Double) -> HolidayScene? {
        guard let season, Self.hours(season).contains(hour) else { return nil }
        let scenes = HolidaySeason.scenes(season)
        guard !scenes.isEmpty else { return nil }
        if day != self.day { self.day = day; shown = 0; last = nil; next = season == .newYear && hour == 0 ? max(now, next) : now + Self.at(Self.first, pick) }
        guard shown < Self.most, now >= next, now >= hold ?? 0 else { return nil }
        return turn(season)
    }
    /// Whose turn it is among a day's scenes.
    func turn(_ season: BuddyDay) -> HolidayScene? {
        let s = HolidaySeason.scenes(season)
        return last.flatMap(s.firstIndex).map { s[($0 + 1) % s.count] } ?? s.first
    }
    /// One you asked for: it does not count toward the day's.
    mutating func asked(_ scene: HolidayScene, now: Double) { last = scene; hold = now + Self.afterAsked }
    /// The buddy has just come up: never a scene in the first minute.
    mutating func started(now: Double) { next = max(next, now + 60) }
    mutating func played(_ scene: HolidayScene, now: Double, pick: Double) { shown += 1; last = scene; next = now + Self.at(Self.gap, pick) }
    /// Which present comes out of the next box.
    mutating func unwrap() -> Int { defer { gifts += 1 }; return gifts }
    private static func at(_ r: ClosedRange<Double>, _ k: Double) -> Double { r.lowerBound + (r.upperBound - r.lowerBound) * min(1, max(0, k)) }
}

/// The pointer resting on the buddy: a hint after half a second, the scene after a little more than one. Passing over,
/// stroking, pressing and dragging are not resting, and a pointer that was there already is not either. One scene for each
/// time the pointer comes. Fed from the pointer the buddy watches anyway. Pure. Tested in Tests/Buddy.
struct HolidayVisit: Equatable {
    /// Still this long: the hint; this long: the scene. Whoever comes to click has clicked by then.
    static let hint = 0.5, rest = 1.2
    /// A hand is never quite still; and how long a pointer lying there goes on asking when it may not play yet.
    static let drift: CGFloat = 4, every = 0.25, patience = 4.0
    /// Between the end of one scene and the next.
    static let pause = 10.0
    enum Step { case none, hint, play }

    /// nil: not known yet, the pointer has not moved.
    private var inside: Bool?, spent = true, anchor = CGPoint.zero, since = 0.0, asked = -Double.infinity
    private var hinted: Double?
    var hinting: Bool { hinted != nil }

    /// The pointer moved. `inside`: over the buddy's window.
    mutating func move(_ p: CGPoint, inside now: Bool, at t: Double) {
        if !now { inside = false; hinted = nil; return }
        if inside == false { spent = false; anchor = p; since = t; asked = -.infinity }
        inside = true
        if hypot(p.x - anchor.x, p.y - anchor.y) > Self.drift { anchor = p; since = t; hinted = nil }
    }
    /// Pressed, stroked, or its scene has played: nothing more until the pointer has left and come back.
    mutating func spend() { spent = true; hinted = nil }

    /// `ready` is asked only while the pointer rests here, a few times at most.
    mutating func step(_ t: Double, ready: () -> Bool) -> Step {
        guard inside == true, !spent, t - since >= Self.hint else { return .none }
        if let h = hinted {
            guard t - h >= Self.rest - Self.hint else { return .none }
            hinted = nil
            guard ready() else { return .none }
            spent = true
            return .play
        }
        guard t - since <= Self.patience, t - asked >= Self.every else { return .none }
        asked = t
        guard ready() else { return .none }
        hinted = t
        return .hint
    }
}

/// The room around the buddy, in canvas units: which side the scene stands on, and how far up it may go.
struct HolidayRoom: Equatable {
    /// 1: to the right of the buddy, -1: to the left. Everything is laid out for the right and mirrored.
    var side: CGFloat = 1
    /// Free screen above the canvas.
    var top: CGFloat = 60
    /// The scene goes this far past the canvas on its side, and never past it on the other.
    static let reach: CGFloat = 76, most: CGFloat = 60
    /// The canvas inside the window goes from here to here.
    static let left: CGFloat = -6, right: CGFloat = 206

    /// `buddy`, `area`, `avoid` (the strip of numbers): screen points, y up. Prefers the side away from the strip, then the
    /// middle of the screen, but only a side with room.
    static func around(_ buddy: CGRect, area: CGRect, avoid: CGRect?, zoom: CGFloat) -> HolidayRoom {
        let need = (reach - (right - 200)) * 0.77 * zoom
        let free: [CGFloat: CGFloat] = [1: area.maxX - buddy.maxX, -1: buddy.minX - area.minX]
        var side: CGFloat = buddy.midX < area.midX ? 1 : -1
        if let a = avoid, a.maxY > buddy.minY, a.minY < buddy.maxY { side = a.midX > buddy.midX ? -1 : 1 }
        if free[side]! < need, free[-side]! > free[side]! { side = -side }
        return HolidayRoom(side: side, top: headroom(buddy, area, zoom))
    }
    private static func headroom(_ buddy: CGRect, _ area: CGRect, _ zoom: CGFloat) -> CGFloat { min(most, max(0, (area.maxY - buddy.maxY) / (0.77 * zoom))) }

    /// The part of the screen a scene draws on: the buddy's window, on past it on this side, and up.
    func ground(_ buddy: CGRect, zoom: CGFloat) -> CGRect {
        let wide = (Self.reach - (Self.right - 200)) * 0.77 * zoom + 2
        return CGRect(x: side > 0 ? buddy.minX : buddy.minX - wide, y: buddy.minY, width: buddy.width + wide, height: buddy.height + top * 0.77 * zoom)
    }

    /// What the chat is placed beside while the scene plays: the ground, and the few points the chat would lean into it.
    func clearing(_ buddy: CGRect, zoom: CGFloat) -> CGRect { ground(buddy, zoom: zoom).insetBy(dx: -Self.lean - 1, dy: 0) }

    /// Room for a scene next to the open chat, so that neither covers the other: where the chat stands now if that will do,
    /// else with the chat a little further along. nil: no room for both. `spot`: where the chat goes beside such a rectangle.
    static func beside(_ chat: CGRect, buddy: CGRect, area: CGRect, zoom: CGFloat, spot: (CGRect) -> CGPoint) -> (room: HolidayRoom, chat: CGPoint)? {
        let rooms = (chat.midX < buddy.midX ? [1, -1] : [-1, 1]).map { HolidayRoom(side: $0, top: headroom(buddy, area, zoom)) }
            .filter { let g = $0.ground(buddy, zoom: zoom); return g.minX >= area.minX && g.maxX <= area.maxX }
        // The chat leans a few points into the buddy's window, which is empty there: fine on the side away from the scene.
        func clear(_ r: HolidayRoom, _ at: CGPoint) -> Bool {
            var g = r.ground(buddy, zoom: zoom); g.size.width -= lean + 1; if r.side > 0 { g.origin.x += lean + 1 }
            return !g.intersects(CGRect(origin: at, size: chat.size))
        }
        if let r = rooms.first(where: { clear($0, chat.origin) }) { return (r, chat.origin) }
        for r in rooms { let at = spot(r.clearing(buddy, zoom: zoom)); if area.contains(CGRect(origin: at, size: chat.size)), clear(r, at) { return (r, at) } }
        return nil
    }
    private static let lean: CGFloat = 8
}

/// Asking for a scene by name: a greeting said to the buddy, or "/scene tet". Pure. Tested in Tests/Buddy.
enum HolidayWords {
    /// What a message may say, whole, to be taken as a greeting. Typed with marks they must be right ("mờ quá" is no present);
    /// typed without any, they are matched without.
    private static let phrases: [(HolidayScene, [String])] = [
        (.gift, ["giáng sinh vui vẻ", "giáng sinh an lành", "giáng sinh ấm áp", "mừng giáng sinh", "chúc mừng giáng sinh", "noel vui vẻ", "mừng noel", "merry christmas", "merry xmas", "happy christmas",
                 "mở quà", "mở hộp quà", "mở quà giáng sinh", "open the present", "open your present", "open a present"]),
        (.snow, ["trang trí cây thông", "let it snow", "decorate the tree"]),
        (.countdown, ["năm mới vui vẻ", "năm mới an lành", "mừng năm mới", "chúc mừng năm mới", "đếm ngược năm mới", "bắn pháo hoa", "happy new year"]),
        (.spring, ["tết vui vẻ", "tết an lành", "mừng tết", "chúc tết", "chúc mừng tết", "mừng xuân", "chúc mừng xuân", "cung chúc tân xuân", "an khang thịnh vượng", "chúc mừng năm mới âm lịch",
                   "lì xì", "lì xì cho mình", "lì xì cho tôi", "lì xì cho em", "happy tet", "happy lunar new year"]),
        (.moon, ["trung thu vui vẻ", "trung thu an lành", "mừng trung thu", "chúc mừng trung thu", "phá cỗ", "phá cỗ trung thu", "rước đèn", "thắp đèn ông sao", "happy mid autumn", "happy mid autumn festival"]),
    ]
    /// Said around a greeting without changing it.
    private static let before: Set<String> = ["hey", "hi", "oi", "a", "buddy", "nay", "nao"], after: Set<String> = ["nhe", "nha", "nhen", "nho", "di", "nao", "oi", "a", "ban", "buddy", "everyone"]
    private static let whom: Set<String> = ["ban", "buddy", "em", "anh", "chi", "moi", "nguoi", "ca", "nha"]

    /// The scene a greeting asks for, or nil when the message is anything more than the greeting. During the days of Tết
    /// "happy new year" means Tết.
    static func greeting(_ text: String, day: BuddyDay?) -> HolidayScene? {
        guard text.count <= 60, !text.contains("?"), !text.hasPrefix("/") else { return nil }
        let bare = Fold.unmarked(text)
        func split(_ s: String) -> [String] { (bare ? Fold.plain(s) : s.precomposedStringWithCanonicalMapping.lowercased()).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        var words = split(text)
        while let w = words.first, words.count > 1, before.contains(Fold.plain(w)) { words.removeFirst() }
        while let w = words.last, words.count > 1, after.contains(Fold.plain(w)) || (w.count == 4 && Int(w) != nil) { words.removeLast() }
        // "Chúc bạn giáng sinh vui vẻ": the greeting without whom it is for.
        var short = words
        if short.first.map(Fold.plain) == "chuc" { short.removeFirst(); while let w = short.first, whom.contains(Fold.plain(w)) { short.removeFirst() } }
        let scene = phrases.first { $0.1.contains { let p = split($0); return p == words || p == short } }?.0
        return scene == .countdown && day == .tet ? .spring : scene
    }

    /// What follows "/scene".
    static func command(_ s: HolidayScene) -> String { switch s { case .gift: "christmas"; case .snow: "snow"; case .countdown: "newyear"; case .spring: "tet"; case .moon: "midautumn" } }
    static func named(_ text: String) -> HolidayScene? {
        let w = Fold.words(text).joined()
        return HolidayScene.allCases.first { command($0) == w } ?? ["noel": .gift, "xmas": .gift, "giangsinh": .gift, "gift": .gift, "tree": .snow, "nammoi": .countdown, "moon": .moon, "trungthu": .moon][w]
    }

    /// The buddy's answer to a greeting.
    static func back(_ s: HolidayScene) -> String {
        switch s {
        case .gift, .snow: L("Merry Christmas!", "Giáng sinh vui vẻ nhé!")
        case .countdown: L("Happy New Year!", "Chúc mừng năm mới!")
        case .spring: L("Happy Lunar New Year!", "Chúc mừng năm mới, an khang thịnh vượng!")
        case .moon: L("Happy Mid-Autumn!", "Trung thu vui vẻ nhé!")
        }
    }
}

/// What became of a scene you asked for, and how the buddy says it.
enum HolidayAnswer: Equatable {
    case playing, chatCloses, already, presenting, notNow
    var words: String {
        switch self {
        case .playing: L("Look at me!", "Nhìn mình này!")
        case .chatCloses: L("I'm putting the chat away to make room. Click me to have it back.", "Mình cất khung chat cho đủ chỗ diễn, bấm vào mình là mở lại.")
        case .already: L("Let me finish this one first.", "Đợi mình diễn xong cảnh này đã nhé.")
        case .presenting: L("You are presenting or on a call, so I'll keep this one. Ask me again afterwards.", "Bạn đang trình chiếu hoặc họp nên mình để dành cảnh này. Xong thì gọi mình lại nhé.")
        case .notNow: L("I can't play it just now. Put me on my feet, then ask again.", "Lúc này mình chưa diễn được. Đặt mình đứng yên rồi gọi lại nhé.")
        }
    }
}

/// One thing on the stage at one moment, on the buddy's canvas (200 × 200, y down). It turns and grows around its own anchor.
struct HolidaySprite: Equatable {
    var art: HolidayArt
    var x: CGFloat, y: CGFloat
    var sx: CGFloat = 1, sy: CGFloat = 1
    /// Degrees, clockwise.
    var turn: CGFloat = 0
    var alpha: CGFloat = 1
}

/// Everything at one moment: what is on the stage (back to front), and what the buddy does.
struct HolidayFrame {
    var sprites: [HolidaySprite] = []
    var mood = Mood.curious
    /// Where it looks, in points (y up).
    var look = CGVector.zero
    /// The hand on the scene's side: where it reaches, and how far on the way it is (0: hangs as always).
    var hand = CGPoint.zero, reach = 0.0

    mutating func add(_ art: HolidayArt, _ x: CGFloat, _ y: CGFloat, _ scale: CGFloat = 1, turn: CGFloat = 0, alpha: CGFloat = 1) {
        guard alpha > 0.004, scale > 0.01 else { return }
        sprites.append(HolidaySprite(art: art, x: x, y: y, sx: scale, sy: scale, turn: turn, alpha: min(1, alpha)))
    }

    /// Laid out for the right; on the left it is mirrored around the middle of the buddy.
    func on(_ side: CGFloat) -> HolidayFrame {
        guard side < 0 else { return self }
        var f = self
        f.sprites = sprites.map { s in
            var s = s
            s.x = 200 - s.x; s.turn = -s.turn
            if s.art.mirrors { s.sx = -s.sx }
            return s
        }
        f.look.dx = -look.dx; f.hand.x = 200 - hand.x
        return f
    }
}

/// The scenes, moment by moment.
enum HolidayShow {
    /// The floor, and the middle of what stands beside the buddy.
    static let floor: CGFloat = 188, beside: CGFloat = 236

    /// `gift`: which present is in the box; for the countdown, the year; which blossom or lantern.
    static func frame(_ scene: HolidayScene, _ t: Double, room: HolidayRoom, look: BuddyLook, gift: Int) -> HolidayFrame {
        let f = switch scene {
        case .gift: opening(t, room, look, gift)
        case .snow: snowing(t, room, look)
        case .countdown: counting(t, room, look, year: gift)
        case .spring: blooming(t, room, look, gift)
        case .moon: shining(t, room, look, gift)
        }
        return f.on(room.side)
    }

    // MARK: Moving

    /// 0 before `a`, 1 after `b`, smooth in between.
    static func ramp(_ t: Double, _ a: Double, _ b: Double) -> CGFloat {
        let x = min(1, max(0, (t - a) / (b - a)))
        return CGFloat(x * x * (3 - 2 * x))
    }
    /// Up over 0...`in`, down over the last `out` seconds before `b`.
    static func window(_ t: Double, _ a: Double, _ b: Double, in i: Double = 0.2, out o: Double = 0.3) -> CGFloat { ramp(t, a, a + i) * (1 - ramp(t, b - o, b)) }
    /// Grows past its size and settles.
    static func pop(_ t: Double, _ a: Double, _ length: Double = 0.45) -> CGFloat {
        let x = min(1, max(0, (t - a) / length)), s = 1.7, u = x - 1
        return x <= 0 ? 0 : CGFloat(1 + (s + 1) * u * u * u + s * u * u)
    }
    static func mix(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k) }
    /// The same scattered number, 0...1, every time.
    static func noise(_ i: Int, _ salt: Double) -> Double { let v = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453; return v - v.rounded(.down) }

    /// Twinkles thrown out of a point: up and out, slower, then falling a little as they fade. Those going `up` stay
    /// closer on the outer side, where the window ends.
    static func burst(_ f: inout HolidayFrame, _ t: Double, at c: CGPoint, count: Int, reach: CGFloat, life: Double, salt: Double, up: Bool = true) {
        guard t > 0, t < life * 1.25 else { return }
        for i in 0..<count {
            let mine = life * (0.7 + 0.5 * noise(i, salt)), k = t / mine
            guard k < 1 else { continue }
            let spread = (Double(i) + 0.5) / Double(count)
            let a = up ? -.pi * (0.1 + 0.82 * spread) : 2 * .pi * spread, go = CGFloat(1 - pow(1 - k, 3)) * reach * CGFloat(0.55 + 0.45 * noise(i, salt + 1))
            let size = CGFloat(0.35 + 0.65 * noise(i, salt + 2)) * CGFloat(k < 0.15 ? k / 0.15 : 1 - pow(k, 3) * 0.6)
            f.add(.twinkle(i % 3), c.x + CGFloat(cos(a)) * go * (up && cos(a) > 0 ? 0.42 : 1), c.y + CGFloat(sin(a)) * go + CGFloat(k * k) * 14, size, turn: CGFloat(k * 50 * (i % 2 == 0 ? 1 : -1)), alpha: CGFloat(1 - pow(k, 4)))
        }
    }

    // MARK: Christmas: the present

    /// The moments of the story, in seconds.
    enum Gift { static let lands = 0.46, reaches = 1.35, shakes = 1.8, ties = 3.0, pulls = 3.5, loose = 4.2, pops = 4.75, rises = 5.0, held = 6.5, ends = 8.9 }

    private static func opening(_ t: Double, _ room: HolidayRoom, _ look: BuddyLook, _ gift: Int) -> HolidayFrame {
        typealias G = Gift
        var f = HolidayFrame()
        let wrap = gift % 3, x = beside, out = 1 - ramp(t, G.ends, G.ends + 0.6)
        let tall: CGFloat = 46   // of the box, without its lid

        // Falls, squashes, settles. Then it is shaken, and at last trembles before the lid goes.
        let fall = CGFloat(min(1, t / G.lands)), drop = (1 - fall * fall) * min(120, room.top + 90)
        let after = t - G.lands
        let settle = after > 0 ? CGFloat(exp(-after * 7) * cos(after * 24)) * 0.16 : -0.06 * fall
        let hop = after > 0 && after < 0.3 ? CGFloat(sin(after / 0.3 * .pi)) * 5 : 0
        let shake = CGFloat(sin((t - G.shakes) * 2 * .pi * 2.6)) * window(t, G.shakes, G.ties - 0.1, in: 0.15, out: 0.25) * 7
        let tremble = CGFloat(sin(t * 58)) * window(t, G.loose, G.pops + 0.02, in: 0.4, out: 0.02) * 1.6
        let crouch = window(t, G.pops - 0.3, G.pops + 0.12, in: 0.28, out: 0.1) * 0.1
        let open = t >= G.pops
        let kick = open ? CGFloat(exp(-(t - G.pops) * 8) * cos((t - G.pops) * 26)) * 0.09 : 0
        let sy = 1 - settle - crouch + kick, sx = 1 + settle * 0.6 + crouch * 0.6 - kick * 0.5
        let base = CGPoint(x: x, y: floor - drop - hop), turn = shake + tremble
        let shown = ramp(t, 0, 0.12) * out
        /// A point of the box (from the middle of its bottom) where it is now.
        func on(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            let a = turn * .pi / 180, px = dx * sx, py = dy * sy
            return CGPoint(x: base.x + px * cos(a) - py * sin(a), y: base.y + px * sin(a) + py * cos(a))
        }
        func part(_ art: HolidayArt, _ dx: CGFloat, _ dy: CGFloat, alpha: CGFloat = 1) {
            let p = on(dx, dy)
            f.sprites.append(HolidaySprite(art: art, x: p.x, y: p.y, sx: sx, sy: sy, turn: turn, alpha: shown * alpha))
        }

        f.add(.ground(66), x, floor + 1, 0.55 + 0.45 * fall, alpha: 0.9 * fall * out)
        // The light inside, let out with the lid.
        let light = open ? ramp(t, G.pops, G.pops + 0.18) * (1 - 0.65 * ramp(t, G.pops + 0.5, G.held)) * out : 0
        if light > 0 {
            f.add(.glow, x, floor - tall - 8, 0.8 + 0.35 * light, alpha: light)
            f.add(.rays, x, floor - tall + 4, 0.55 + 0.45 * ramp(t, G.pops, G.pops + 0.35), turn: CGFloat(sin(t * 1.3)) * 3, alpha: light * 0.9)
        }
        if open { part(.boxBack(wrap), 0, -tall) }

        // The present rises out of the box, behind its front, then over to the hand held up for it.
        let palm = look.character.lifted, rise = ramp(t, G.rises, G.rises + 0.7), over = ramp(t, G.rises + 0.6, G.held)
        let bob = CGFloat(sin((t - G.held) * 2 * .pi * 0.9)) * 2.2 * window(t, G.held, G.ends, in: 0.4, out: 0.2)
        let inBox = CGPoint(x: x, y: floor - 4), above = CGPoint(x: x, y: floor - tall - 14), inHand = CGPoint(x: palm.x, y: palm.y - 4 + bob)
        let arc = CGFloat(sin(Double(over) * .pi)) * 12
        let spot = over > 0 ? { let p = mix(above, inHand, over); return CGPoint(x: p.x, y: p.y - arc) }() : mix(inBox, above, rise)
        let thing = HolidayArt.present(gift, look), size = 0.8 + 0.35 * over
        let sway = CGFloat(sin((t - G.held) * 2 * .pi * 0.9 + 0.6)) * 4 * window(t, G.held, G.ends, in: 0.4, out: 0.2)
        if t >= G.rises, over <= 0 { f.add(thing, spot.x, spot.y, size, alpha: out) }

        part(.box(wrap), 0, 0)

        // The lid jumps up and away, turning over, and is gone before it could land.
        if open {
            let l = t - G.pops, gone = 1 - ramp(l, 0.45, 0.85)
            f.add(.lid(wrap), x + CGFloat(l) * 7, floor - tall - CGFloat(150 * l - 175 * l * l), 1, turn: CGFloat(l) * 95, alpha: gone)
        } else { part(.lid(wrap), 0, -tall) }

        // The bow: pulled by one end until it comes undone, and the ribbon goes with the hand.
        let pull = ramp(t, G.pulls, G.loose)
        if t < G.loose {
            let p = on(-pull * 4, -tall - 13)
            f.sprites.append(HolidaySprite(art: .bow(wrap), x: p.x, y: p.y, sx: sx * (1 - 0.55 * pull), sy: sy * (1 - 0.3 * pull), turn: turn - pull * 14, alpha: shown * (1 - ramp(t, G.loose - 0.18, G.loose))))
        }

        // The hand: on the lid, shaking; to the bow, pulling; down; then up, holding the present.
        let lid = on(-22, -tall - 14), knot = on(-13, -tall - 17), away = CGPoint(x: x - 46, y: floor - tall - 34)
        if t < G.rises + 0.2 {
            let to = mix(mix(lid, knot, ramp(t, G.ties, G.ties + 0.35)), away, pull)
            f.hand = to; f.reach = Double(ramp(t, G.reaches, G.shakes) * (1 - ramp(t, G.loose + 0.1, G.rises + 0.2)))
        } else {
            f.hand = CGPoint(x: palm.x, y: palm.y + bob); f.reach = Double(ramp(t, G.rises + 0.2, G.held - 0.35) * (1 - ramp(t, G.ends + 0.05, G.ends + 0.65)))
        }
        if t > G.pulls + 0.1, t < G.loose + 0.75 {
            let end = look.character.stageHand(f.hand, CGFloat(f.reach)), fallen = CGFloat(max(0, t - G.loose - 0.05))
            f.add(.ribbon(wrap), end.x, end.y + fallen * fallen * 60, 0.5 + 0.5 * pull, turn: -14 + CGFloat(sin(t * 7)) * 5, alpha: ramp(t, G.pulls + 0.1, G.pulls + 0.4) * (1 - ramp(t, G.loose + 0.3, G.loose + 0.75)))
        }
        if over > 0 { f.add(thing, spot.x, spot.y, size * (1 - 0.25 * ramp(t, G.ends, G.ends + 0.5)), turn: sway, alpha: out) }
        f.add(.arm, 0, 0)

        burst(&f, t - G.pops, at: CGPoint(x: x, y: floor - tall - 4), count: 11, reach: 74, life: 1.35, salt: Double(gift % 7))
        // Two or three glints around what it holds.
        for i in 0..<3 {
            let k = (t - G.held - 0.1 - Double(i) * 0.55) / 0.8
            guard k > 0, k < 1 else { continue }
            let at = [CGPoint(x: 25, y: -40), CGPoint(x: -21, y: -44), CGPoint(x: 27, y: -12)][i]
            f.add(.twinkle(i), inHand.x + at.x, inHand.y + at.y, CGFloat(sin(k * .pi)) * 0.95, turn: CGFloat(k) * 40, alpha: CGFloat(sin(k * .pi)))
        }

        switch t {
        case ..<0.3: f.mood = .curious; f.look = CGVector(dx: 7, dy: 6)
        case ..<0.95: f.mood = .surprised; f.look = CGVector(dx: 7, dy: -4)
        case ..<G.pops: f.mood = .curious; f.look = CGVector(dx: 7, dy: -5)
        case ..<(G.rises + 0.55): f.mood = .surprised; f.look = CGVector(dx: 7, dy: -2)
        case ..<G.ends: f.mood = .happy; f.look = CGVector(dx: 6.5, dy: 2 + 4 * Double(over))
        default: f.mood = .curious; f.look = .zero
        }
        return f
    }

    // MARK: Christmas: the tree in the snow

    private static func snowing(_ t: Double, _ room: HolidayRoom, _ look: BuddyLook) -> HolidayFrame {
        var f = HolidayFrame()
        let x = beside, out = 1 - ramp(t, 9.1, 9.9)
        // Snow behind the tree, then the tree, then the nearer flakes.
        func flakes(_ near: Bool) {
            let top = -room.top + 4, bottom = floor
            for i in 0..<(near ? 9 : 13) {
                let salt = near ? 3.0 : 7.0, time = 5.2 + 2.6 * noise(i, salt), start = -0.2 + 5.4 * noise(i, salt + 1)
                let k = (t - start) / time
                guard k > 0, k < 1 else { continue }
                var across = 4 + (HolidayRoom.right + 52 - 4) * CGFloat((Double(i) + 0.2 + 0.6 * noise(i, salt + 2)) / (near ? 9 : 13))
                if near, across > 44, across < 156 { across = across < 100 ? across - 44 + 8 : across + 56 }   // none across its face
                let sway = CGFloat(sin(t * (0.9 + 0.5 * noise(i, salt + 3)) + Double(i))) * 6
                f.add(.flake(i % 3), across + sway, top + (bottom - top) * CGFloat(k), near ? 1 : 0.68, turn: CGFloat(t * 24 * (i % 2 == 0 ? 1 : -1)), alpha: window(k, 0, 1, in: 0.08, out: 0.14) * (near ? 1 : 0.8) * out)
            }
        }
        flakes(false)
        let grow = pop(t, 0.35, 0.7), placed = 2.75, lit = ramp(t, placed, placed + 0.3)
        f.add(.ground(58), x, floor + 1, grow, alpha: 0.9 * out)
        if lit > 0 { f.add(.glow, x, floor - 58, 1.15, alpha: lit * 0.55 * out) }
        if grow > 0.01 { f.sprites.append(HolidaySprite(art: .tree, x: x, y: floor, sx: 0.8 + 0.2 * grow, sy: grow, alpha: ramp(t, 0.35, 0.5) * out)) }
        // The lights come on one after another once the star is up, then breathe in turn.
        for (i, p) in HolidayArt.bulbs.enumerated() {
            let on = ramp(t, placed + 0.12 * Double(i) + 0.15, placed + 0.12 * Double(i) + 0.35), breath = 0.5 + 0.5 * sin(t * 2.6 + Double(i) * 1.9)
            f.add(.bulb(i % 4, lit: false), x + p.x, floor + p.y * grow, grow, alpha: ramp(t, 0.9, 1.2) * out)
            f.add(.bulb(i % 4, lit: true), x + p.x, floor + p.y * grow, 1, alpha: on * CGFloat(0.45 + 0.55 * breath) * out)
        }
        // It puts the star on top itself.
        let top = CGPoint(x: x, y: floor - HolidayArt.treeTop), lifted = look.character.lifted
        let carry = ramp(t, 1.2, 1.7), place = ramp(t, 1.95, placed - 0.1), back = ramp(t, placed + 0.1, placed + 0.7)
        f.hand = mix(CGPoint(x: lifted.x, y: lifted.y), CGPoint(x: top.x - 13, y: top.y + 5), place); f.reach = Double(carry * (1 - back))
        let held = look.character.stageHand(f.hand, CGFloat(f.reach))
        let star = t < placed ? mix(CGPoint(x: held.x + 6, y: held.y - 13), CGPoint(x: top.x, y: top.y - 2), ramp(t, placed - 0.45, placed - 0.05)) : CGPoint(x: top.x, y: top.y - 2)
        f.add(.arm, 0, 0)
        f.add(.star, star.x, star.y, pop(t, 1.45, 0.4) * (1 + 0.14 * window(t, placed, placed + 0.5, in: 0.12, out: 0.3)), turn: CGFloat(sin(t * 5)) * 6 * (1 - ramp(t, placed - 0.3, placed)), alpha: out)
        burst(&f, t - placed, at: CGPoint(x: top.x, y: top.y - 2), count: 7, reach: 30, life: 0.9, salt: 5, up: false)
        flakes(true)

        switch t {
        case ..<1.0: f.mood = .curious; f.look = CGVector(dx: 5, dy: 6)
        case ..<placed: f.mood = .curious; f.look = CGVector(dx: 7, dy: 1 + 3 * Double(place))
        case ..<(placed + 0.75): f.mood = .curious; f.look = CGVector(dx: 7, dy: 3)
        case ..<9.0: f.mood = .happy; f.look = CGVector(dx: 5 + 2 * sin(t * 0.8), dy: 3 + 2 * cos(t * 0.6))
        default: f.mood = .curious; f.look = .zero
        }
        return f
    }

    // MARK: New Year

    private static func counting(_ t: Double, _ room: HolidayRoom, _ look: BuddyLook, year: Int) -> HolidayFrame {
        var f = HolidayFrame()
        let x = beside, zero = 3.7, out = 1 - ramp(t, 9.0, 9.6)
        // Fireworks: a spark climbs from the floor, then opens. Higher when there is room above.
        let up = min(34, room.top * 0.6)
        let fires: [(at: Double, x: CGFloat, y: CGFloat, size: CGFloat)] = [(zero, 236, 64, 1), (4.5, 207, 34, 0.76), (5.15, 248, 36, 0.7), (6.0, 222, 60, 0.95), (6.85, 246, 44, 0.76), (7.6, 212, 40, 0.86)]
        for (i, b) in fires.enumerated() {
            let l = t - b.at, y = b.y - up * (i == 0 ? 0.5 : 1)
            let climb = ramp(l, -0.45, 0), start = i == 0 ? floor - 20 : floor - 44
            if l < 0 { f.add(.twinkle(i % 3), b.x + CGFloat(sin(l * 22)) * 1.2, start + (y - start) * climb, 0.5, turn: CGFloat(l * 200), alpha: ramp(l, -0.45, -0.3)) }
            guard l >= 0, l < 1.7 else { continue }
            let grown = 0.1 + 0.9 * CGFloat(1 - pow(1 - min(1, l / 0.75), 3))
            f.add(.bloom(i % 4), b.x, y + CGFloat(l * l) * 3.5, b.size * grown, turn: CGFloat(i) * 11, alpha: 1 - ramp(l, 0.65, 1.7))
            f.add(.flash, b.x, y, b.size, alpha: (1 - ramp(l, 0, 0.35)) * 0.9)
        }

        // The number of the year stands up on the floor, digit by digit, and hops a little with every bang.
        let digits = String(year).compactMap(\.wholeNumberValue), wide: CGFloat = 21.5
        let hop = fires.dropFirst().map { b in CGFloat(sin(Double(ramp(t, b.at, b.at + 0.32)) * .pi)) * 3 }.reduce(0, +)
        f.add(.ground(76), x - 3, floor + 1, 1, alpha: ramp(t, zero + 0.15, zero + 0.5) * 0.9 * out)
        for (i, d) in digits.enumerated() {
            let place = CGFloat(i) - CGFloat(digits.count - 1) / 2
            // Read from left to right on either side.
            f.add(.digit(d), x - 3 + place * wide * (room.side < 0 ? -1 : 1), floor - (i % 2 == 0 ? hop : hop * 0.5), pop(t, zero + 0.15 + 0.13 * Double(i)), alpha: out)
        }

        // Three, two, one.
        for i in 0..<3 {
            let from = 1.0 + 0.9 * Double(i), l = t - from
            guard l > 0, l < 0.95 else { continue }
            f.add(.count(3 - i), x, 134, pop(l, 0, 0.35) * (1 + 0.3 * ramp(l, 0.68, 0.92)), turn: CGFloat(i - 1) * 5, alpha: 1 - ramp(l, 0.68, 0.9))
        }

        // A sparkler in its hand until the first one goes up.
        let palm = look.character.lifted, wave = CGFloat(sin(t * 5)) * 2.4
        f.hand = CGPoint(x: palm.x + wave, y: palm.y + wave * 0.3); f.reach = Double(ramp(t, 0.1, 0.65) * (1 - ramp(t, zero + 0.5, zero + 1.1)))
        let held = look.character.stageHand(f.hand, CGFloat(f.reach)), there = pop(t, 0.35, 0.3) * (1 - ramp(t, zero + 0.35, zero + 0.7)), lean: CGFloat = 14 + wave * 3
        f.add(.sparkler, held.x, held.y, there, turn: lean, alpha: 1 - ramp(t, zero + 0.35, zero + 0.7))
        f.add(.arm, 0, 0)
        let burning = ramp(t, 0.6, 0.8) * (1 - ramp(t, zero + 0.1, zero + 0.4)), a = lean * .pi / 180
        let tip = CGPoint(x: held.x + sin(a) * HolidayArt.sparklerTip, y: held.y - cos(a) * HolidayArt.sparklerTip)
        f.add(.flash, tip.x, tip.y, 0.42 + 0.05 * CGFloat(sin(t * 31)), alpha: burning * 0.8)
        for i in 0..<9 where burning > 0 {
            // Each spark lives a fifth of a second and comes back somewhere else.
            let life = t * 4.6 + Double(i) / 9, k = life - life.rounded(.down), at = noise(Int(life) * 9 + i, 11) * 2 * .pi
            let d = CGFloat(5 + 15 * k)
            f.add(.twinkle(i % 3), tip.x + CGFloat(cos(at)) * d, tip.y + CGFloat(sin(at)) * d + CGFloat(k * k) * 4, 0.42 * CGFloat(1 - k * 0.6), turn: CGFloat(at * 57), alpha: burning * CGFloat(1 - k * k))
        }

        switch t {
        case ..<0.9: f.mood = .curious; f.look = CGVector(dx: 6, dy: 5)
        case ..<(zero - 0.1): f.mood = .curious; f.look = CGVector(dx: 7, dy: -3)
        case ..<(zero + 0.7): f.mood = .surprised; f.look = CGVector(dx: 7, dy: 5)
        case ..<9.0: f.mood = .happy; f.look = CGVector(dx: 6, dy: 5 + sin(t * 1.7))
        default: f.mood = .curious; f.look = .zero
        }
        return f
    }

    // MARK: Lunar New Year

    private static func blooming(_ t: Double, _ room: HolidayRoom, _ look: BuddyLook, _ gift: Int) -> HolidayFrame {
        var f = HolidayFrame()
        let kind = abs(gift) % 2, x = beside - 4, out = 1 - ramp(t, 9.0, 9.7), gives = 4.5
        let grow = pop(t, 0.15, 0.6), sway = CGFloat(sin(t * 1.5)) * 1.1 * ramp(t, 0.8, 1.6), a = sway * .pi / 180
        f.add(.ground(50), x, floor + 1, grow, alpha: 0.9 * out)
        if grow > 0.01 { f.sprites.append(HolidaySprite(art: .branch, x: x, y: floor - 30, sx: 0.75 + 0.25 * grow, sy: grow, turn: sway, alpha: ramp(t, 0.15, 0.3) * out)) }
        // Buds first; then they open one after another, from the vase up to the tips.
        for (i, b) in HolidayArt.blossoms.enumerated() {
            let at = CGPoint(x: x + b.at.x * cos(a) - b.at.y * sin(a), y: floor - 30 + (b.at.x * sin(a) + b.at.y * cos(a)) * grow)
            let from = 1.3 + 0.2 * Double(i), open = pop(t, from, 0.55)
            f.add(.bud(kind), at.x, at.y, pop(t, 0.7 + 0.05 * Double(i), 0.3) * (1 - 0.6 * ramp(t, from, from + 0.15)), turn: b.turn, alpha: (1 - ramp(t, from + 0.05, from + 0.25)) * out)
            f.add(.blossom(kind), at.x, at.y, open * b.size * 0.88, turn: b.turn - 50 * (1 - ramp(t, from, from + 0.7)) + sway * 2, alpha: out)
        }
        f.add(.vase, x, floor, grow, alpha: ramp(t, 0.15, 0.3) * out)
        // Petals let go now and then, and rock their way down.
        for i in 0..<9 {
            let k = (t - 2.7 - 5.2 * noise(i, 4)) / (2.3 + 0.7 * noise(i, 5))
            guard k > 0, k < 1 else { continue }
            let from = HolidayArt.blossoms[(i * 5 + 2) % HolidayArt.blossoms.count].at, rock = sin(k * 9 + Double(i))
            let drift = CGFloat(-26 * k * (0.4 + noise(i, 6))) + CGFloat(rock) * 5
            f.add(.petal(kind), x + from.x + drift, floor - 30 + from.y + (30 - from.y - 3) * CGFloat(k), 1, turn: CGFloat(rock * 40 + k * 120), alpha: window(k, 0, 1, in: 0.08, out: 0.2) * out)
        }
        // From behind its back, a red envelope, held out to you.
        let palm = look.character.lifted, bob = CGFloat(sin((t - gives) * 2 * .pi * 0.8)) * 2.2 * window(t, gives + 0.6, 8.8, in: 0.4, out: 0.2)
        f.hand = CGPoint(x: palm.x, y: palm.y + bob); f.reach = Double(ramp(t, gives - 0.35, gives + 0.35) * (1 - ramp(t, 9.05, 9.7)))
        let held = look.character.stageHand(f.hand, CGFloat(f.reach)), size = pop(t, gives - 0.05, 0.5)
        f.add(.envelope, held.x, held.y - 2, size * (1 - 0.25 * ramp(t, 9.0, 9.5)), turn: 7 + CGFloat(sin(t * 2.4)) * 4, alpha: out)
        f.add(.arm, 0, 0)
        burst(&f, t - gives - 0.2, at: CGPoint(x: palm.x, y: palm.y - 26), count: 8, reach: 38, life: 1.0, salt: 2, up: false)
        for i in 0..<3 {
            let k = (t - gives - 1.4 - Double(i) * 0.7) / 0.8
            guard k > 0, k < 1 else { continue }
            let at = [CGPoint(x: 20, y: -46), CGPoint(x: -17, y: -38), CGPoint(x: 19, y: -14)][i]
            f.add(.twinkle(i), held.x + at.x, held.y + at.y, CGFloat(sin(k * .pi)) * 0.9, turn: CGFloat(k) * 40, alpha: CGFloat(sin(k * .pi)))
        }

        switch t {
        case ..<1.2: f.mood = .curious; f.look = CGVector(dx: 7, dy: -5)
        case ..<2.2: f.mood = .surprised; f.look = CGVector(dx: 7, dy: -2)
        case ..<(gives - 0.1): f.mood = .curious; f.look = CGVector(dx: 7, dy: 1 + 1.2 * (t - 2.2))
        case ..<9.0: f.mood = .happy; f.look = CGVector(dx: 2.5 + sin(t), dy: 1)
        default: f.mood = .curious; f.look = .zero
        }
        return f
    }

    // MARK: Mid-Autumn

    private static func shining(_ t: Double, _ room: HolidayRoom, _ look: BuddyLook, _ gift: Int) -> HolidayFrame {
        var f = HolidayFrame()
        let x = beside, out = 1 - ramp(t, 9.0, 9.8), lights = 2.9
        // The moon comes up out of the clouds. Higher when there is room above.
        let up = min(16, room.top * 0.3), rise = ramp(t, 0.1, 2.2)
        let moon = CGPoint(x: x - 3, y: 118 - (50 + up) * rise), clear = ramp(t, 0.1, 0.9) * out
        f.add(.halo, moon.x, moon.y, 0.8 + 0.2 * rise + 0.02 * CGFloat(sin(t * 1.4)), alpha: clear * 0.9)
        for (i, p) in [CGPoint(x: 197, y: 22), CGPoint(x: 268, y: 28), CGPoint(x: 262, y: 118)].enumerated() {
            f.add(.twinkle(1), p.x, p.y - up, 0.42 + 0.14 * CGFloat(sin(t * 2.3 + Double(i) * 2)), alpha: ramp(t, 1.4 + 0.3 * Double(i), 1.9 + 0.3 * Double(i)) * CGFloat(0.65 + 0.35 * sin(t * 2.3 + Double(i) * 2)) * out)
        }
        f.add(.moon, moon.x, moon.y, 0.9 + 0.1 * rise, alpha: clear)
        let drift = CGFloat(t) * 1.1
        f.add(.cloud, x - 20 + drift, 104 - up * 0.5, 0.72, alpha: ramp(t, 0, 0.6) * 0.95 * out)
        f.add(.cloud, x + 18 - drift, 119 - up * 0.5, 0.6, alpha: ramp(t, 0.15, 0.75) * 0.95 * out)

        // Mooncakes on the floor, one of them cut.
        let cakes = pop(t, 0.9, 0.5)
        f.add(.ground(72), x, floor + 1, cakes, alpha: 0.9 * out)
        f.add(.cakes, x, floor, cakes, alpha: ramp(t, 0.9, 1.05) * out)

        // The lantern hangs from a stick in its hand, sways, and is lit.
        let palm = look.character.lifted, wave = CGFloat(sin(t * 1.6)) * 1.8
        f.hand = CGPoint(x: palm.x + wave * 0.4, y: palm.y + 6 + wave); f.reach = Double(ramp(t, 1.5, 2.1) * (1 - ramp(t, 9.05, 9.7)))
        let held = look.character.stageHand(f.hand, CGFloat(f.reach)), there = pop(t, 1.7, 0.5) * (1 - 0.3 * ramp(t, 9.0, 9.6))
        let tip = CGPoint(x: held.x + HolidayArt.stickTip.x * there, y: held.y + HolidayArt.stickTip.y * there)
        let swing = CGFloat(sin(t * 2.1 + 0.4)) * 6 + CGFloat(exp(-max(0, t - 1.8) * 1.4) * sin((t - 1.8) * 7)) * 14 * ramp(t, 1.7, 1.9)
        let a = -swing * .pi / 180, down = HolidayArt.lanternDrop * there, heart = CGPoint(x: tip.x + sin(a) * down, y: tip.y + cos(a) * down)
        // A flame settles after it catches, then breathes.
        let flame = ramp(t, lights, lights + 0.12) * CGFloat(0.86 + 0.14 * sin(t * 3.1) - 0.5 * exp(-max(0, t - lights) * 5) * abs(sin(t * 26)))
        let kind = abs(gift) % 3
        f.add(.stick, held.x, held.y, there, alpha: ramp(t, 1.7, 1.85) * out)
        f.add(.shine, heart.x, heart.y, 0.9 + 0.1 * flame, alpha: flame * out)
        f.add(.lantern(kind, lit: false), tip.x, tip.y, there, turn: swing, alpha: ramp(t, 1.7, 1.85) * out)
        f.add(.lantern(kind, lit: true), tip.x, tip.y, there, turn: swing, alpha: flame * out)
        f.add(.arm, 0, 0)
        burst(&f, t - lights, at: heart, count: 8, reach: 36, life: 1.0, salt: 3, up: false)

        switch t {
        case ..<1.5: f.mood = .curious; f.look = CGVector(dx: 7, dy: -2 + 4 * Double(rise))
        case ..<lights: f.mood = .curious; f.look = CGVector(dx: 7, dy: 2)
        case ..<(lights + 0.8): f.mood = .surprised; f.look = CGVector(dx: 7, dy: 2)
        case ..<9.0: f.mood = .happy; f.look = CGVector(dx: 5.5 + sin(t * 0.9), dy: 4)
        default: f.mood = .curious; f.look = .zero
        }
        return f
    }
}
