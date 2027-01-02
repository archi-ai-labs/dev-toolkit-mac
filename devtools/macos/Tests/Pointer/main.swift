import CoreGraphics
import Foundation
import simd

// The pointers after the buddy's characters: what is kept, changed and given back, with a pretend system, and the art itself.
// Never touches the real pointer.

var passed = 0, failed = 0
func check(_ ok: Bool, _ what: String, line: UInt = #line) {
    if ok { passed += 1 } else { failed += 1; print("  WRONG [line \(line)] \(what)") }
}
func trouble(_ work: () throws -> Void) -> PointerKeeper.Trouble? { do { try work(); return nil } catch { return error as? PointerKeeper.Trouble } }

final class PretendServer: PointerServer {
    var store: [String: PointerImage] = [:], ignores: Set<String> = [], writes = 0, refreshes = 0
    func read(_ name: String) -> PointerImage? { store[name] }
    func write(_ name: String, _ image: PointerImage) -> Int32 { writes += 1; if image.frames > 24 { return 1000 }   // as macOS 27 does
         if !ignores.contains(name) { store[name] = image }; return 0 }
    func remove(_ name: String) -> Int32 { store[name] = nil; return 0 }
    func refresh() { refreshes += 1 }
}
func plain(_ size: CGSize, _ grey: CGFloat) -> PointerImage {
    let images = [1, 2].map { (s: Int) -> CGImage in
        let c = CGContext(data: nil, width: Int(size.width) * s, height: Int(size.height) * s, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 40, height: 40)); return c.makeImage()!
    }
    return PointerImage(size: size, hot: CGPoint(x: 5, y: 5), images: images)
}
let arrow = PointerRole.arrow.name, hand = PointerRole.hand.name
let apple = plain(CGSize(width: 28, height: 40), 0), appleHand = plain(CGSize(width: 32, height: 32), 1)
func look() -> [PointerRole: PointerImage] { PointerArt.set().filter { $0.key == .arrow || $0.key == .hand } }
let root = FileManager.default.temporaryDirectory.appendingPathComponent("pointer-tests-\(UUID().uuidString)")
var folders = 0
func fresh() -> (PretendServer, URL) {
    folders += 1
    let s = PretendServer(); s.store = [arrow: apple, hand: appleHand]
    return (s, root.appendingPathComponent("\(folders)"))
}

// MARK: Change and give back

do {
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    check(trouble { try k.apply(look()) } == .elsewhere && s.writes == 0, "nothing changes without the claim")
    check(k.claim() && k.state() == .off, "off to begin with")
    try k.apply(look())
    check(k.state() == .on && s.store[arrow]!.matches(PointerArt.pointer(.arrow)), "the cat is on")
    check(k.entries.allSatisfy { $0.original != nil }, "both originals are on disk")
    try k.apply(look())
    check(k.entries[0].original!.matches(apple), "a second look does not become the original")
    check(try k.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0) && s.store[hand]!.matches(appleHand, tolerance: 0), "both given back, pixel for pixel")
    let drawn = s.refreshes
    check(try drawn == 3 && k.restore().isEmpty && k.state() == .off && s.refreshes == drawn, "drawn anew after every change; giving back twice is harmless")
}

// MARK: The dot never without the companion

do {
    var asked = 0
    func rest(_ still: Bool, _ away: Bool, _ draws: Bool) -> PointerRest? { PointerRest.now(still: still, away: away) { asked += 1; return draws } }
    check(rest(false, false, true) == nil && asked == 1, "nothing in the way: the dot and the companion")
    check(PointerRest.now(still: false, away: false, watching: true) { false } == .watching, "another Mac's window in front: that Mac draws its own")
    check(rest(true, false, true) == .still && rest(false, true, true) == .heavy && rest(true, true, false) == .still && asked == 1, "Reduce Motion, or gone from a Mac in trouble: the arrow stays, and nothing is drawn to find out")
    check(rest(false, false, false) == .cannotDraw, "what cannot be drawn leaves the arrow alone")
}

// MARK: After a crash

do {
    let (s, dir) = fresh()
    var k: PointerKeeper? = try PointerKeeper(server: s, folder: dir)
    check(k!.claim(), "claimed"); try k!.apply(look())
    let other = try PointerKeeper(server: s, folder: dir)
    check(!other.claim() && trouble { try other.restore() } == .elsewhere, "a second copy may not touch it while the first lives")
    k = nil   // died without giving back
    check(other.claim(), "the claim is free once its holder is gone")
    check(try other.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0), "the next one gives the originals back")
}
do {
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); try k.apply(look())
    try Data("broken".utf8).write(to: dir.appendingPathComponent("changed.plist"))
    check(try k.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0), "a broken list: our art is known by its size, the first originals are used")
    try k.apply(look()); try FileManager.default.removeItem(at: dir.appendingPathComponent("changed.plist"))
    try k.apply(look())
    check(k.entries[0].original!.matches(apple), "a lost list: our own art is not taken for the original")
    try FileManager.default.removeItem(at: dir); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    check(trouble { try k.apply(look()) } == .noOriginal(arrow), "everything lost: refuses rather than keeping our art as the original")
}

do {   // the spinning ball of macOS 27.3.1 has 30 frames, and only 24 are taken back
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); s.store[hand]!.frames = 30
    check(trouble { try k.apply(look()) } == .noWayBack(hand) && s.store[arrow]!.matches(apple) && s.store[hand]!.frames == 30, "what could not be given back is never changed")
}

// MARK: A system that says no, and others who change the pointer

do {
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); s.ignores = [hand]
    check(trouble { try k.apply(look()) } == .refused("\(hand) (0)"), "success without effect is found out")
    check(s.store[arrow]!.matches(apple) && k.state() == .off, "and what was changed goes back")
    s.ignores = []; try k.apply(look()); s.ignores = [arrow]
    check(trouble { try k.restore() } == .notGivenBack(arrow) && k.entries.count == 1, "one that will not go back is said, and kept for the next try")
    s.ignores = []
    check(try k.restore() == [.arrow] && s.store[arrow]!.matches(apple), "the next try works")
}
do {
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); try k.apply(look())
    let red = plain(CGSize(width: 28, height: 40), 0.5); s.store[arrow] = red   // such as a new colour in System Settings
    check(k.state() == .changedElsewhere, "a pointer from somebody else is noticed")
    check(try k.restore() == [.hand] && s.store[arrow]!.matches(red), "and left alone")
    s.store[hand] = nil; try k.apply(look()); s.store[arrow] = red
    check(try k.restore() == [.hand] && s.store[hand] == nil, "a hand that was not loaded is taken away again")
    try k.apply(look()); s.store[arrow] = red; s.store[hand] = nil
    check(k.state() == .off, "loaded anew by macOS: may be put on again")
}

// MARK: The art

for role in PointerRole.allCases {
    let p = PointerArt.pointer(role), size = PointerArt.canvas(role), n = PointerArt.frames(role)
    check(p.pictures.map(\.width) == PointerArt.scales(role).map { Int(size.width * $0) } && p.pictures.allSatisfy { $0.height * Int(size.width) == $0.width * Int(size.height) * n }, "\(role): every resolution, frames below each other")
    let whole = PointerArt.picture(role, scale: 10)!, w = whole.width, h = whole.height / n, plain = PointerImage.Picture(whole)!.plain!
    var top = Int.max, left = Int.max, right = 0, bottom = 0
    for y in 0..<h { for x in 0..<w where plain[(y * w + x) * 4 + 3] > 200 { top = min(top, y); left = min(left, x); right = max(right, x); bottom = max(bottom, y) } }
    check(right < w - 8 && bottom < h - 8 && left > 8 && top > 8, "\(role): nothing is cut off")
    check(abs(CGFloat(left + right + 1) / 20 - p.hot.x) < 0.1 && abs(CGFloat(top + bottom + 1) / 20 - p.hot.y) < 0.1, "\(role): the hot spot is the middle of the dot")
    check(![CGSize(width: 28, height: 40), CGSize(width: 32, height: 32), CGSize(width: 24, height: 24)].contains(size), "\(role): never the size of a system pointer")
}
let turning = PointerArt.pointer(.busy)
let again = try PropertyListDecoder().decode(PointerImage.self, from: PropertyListEncoder().encode(turning))
check(turning.frames == 24 && again.matches(turning, tolerance: 0), "written and read again it is the same")

// MARK: The animal

func run(_ c: inout Creature, _ seconds: Float, _ input: (Float) -> Creature.Input) { var t: Float = 0; while t < seconds { t += 1 / 60; c.step(1 / 60, input(t)) } }
do {
    var c = Creature(at: .zero)
    let spot = SIMD2<Float>(300, 300)
    run(&c, 1.5) { _ in .init(at: spot) }
    let rest = simd_distance(c.body, spot)
    check(rest > 20 && rest < 60 && c.doing == .rest && c.pace == 20, "stands beside the pointer, not on it (\(rest)); only the tail moves")
    let seat = c.body
    run(&c, 1) { t in .init(at: spot + SIMD2(sin(t * 9) * 4, 0)) }; check(simd_distance(c.body, seat) < 1.5, "stays while the hand moves a little")

    // It looks where it goes, all the way round, and never jumps.
    func going(_ way: SIMD2<Float>) -> Creature { var c = Creature(at: .zero); run(&c, 0.8) { t in .init(at: way * t) }; return c }
    func looks(_ way: SIMD2<Float>) -> SIMD2<Float> { let h = going(way).head; return SIMD2(cos(h), sin(h)) }
    check(looks(SIMD2(400, 0)).x > 0.9 && looks(SIMD2(-400, 0)).x < -0.9 && looks(SIMD2(0, 400)).y > 0.9 && looks(SIMD2(0, -400)).y < -0.9, "looks to the right, the left, the viewer and away")
    check(going(SIMD2(0, -400)).shape().spots.isEmpty && going(SIMD2(0, 400)).shape().spots.count == 2, "no eyes from behind, two from the front")
    for x in [Float(-60), 0, 60] {
        var c = Creature(at: .zero); run(&c, 1) { t in .init(at: SIMD2(x, -300) * min(t * 2, 1)) }
        run(&c, 1.2) { _ in .init(at: SIMD2(x, -300)) }; check(c.doing == .rest && c.shape().spots.count >= 1 && sin(c.head) > 0.2 && c.pace == 20, "shows its face again after it went away (\(x))")
    }
    check(going(SIMD2(1200, 0)).length > 1.3 && going(SIMD2(100, 0)).length < 1.1, "gets long in a hurry")
    var where_ = "", worst: Float = 0, turned: Float = 0, edge: Float = 1e3
    for path in [{ t in t < 1 ? SIMD2(t * 700, 0) : SIMD2(700 - (t - 1) * 700, 0) }, { t in SIMD2(cos(t * 5) * 200, sin(t * 5) * 160) }, { t in SIMD2(sin(t * 11) * 600, cos(t * 8) * 400) }] as [(Float) -> SIMD2<Float>] {
        for pressed in [false, true] {
            var c = Creature(at: path(0)), before = c.shape(), look = c.head
            for i in 1...240 {
                c.step(1 / 120, .init(at: path(Float(i) / 120), pressed: pressed, scrolled: i > 90 && i < 130 ? (i < 110 ? -20 : 20) : 0, louder: i == 150))
                let now = c.shape()
                for (n, (a, b)) in zip(before.bones, now.bones).enumerated() { if simd_length(a.a - b.a) > worst { worst = simd_length(a.a - b.a); where_ = "bone \(n), picture \(i), pressed \(pressed)" }; for j in [b.a, b.b] { edge = min(edge, j.x - j.w, j.y - j.w, Float(Creature.side) - j.x - j.w, Float(Creature.side) - j.y - j.w) } }
                turned = max(turned, abs(c.head - look)); look = c.head; before = now
            }
        }
    }
    check(worst < 9 && turned < 0.16, "no part jumps between two pictures (\(worst) points at \(where_), \(turned) rad)")
    check(edge > 3, "stays inside its square, edge and all (\(edge))")
    run(&c, 1) { t in .init(at: SIMD2(300 + t * 6000, 300)) }; check(simd_distance(c.body, SIMD2(6300, 300)) < Creature.reach + 110, "keeps up with a very fast hand")

    run(&c, 2) { _ in .init(at: .zero) }
    let clicks = c.clicks
    c.step(1 / 60, .init(at: .zero, pressed: true)); c.step(1 / 60, .init(at: .zero)); check(c.clicks == clicks + 1 && c.doing == .pat, "feels even a short click")
    run(&c, 0.5) { _ in .init(at: .zero) }; check(c.doing == .rest, "and is done with it soon")
    run(&c, 0.5) { t in .init(at: SIMD2(t * 200, 0), pressed: true) }; check(c.doing == .carry && c.clicks == clicks + 2 && simd_distance(c.body, SIMD2(100, 0)) < 50, "holds what is dragged")
    run(&c, 1) { _ in .init(at: SIMD2(100, 0)) }; check(c.doing == .rest, "and lets go of it")
let before = c.body
    run(&c, 0.6) { _ in .init(at: SIMD2(100, 0), scrolled: -12) }
    check(c.doing == .roll && c.pace == 120 && c.body.y > before.y + 15, "rolls down beside the pointer while the hand scrolls down")
    run(&c, 2.2) { _ in .init(at: SIMD2(100, 0)) }; check(c.doing == .rest && c.pace == 20 && simd_distance(c.body, before) < 12, "stands up again and comes back (\(c.doing), \(c.pace), \(simd_distance(c.body, before)))")
    run(&c, 0.6) { _ in .init(at: SIMD2(100, 0), scrolled: 12) }; check(c.body.y < before.y - 15, "and up when it scrolls up")
    run(&c, 1.6) { _ in .init(at: SIMD2(100, 0)) }
    c.step(1 / 60, .init(at: SIMD2(100, 0), louder: true)); run(&c, 0.4) { _ in .init(at: SIMD2(100, 0)) }
    check(c.doing == .call && c.call > 0.9 && c.shape().spots.count == 3, "says meow when the volume changes, with its mouth open")
    run(&c, 1.3) { _ in .init(at: SIMD2(100, 0)) }; check(c.doing == .rest && c.call == 0, "only for a moment")
    run(&c, 1) { _ in .init(at: SIMD2(100, 0), waiting: true) }; check(c.doing == .wait && c.idle == 0, "waits while the Mac is busy")
    run(&c, 2) { _ in .init(at: SIMD2(100, 0), text: true) }; check(c.strength > 0.2 && c.strength < 0.4, "faint over text")
    run(&c, 2.5) { _ in .init(at: SIMD2(100, 0)) }; check(c.doing == .sit, "sits down")
    run(&c, 10) { _ in .init(at: SIMD2(100, 0)) }; check(c.doing == .sleep && c.pace == 60 && !c.gone, "falls asleep")
    run(&c, 14) { _ in .init(at: SIMD2(100, 0)) }; check(c.gone && c.strength == 0 && c.pace == 0, "is gone after a long rest, and nothing is drawn")
    run(&c, 0.5) { t in .init(at: SIMD2(100 + t * 100, 0)) }; check(!c.gone && c.strength == 1, "and back at the first move")
}

// Its own calls: when stroked, when the hand comes back, and once in a long while.
do {
    var c = Creature(at: .zero)
    run(&c, 1.2) { t in .init(at: SIMD2(sin(t * 28) * 45, 0)) }; run(&c, 2.2) { _ in .init(at: .zero) }
    check(c.calls == 2 && c.call == 0, "calls twice when the hand strokes it (\(c.calls))")
    for (name, path) in [("a straight way", { t in SIMD2(t * 900, 0) }), ("circles", { t in SIMD2(cos(t * 4) * 200, sin(t * 4) * 200) }), ("small work", { t in SIMD2(sin(t * 5) * 60, 0) })] as [(String, (Float) -> SIMD2<Float>)] {
        var c = Creature(at: path(0)); run(&c, 6) { t in .init(at: path(t)) }; check(c.calls == 0, "silent on \(name)")
    }
    c = Creature(at: .zero); run(&c, 1.2) { t in .init(at: SIMD2(sin(t * 28) * 45, 0), pressed: true) }; check(c.calls == 0, "silent while something is dragged")
    c = Creature(at: .zero); run(&c, 40) { _ in .init(at: .zero) }; run(&c, 1) { t in .init(at: SIMD2(t * 90, 0)) }; check(c.calls == 0, "silent after a short rest")
    run(&c, 130) { _ in .init(at: SIMD2(90, 0)) }; run(&c, 1) { t in .init(at: SIMD2(90 + t * 90, 0)) }; check(c.calls == 1, "greets after a long one (\(c.calls))")
    run(&c, 1210) { t in .init(at: SIMD2(180 + sin(t) * 80, 0)) }; check(c.calls == 3, "once in ten minutes of work (\(c.calls))")
    c = Creature(at: .zero); run(&c, 1) { t in .init(at: .zero, louder: t < 0.02) }; check(c.calls == 0 && c.call > 0, "a change of the volume shows the bubble but makes no sound")
}

// Makes room for what is under the pointer.
do {
    var c = Creature(at: SIMD2(-200, 0)); c.yields = true
    run(&c, 0.5) { t in .init(at: SIMD2(-200 + t * 400, 0)) }; check(c.strength == 1, "there while the hand moves")
    let near = simd_distance(c.body, .zero)
    run(&c, 1.2) { _ in .init(at: .zero) }; let far = simd_distance(c.body, .zero)
    check(far > 58 && c.strength < 0.3, "aside and faint once it stops (\(near) to \(far), \(c.strength))")
    run(&c, 1) { _ in .init(at: .zero) }; check(c.pace == 20 && c.strength < 0.3, "and then at rest there (\(c.pace))")
    run(&c, 1) { t in .init(at: SIMD2(t * 70, 0)) }; check(c.strength < 0.3, "stays aside on the way to the next button")
    run(&c, 0.6) { t in .init(at: SIMD2(70 + t * 900, 0)) }; check(c.strength > 0.95, "back when the hand goes on")
    run(&c, 0.6) { t in .init(at: SIMD2(610 + t * 200, 0), link: true) }; check(c.strength < 0.35, "at once on a link")
    c.yields = false; run(&c, 1.5) { _ in .init(at: SIMD2(730, 0)) }; check(c.strength == 1 && simd_distance(c.body, SIMD2(730, 0)) < 60, "stays close and clear when that is off")
}

// Asleep its belly goes up and down, its feet stay where they are, and it can be seen again.
do {
    for kind in Creature.Kind.allCases {
        var c = Creature(at: .zero, kind: kind); c.yields = true; run(&c, 13) { _ in .init(at: .zero) }
        var low: Float = 1e3, high: Float = -1e3, foot: [Float] = [], step: Float = 0, was: Float?
        for _ in 0..<80 {
            c.step(1 / 20, .init(at: .zero)); let s = c.shape()
            let y = kind == .cat ? s.bones[0].a.y - s.bones[0].a.w : s.pieces.first { $0.place.w == 11 }!.place.y - s.pieces.first { $0.place.w == 11 }!.place.z
            low = min(low, y); high = max(high, y); if let was { step = max(step, abs(y - was)) }; was = y
            foot.append(kind == .cat ? s.bones[4].b.y : s.pieces.first { $0.place.w == 3 }!.place.y)
        }
        check(c.doing == .sleep && high - low > 1.5 && high - low < 6 && step < 0.6, "the \(kind) breathes in its sleep (\(high - low), \(step) at a time)")
        check(foot.max()! - foot.min()! < 0.05 && c.pace == 60 && c.strength > 0.7, "feet still, enough pictures to breathe smoothly, to be seen (\(c.pace), \(c.strength))")
    }
}

// A picture that nobody could tell from the one on the screen is not drawn again: many while it sits down and sits, faint beside the pointer.
do {
    for kind in Creature.Kind.allCases {
        var c = Creature(at: .zero, kind: kind); c.yields = true; run(&c, 0.6) { _ in .init(at: .zero) }
        var last = c.shape(), n = 0, all = 0, t: Float = 0, farthest: Float = 0
        while t < 8 {
            let dt = 1 / max(c.pace, 1); c.step(dt, .init(at: .zero)); t += dt; all += 1
            let s = c.shape()
            if Creature.differs(s, last, strength: c.strength, scale: 2) { last = s; n += 1 }
            else if !s.pieces.isEmpty { farthest = max(farthest, zip(s.pieces, last.pieces).map { simd_reduce_max(abs($0.a - $1.a)) }.max()!) }
        }
        check(n > 8 && n < all * 4 / 5 && farthest * 2 * 0.12 <= 0.11, "the \(kind) sits, faint: \(n) of \(all) pictures, none left out that moved (\(farthest))")
    }
    let c = Creature(at: .zero, kind: .archi), a = c.shape(); var b = a
    check(!Creature.differs(a, b, strength: 1, scale: 2), "the same picture")
    b.pieces[3].a.x += 0.04; check(!Creature.differs(a, b, strength: 1, scale: 2), "less than a tenth of a pixel")
    b.pieces[3].a.x += 0.04; check(Creature.differs(a, b, strength: 1, scale: 2) && !Creature.differs(a, b, strength: 0.12, scale: 2), "more than that is seen, but not when it is faint")
    b = a; b.pieces.removeLast(); check(Creature.differs(a, b, strength: 0.12, scale: 2), "a part that goes is always seen")
}

// The throne is kept while it stands: the same picture as when it is worked out anew.
do {
    var c = Creature(at: .zero, kind: .archi); run(&c, 9.2) { _ in .init(at: .zero) }
    var same = true, seen = 0
    for _ in 0..<200 {
        c.step(1 / 30, .init(at: .zero))
        let one = c.shape().pieces.filter { [45, 48].contains($0.place.w) }, two = c.freshShape().pieces.filter { [45, 48].contains($0.place.w) }
        seen = max(seen, one.count); same = same && one.count == two.count && zip(one, two).allSatisfy { $0.a == $1.a && $0.more == $1.more && $0.place == $1.place }
    }
    check(same && seen > 30, "the kept throne is the throne (\(seen) pieces)")
}

// While the Mac is busy it holds still and only looks again when it is time for something else; it still sits, sleeps and goes.
for kind in Creature.Kind.allCases {
    var c = Creature(at: SIMD2(200, 0), kind: kind), t: Float = 0, drawn = 0, did: [Creature.Doing] = [], frozen = 0
    run(&c, 0.5) { t in .init(at: SIMD2(200 + t * 300, 0)) }
    let rest = Creature.Input(at: SIMD2(350, 0))
    while !c.gone, t < 60 {
        let dt = c.holds ? (c.changesIn ?? 0) + 0.02 : 1 / 30; if c.holds { frozen += 1 }
        t += dt; drawn += 1; c.step(dt, rest); if did.last != c.doing { did.append(c.doing) }
    }
    check(Array(did.suffix(3)) == [.rest, .sit, .sleep] && t > 24 && t < 27 && frozen > 2 && drawn < 300, "busy: the \(kind) sits, sleeps and goes in time, still in between (\(did), \(t), \(drawn) pictures)")
}

// Dizzy when the hand goes round and round, and only then.
do {
    for (kind, way) in [(Creature.Kind.cat, 1), (.robot, -1), (.archi, 1)] as [(Creature.Kind, Float)] {
        var c = Creature(at: SIMD2(70, 0), kind: kind)
        run(&c, 1) { t in .init(at: SIMD2(cos(t * 10) * 70, way * sin(t * 10) * 70)) }; check(c.doing != .dizzy, "one round and a half is nothing")
        var seen = false, worst: Float = 0, last: Float = 0
        run(&c, 1.6) { t in .init(at: SIMD2(cos(10 + t * 10) * 70, way * sin(10 + t * 10) * 70)) }; seen = c.doing == .dizzy && c.pace == 120
        for _ in 0..<240 { c.step(1 / 120, .init(at: .zero)); let x = c.shape().top.x; if last != 0 { worst = max(worst, abs(x - last)) }; last = x }
        check(seen && worst < 5, "dizzy after some rounds (\(kind), \(worst))")
        run(&c, 4) { t in .init(at: SIMD2(t * 20, 0)) }; check(c.dizzy == 0 && c.doing != .dizzy, "and well again")
    }
    for (name, path) in [("to and fro", { t in SIMD2(sin(t * 28) * 45, 0) }), ("a figure of eight", { t in SIMD2(sin(t * 5) * 150, sin(t * 10) * 70) }), ("a slow curve", { t in SIMD2(cos(t * 0.8) * 300, sin(t * 0.8) * 300) })] as [(String, (Float) -> SIMD2<Float>)] {
        var c = Creature(at: path(0)), ever = false; var t: Float = 0
        while t < 12 { t += 1 / 60; c.step(1 / 60, .init(at: path(t))); ever = ever || c.doing == .dizzy }; check(!ever, "not dizzy from \(name)")
    }
}

// The robot and Archi have bodies of their own; no part of them jumps.
for kind in [Creature.Kind.robot, .archi] {
    var worst: Float = 0, part: Float = 0, edge: Float = 1e3, most = 0
    for path in [{ t in t < 1 ? SIMD2(t * 700, 0) : SIMD2(700 - (t - 1) * 700, 0) }, { t in SIMD2(cos(t * 5) * 200, sin(t * 5) * 160) }, { t in SIMD2(sin(t * 11) * 600, cos(t * 8) * 400) }] as [(Float) -> SIMD2<Float>] {
        for pressed in [false, true] {
            var c = Creature(at: path(0), kind: kind), before = c.shape()
            for i in 1...240 {
                c.step(1 / 120, .init(at: path(Float(i) / 120), pressed: pressed, scrolled: i > 90 && i < 130 ? -20 : 0, louder: i == 170))
                let now = c.shape(); most = max(most, now.pieces.count)
                for q in now.pieces where q.more.w > 0 && q.place.w > 0 && q.place.w < 40 {   // from 40 on: flame, bolt and chain, which come and go
                    let r = q.place.z; edge = min(edge, q.place.x - r, q.place.y - r, Float(Creature.side) - q.place.x - r, Float(Creature.side) - q.place.y - r)
                    if let was = before.pieces.first(where: { $0.place.w == q.place.w }) { let d = simd_distance(SIMD2(q.place.x, q.place.y), SIMD2(was.place.x, was.place.y)); if d > worst { worst = d; part = q.place.w } }
                }
                before = now
            }
        }
    }
    check(worst < 9, "no part of the \(kind) jumps between two pictures (\(worst) points, part \(part))")
    check(edge > 3 && most < (kind == .robot ? 48 : 250), "it stays inside its square (\(edge)), \(most) pieces at most")
    func pieces(_ way: SIMD2<Float>) -> Int { var c = Creature(at: .zero, kind: kind); run(&c, 0.8) { t in .init(at: way * t) }; return c.shape().pieces.count }
    check(pieces(SIMD2(0, 400)) > pieces(SIMD2(0, -400)) + 5, "a face in front, none on its back")
}

// Archi has manners of its own.
do {
    var c = Creature(at: .zero, kind: .archi)
    func part(_ n: Float) -> Creature.Piece? { c.shape().pieces.first { $0.place.w == n } }
    func has(_ n: Float) -> Bool { part(n) != nil }
    run(&c, 1.5) { _ in .init(at: .zero) }; let standing = part(32)!.place.y
    run(&c, 1.8) { _ in .init(at: .zero) }; check(c.doing == .sit && abs(part(32)!.place.y - standing) < 5 && !has(41), "it stands guard where the cat sits down")
    run(&c, 2.6) { _ in .init(at: .zero) }; check(has(41), "then plays with a flame")
    run(&c, 6) { _ in .init(at: .zero) }; check(c.doing == .sleep && !has(41) && has(45), "and sleeps on a throne")
    run(&c, 1) { t in .init(at: SIMD2(0, t * 90)) }; check(!has(45), "which is gone when it wakes")
    run(&c, 0.15) { t in .init(at: SIMD2(0, 90), pressed: t < 0.05) }; check(has(43), "a red bolt for a click"); run(&c, 1) { _ in .init(at: .zero) }; check(!has(43), "for a moment")
    run(&c, 0.5) { _ in .init(at: .zero, scrolled: -14) }; check(has(44) && has(46) && part(32)!.place.z < 14, "hauls a chain while the hand scrolls, in a sweat, and is no ball")
    var longest: Float = 0
    for _ in 0..<120 { c.step(1 / 60, .init(at: .zero, scrolled: -14)); longest = max(longest, part(9)?.place.z ?? 0, part(10)?.place.z ?? 0) }
    check(has(47) && longest > 5 && longest < 8.8 / 2 + 4, "out of burning ground, with arms no longer than they are (\(longest))")
    run(&c, 5) { t in .init(at: SIMD2(sin(t) * 3, 0)) }; check(!has(44) && !has(46) && !has(47) && c.doing != .roll, "and lets go of it, and dries")
    // While a slider is dragged it stands still and gives orders; not for any other drag, nor for the wheel.
    check(c.orders == 0, "no orders for the wheel")
    run(&c, 0.6) { t in .init(at: SIMD2(t * 100, 0), pressed: true) }; check(c.doing == .carry && c.orders == 0, "nor for what is not a slider")
    c = Creature(at: SIMD2(300, 0), kind: .archi); run(&c, 1.5) { t in .init(at: SIMD2(300 * max(0, 1 - t * 2), 0)) }
    let stood = c.body, sideBefore = c.ordersWay; run(&c, 1.6) { t in .init(at: SIMD2(t * 250, 0), pressed: true, knob: SIMD2(t * 250, 0)) }
    check(simd_distance(c.body, stood) < 4 && c.orders == 1, "it stays where it is, however far the slider goes (\(simd_distance(c.body, stood)))")
    check(sideBefore != c.ordersWay || c.ordersWay == 1, "and points to where the knob is")
    var leap: Float = 0, bodyWas = c.body; for _ in 0..<360 { c.step(1 / 120, .init(at: SIMD2(400, 0))); leap = max(leap, simd_distance(c.body, bodyWas)); bodyWas = c.body }
    check(leap < 16 && simd_distance(c.body, SIMD2(400, 0)) < 60 && c.orders == 0, "afterwards it walks back to the pointer, without a jump (\(leap))")

    // The golem always stands behind the knob and pushes, with its hands on the knob itself.
    for way: Float in [1, -1] {
        var g = Golem(), before = g.shape(), worst: Float = 0, name: Float = 0, edge: Float = 1e3, most = 0, x: Float = 500, wrong = 0, high: Float = 0
        g.step(1 / 120, knob: SIMD2(x, 300)); check(!g.here && g.shape().pieces.isEmpty, "no golem before the knob moves")
        for i in 0..<840 {
            x += way * (i < 180 ? 1.2 : i < 360 ? -1.5 : i < 420 ? 0 : i < 600 ? 4 : 0)
            let ground = g.ground; g.step(1 / 120, knob: i < 700 ? SIMD2(x, 300) : nil)
            if [170, 590].contains(i), (g.knob.x - g.ground.x) * way < 14 { wrong += 1 }; if i == 350, (g.knob.x - g.ground.x) * way > -14 { wrong += 1 }
            if i < 700, g.knob != SIMD2(x, 300) { wrong += 1 }   // the hands
            high = max(high, abs(g.way) < 1 ? 1 : 0)
            let now = g.shape(), went = g.ground - ground; most = max(most, now.pieces.count)
            for q in now.pieces where q.more.w > 0 {
                let r = q.place.z; edge = min(edge, q.place.x - r, q.place.y - r, Float(Creature.side) - q.place.x - r, Float(Creature.side) - q.place.y - r)
                if i > 2, q.place.w >= 52, let was = before.pieces.first(where: { $0.place.w == q.place.w }) { let d = simd_distance(SIMD2(q.place.x, q.place.y) + went, SIMD2(was.place.x, was.place.y)); if d > worst { worst = d; name = q.place.w } }
            }
            before = now
        }
        check(wrong == 0 && high == 1, "it stands behind the knob and vaults over it when the hand turns back (\(wrong) wrong)")
        check(worst < 9 && edge > 3 && most < 160, "all of it is to be seen and nothing jumps (\(worst) at \(name), edge \(edge), \(most) pieces)")
        check(!g.here, "it is gone after")
    }
    for x: Float in [40, 1000] {
        var g = Golem(); for i in 0..<120 { g.step(1 / 120, knob: SIMD2(x, 300 + Float(i)), upright: true, room: 1020) }
        check(g.here && g.side == (x == 40 ? -1 : 1), "at an upright slider it stands where there is room")
    }
    c = Creature(at: SIMD2(70, 0), kind: .archi); var roared: Float?, struck: Float?, t: Float = 0
    while t < 7 { t += 1 / 60; let a = min(t, 2.4) * 10; c.step(1 / 60, .init(at: SIMD2(cos(a) * 70, sin(a) * 70))); if roared == nil, c.calls == 1 { roared = t }; if struck == nil, c.strikes == 1 { struck = t } }
    check(roared != nil && struck != nil && struck! - roared! > 1.2 && c.strikes == 1 && c.calls == 1, "made furious it roars first, then strikes once (\(roared ?? 0), \(struck ?? 0))")
    // The lightning leaves a hand that points at the pointer, never its body, whichever side the pointer is on and even with its back turned.
    for i in 0..<16 {
        let a = Float(i) * .pi / 8, way = SIMD2(cos(a), sin(a)); var t: Float = 0
        func free(_ from: SIMD2<Float>, _ to: SIMD2<Float>) -> Bool {   // past its trunk, and the hand nearer than the middle of its body
            let chest = Creature.foot - SIMD2(0, 20), d = to - from, k = min(max(simd_dot(chest - from, d) / simd_length_squared(d), 0), 1)
            return simd_distance(from + d * k, chest) > 7 && simd_distance(from, to) < simd_distance(chest, to)
        }
        var c = Creature(at: SIMD2(70, 0), kind: .archi)
        while c.reeling == 0, t < 5 { t += 1 / 60; c.step(1 / 60, .init(at: SIMD2(cos(t * 10), sin(t * 10)) * 70)) }
        let from = SIMD2(cos(t * 10), sin(t * 10)) * 70; run(&c, 1.6) { t in .init(at: from + way * min(t * 600, 300)) }
        check(c.strikes == 1 && free(c.shape().muzzle, Creature.foot + from + way * 300 - c.body), "the lightning leaves its hand (\(i * 22)°)")
        c = Creature(at: .zero, kind: .archi); run(&c, 0.85) { t in .init(at: way * t * 300) }; run(&c, 0.25) { _ in .init(at: way * 255) }
        var before = c.shape(), worst: Float = 0, bolts = 0
        for k in 0..<50 {
            c.step(1 / 120, .init(at: way * 255, pressed: k < 6)); let now = c.shape(), bolt = now.pieces.filter { $0.place.w == 43 }; bolts = max(bolts, bolt.count)
            for n in [Float(14), 15] { let p = now.pieces.first { $0.place.w == n }!, q = before.pieces.first { $0.place.w == n }!; worst = max(worst, simd_distance(SIMD2(p.place.x, p.place.y), SIMD2(q.place.x, q.place.y))) }
            before = now
        }
        check(worst < 9 && bolts > 0 && (sin(c.chest) > -0.5 || bolts == 9), "a click: its hand does not jump (\(worst)), and one bolt from behind (\(bolts))")
    }
}

// Archi as pictures: which one shows for what the figure does (ArchiActor.swift), without loading any.
do {
    /// Lets it live for some seconds, `rate` pictures a second, and writes down what showed.
    func watch(_ c: inout Creature, _ a: inout ArchiActor, _ seconds: Float, _ to: (Float) -> Creature.Input) -> [ArchiActor.Picture] {
        var t: Float = 0, out: [ArchiActor.Picture] = []
        while t < seconds { t += 1 / 60; c.step(1 / 60, to(t)); a.step(1 / 60, c); out.append(a.now) }
        return out
    }
    func acts(_ l: [ArchiActor.Picture]) -> [ArchiAct] { l.reduce(into: []) { if $0.last != $1.act { $0.append($1.act) } } }
    var c = Creature(at: .zero, kind: .archi), a = ArchiActor()
    var seen = watch(&c, &a, 1) { t in .init(at: SIMD2(t * 500, 0)) }
    check(acts(seen).contains(.run) && !seen.last!.left, "it runs to the right"); seen = watch(&c, &a, 1) { t in .init(at: SIMD2(500 - t * 500, 0)) }; check(seen.last!.left && seen.last!.act == .run, "and to the left, mirrored")
    seen = watch(&c, &a, 13) { _ in .init(at: .zero) }
    check(acts(seen) == [.run, .stand, .cross, .watch, .rise, .throne], "at rest: stands, crosses its arms, keeps watch, sits down on its throne (\(acts(seen)))")
    let steps = zip(seen, seen.dropFirst()).filter { $0.act == $1.act && [.cross, .rise].contains($0.act) }.map { $1.index - $0.index }
    check(steps.allSatisfy { 0...1 ~= $0 }, "picture after picture, none left out")
    for (x, y) in zip(seen, seen.dropFirst()) where x.act != y.act { switch y.act { case .cross, .watch, .rise, .throne, .stand: check(y.index == 0, "\(x.act) goes over into the first picture of \(y.act)"); default: break } }
    seen = watch(&c, &a, 0.6) { t in .init(at: SIMD2(t * 700, 0)) }; check(seen.last!.act == .run, "and runs again when the hand does")
    seen = watch(&c, &a, 1) { _ in .init(at: SIMD2(420, 0)) }
    seen = watch(&c, &a, 1) { t in .init(at: SIMD2(420, 0), pressed: t < 0.08) }
    check(seen.first!.act == .strike && seen.last!.act == .stand && a.shots == 1, "a click: it strikes, then stands (\(acts(seen)))")
    check(seen.allSatisfy { !$0.left }, "and looks at the pointer all the while, also as it steps back")
    seen = watch(&c, &a, 1) { _ in .init(at: SIMD2(420, 0), scrolled: -14) }; let down = zip(seen, seen.dropFirst()).filter { $0.act == .chain && $1.act == .chain }.map { ($1.index - $0.index + 36) % 24 - 12 }
    check(seen.last!.act == .chain && down.allSatisfy { $0 >= 0 }, "hauls the chain"); _ = watch(&c, &a, 2) { _ in .init(at: SIMD2(420, 0)) }
    seen = watch(&c, &a, 1) { _ in .init(at: SIMD2(420, 0), scrolled: 14) }; let up = zip(seen, seen.dropFirst()).filter { $0.act == .chain && $1.act == .chain }.map { ($1.index - $0.index + 36) % 24 - 12 }
    check(!up.isEmpty && up.allSatisfy { $0 <= 0 }, "and backwards when the page goes the other way"); _ = watch(&c, &a, 2) { _ in .init(at: SIMD2(420, 0)) }
    seen = watch(&c, &a, 1.2) { t in .init(at: SIMD2(420 + t * 60, 0), pressed: true) }; check(seen.last!.act == .carry || seen.last!.act == .hold, "carries what is dragged (\(acts(seen)))")
    _ = watch(&c, &a, 1.5) { _ in .init(at: SIMD2(492, 0)) }
    seen = watch(&c, &a, 1.5) { t in .init(at: SIMD2(492 + t * 90, 0), pressed: true, knob: SIMD2(492 + t * 90, 0)) }; check(seen.last!.act == .play && c.orders == 1, "gives orders at a slider (\(acts(seen)))")
    // Until an act is loaded it goes on with what it did.
    c = Creature(at: .zero, kind: .archi); a = ArchiActor(); for _ in 0..<800 { c.step(1 / 60, .init(at: .zero)); a.step(1 / 60, c) { $0 == .always } }; check(c.doing == .sleep && a.now.act == .watch, "no throne yet: it keeps watch")
    // In a rage.
    c = Creature(at: SIMD2(70, 0), kind: .archi); a = ArchiActor(); var struck: Int?
    for i in 0..<400 { let w = min(Float(i) / 60, 2.4) * 10; c.step(1 / 60, .init(at: SIMD2(cos(w), sin(w)) * 70)); let n = c.strikes; a.step(1 / 60, c); if n == 1, struck == nil { struck = a.now.act == .rage ? a.now.index : -1 } }
    check(struck.map { (34...40).contains($0) } ?? false, "its finger points when the lightning comes (\(struck ?? -2))")
    // The feet stand still while it does not go anywhere, and it needs few pictures then.
    c = Creature(at: .zero, kind: .archi); a = ArchiActor(); _ = watch(&c, &a, 2) { _ in .init(at: .zero) }; let stood = c.body; _ = watch(&c, &a, 5) { _ in .init(at: .zero) }
    check(simd_distance(stood, c.body) < 0.1 && a.pace(c) == 20 && a.settled, "at rest it stays where it is (\(simd_distance(stood, c.body)), \(a.pace(c)))")
}

// The bolt for a click starts at the hand and ends at the pointer, at every moment and wherever that is; the figure steps back for it.
do {
    for i in 0..<12 {
        let w = Double(i) * .pi / 6, a = CGPoint(x: 300, y: 300), b = CGPoint(x: 300 + cos(w) * 70, y: 300 + sin(w) * 70); var wrong = 0, shapes = Set<String>()
        for k in 0..<38 {
            let t = Float(k) / 60, z = ArchiZap(t, from: a, to: b, seed: i)
            if t < ArchiZap.jump { if !z.main.isEmpty || z.hand <= 0, k > 0 { wrong += 1 }; continue }
            if z.main.first != a { wrong += 1 }; if t > ArchiZap.jump + 0.05, z.main.last.map({ hypot($0.x - b.x, $0.y - b.y) > 0.01 }) ?? true { wrong += 1 }
            if z.main.contains(where: { hypot($0.x - a.x, $0.y - a.y) > 110 }) { wrong += 1 }
            shapes.insert("\(z.main)")
        }
        check(wrong == 0 && shapes.count > 8, "the bolt goes from the hand to the pointer (\(wrong) wrong, \(shapes.count) shapes)")
    }
    let end = ArchiZap(ArchiZap.long, from: .zero, to: CGPoint(x: 60, y: 0), seed: 1); check(end.light == 0 && end.spark == 0 && end.endLight == 0, "and is gone at the end")
    for kind in Creature.Kind.allCases {
        var c = Creature(at: SIMD2(-200, 0), kind: kind); run(&c, 1.5) { t in .init(at: SIMD2(min(0, -200 + t * 300), 0)) }
        let near = simd_length(c.body); var far = near, leap: Float = 0, was = c.body
        for k in 0..<72 { c.step(1 / 120, .init(at: .zero, pressed: k < 8)); far = max(far, simd_length(c.body)); leap = max(leap, simd_distance(c.body, was)); was = c.body }
        run(&c, 1) { _ in .init(at: .zero) }
        if kind == .archi { check(far > near + 20 && far < near + 34 && leap < 5 && abs(simd_length(c.body) - near) < 10, "it steps back to strike, then comes back (\(near), \(far), \(simd_length(c.body)))") } else { check(far - near < 2, "the \(kind) stays") }
    }
}

// The golem in pictures: its fists on the knob whichever way it pushes.
for way: Float in [1, -1] {
    var g = Golem(), x: Float = 500; for _ in 0..<200 { x += way * 1.5; g.step(1 / 120, knob: SIMD2(x, 300)) }
    let (p, off) = g.picture(0), foot = g.ground + off
    check(p.act == .golempush && p.left == (way < 0) && abs((x - foot.x) * way - 28) < 7, "the golem pushes (\((x - foot.x) * way) before its feet)")
}

try? FileManager.default.removeItem(at: root)
print("Pointer: \(passed) passed, \(failed) wrong")
exit(failed == 0 ? 0 : 1)
