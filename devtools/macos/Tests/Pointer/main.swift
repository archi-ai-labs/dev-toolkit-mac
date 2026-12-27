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
func look(_ l: Creature.Kind) -> [PointerRole: PointerImage] { PointerArt.set(l).filter { $0.key == .arrow || $0.key == .hand } }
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
    check(trouble { try k.apply(look(.cat)) } == .elsewhere && s.writes == 0, "nothing changes without the claim")
    check(k.claim() && k.state() == .off, "off to begin with")
    try k.apply(look(.cat))
    check(k.state() == .on && s.store[arrow]!.matches(PointerArt.pointer(.arrow, .cat)), "the cat is on")
    check(k.entries.allSatisfy { $0.original != nil }, "both originals are on disk")
    try k.apply(look(.octopus))
    check(k.entries[0].original!.matches(apple), "a second look does not become the original")
    check(try k.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0) && s.store[hand]!.matches(appleHand, tolerance: 0), "both given back, pixel for pixel")
    let drawn = s.refreshes
    check(try drawn == 3 && k.restore().isEmpty && k.state() == .off && s.refreshes == drawn, "drawn anew after every change; giving back twice is harmless")
}

// MARK: After a crash

do {
    let (s, dir) = fresh()
    var k: PointerKeeper? = try PointerKeeper(server: s, folder: dir)
    check(k!.claim(), "claimed"); try k!.apply(look(.octopus))
    let other = try PointerKeeper(server: s, folder: dir)
    check(!other.claim() && trouble { try other.restore() } == .elsewhere, "a second copy may not touch it while the first lives")
    k = nil   // died without giving back
    check(other.claim(), "the claim is free once its holder is gone")
    check(try other.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0), "the next one gives the originals back")
}
do {
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); try k.apply(look(.octopus))
    try Data("broken".utf8).write(to: dir.appendingPathComponent("changed.plist"))
    check(try k.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0), "a broken list: our art is known by its size, the first originals are used")
    try k.apply(look(.octopus)); try FileManager.default.removeItem(at: dir.appendingPathComponent("changed.plist"))
    try k.apply(look(.cat))
    check(k.entries[0].original!.matches(apple), "a lost list: our own art is not taken for the original")
    try FileManager.default.removeItem(at: dir); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    check(trouble { try k.apply(look(.octopus)) } == .noOriginal(arrow), "everything lost: refuses rather than keeping our art as the original")
}

do {   // the spinning ball of macOS 27.3.1 has 30 frames, and only 24 are taken back
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); s.store[hand]!.frames = 30
    check(trouble { try k.apply(look(.cat)) } == .noWayBack(hand) && s.store[arrow]!.matches(apple) && s.store[hand]!.frames == 30, "what could not be given back is never changed")
}

// MARK: A system that says no, and others who change the pointer

do {
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); s.ignores = [hand]
    check(trouble { try k.apply(look(.cat)) } == .refused("\(hand) (0)"), "success without effect is found out")
    check(s.store[arrow]!.matches(apple) && k.state() == .off, "and what was changed goes back")
    s.ignores = []; try k.apply(look(.cat)); s.ignores = [arrow]
    check(trouble { try k.restore() } == .notGivenBack(arrow) && k.entries.count == 1, "one that will not go back is said, and kept for the next try")
    s.ignores = []
    check(try k.restore() == [.arrow] && s.store[arrow]!.matches(apple), "the next try works")
}
do {
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); try k.apply(look(.cat))
    let red = plain(CGSize(width: 28, height: 40), 0.5); s.store[arrow] = red   // such as a new colour in System Settings
    check(k.state() == .changedElsewhere, "a pointer from somebody else is noticed")
    check(try k.restore() == [.hand] && s.store[arrow]!.matches(red), "and left alone")
    s.store[hand] = nil; try k.apply(look(.cat)); s.store[arrow] = red
    check(try k.restore() == [.hand] && s.store[hand] == nil, "a hand that was not loaded is taken away again")
    try k.apply(look(.cat)); s.store[arrow] = red; s.store[hand] = nil
    check(k.state() == .off, "loaded anew by macOS: may be put on again")
}

// MARK: The art

for look in Creature.Kind.allCases {
    for role in PointerRole.allCases {
        let p = PointerArt.pointer(role, look), size = PointerArt.canvas(role), n = PointerArt.frames(role)
        check(p.pictures.map(\.width) == PointerArt.scales(role).map { Int(size.width * $0) } && p.pictures.allSatisfy { $0.height * Int(size.width) == $0.width * Int(size.height) * n }, "\(look) \(role): every resolution, frames below each other")
        let whole = PointerArt.picture(role, look, scale: 10)!, w = whole.width, h = whole.height / n, plain = PointerImage.Picture(whole)!.plain!
        var top = Int.max, left = Int.max, right = 0, bottom = 0
        for y in 0..<h { for x in 0..<w where plain[(y * w + x) * 4 + 3] > 200 { top = min(top, y); left = min(left, x); right = max(right, x); bottom = max(bottom, y) } }
        let hot = CGPoint(x: p.hot.x * 10, y: p.hot.y * 10)
        check(right < w - 8 && bottom < h - 8 && left > 8 && top > 8, "\(look) \(role): nothing is cut off")
        check(plain[((Int(hot.y) + 4) * w + Int(hot.x) + 1) * 4 + 3] > 200, "\(look) \(role): the hot spot is on the shape")
        check(CGFloat(top) > hot.y - 25 && CGFloat(top) < hot.y && (role == .hand || (CGFloat(left) > hot.x - 25 && CGFloat(left) < hot.x)), "\(look) \(role): only the rim is beyond the hot spot")
    }
    let sizes = PointerRole.allCases.map(PointerArt.canvas)
    check(!sizes.contains(CGSize(width: 28, height: 40)) && !sizes.contains(CGSize(width: 32, height: 32)) && !sizes.contains(CGSize(width: 24, height: 24)), "never the size of a system pointer")
}
let turning = PointerArt.pointer(.busy, .cat)
let again = try PropertyListDecoder().decode(PointerImage.self, from: PropertyListEncoder().encode(turning))
check(turning.frames == 24 && again.matches(turning, tolerance: 0), "written and read again it is the same")

// MARK: The animal

func run(_ c: inout Creature, _ seconds: Float, _ input: (Float) -> Creature.Input) { var t: Float = 0; while t < seconds { t += 1 / 60; c.step(1 / 60, input(t)) } }
for kind in Creature.Kind.allCases {
    var c = Creature(kind, at: .zero)
    let spot = SIMD2<Float>(300, 200)
    run(&c, 2) { _ in .init(at: spot) }
    let rest = simd_distance(c.body, spot)
    check(rest > 25 && rest < 60 && c.pose == .rest && c.pause != nil, "\(kind): comes to sit beside the pointer, not on it (\(rest))")
    let seat = c.body
    run(&c, 1) { t in .init(at: spot + SIMD2(sin(t * 9) * 8, 0)) }; check(c.body == seat && c.pose == .rest, "\(kind): stays seated while the hand moves a little")
    run(&c, 1) { t in .init(at: SIMD2(300 + t * 6000, 200)) }
    check(simd_distance(c.body, SIMD2(6400, 200)) < Creature.reach + 120 && c.pose == .go && c.pause == nil && c.facesRight, "\(kind): keeps up with a very fast hand, looking ahead")
    run(&c, 0.5) { t in .init(at: SIMD2(sin(t * 40) * 900, cos(t * 31) * 700), pressed: t > 0.2) }
    check(c.body.x.isFinite && c.body.y.isFinite, "\(kind): survives being shaken")
    run(&c, 2) { _ in .init(at: .zero) }
    let clicks = c.clicks
    c.step(1 / 60, .init(at: .zero, pressed: true)); c.step(1 / 60, .init(at: .zero)); check(c.clicks == clicks + 1 && c.pose == .pat, "\(kind): feels even a short click")
    run(&c, 0.4) { _ in .init(at: .zero) }; check(c.pose == .rest, "\(kind): and is done with it soon")
    run(&c, 1) { _ in .init(at: .zero, pressed: true) }; check(c.pose == .pat && c.clicks == clicks + 2, "\(kind): holds on while the button is down, one click only")
    run(&c, 1) { _ in .init(at: .zero, waiting: true) }; check(c.pose == (kind == .cat ? .go : .wait) && c.idle == 0, "\(kind): is busy while the Mac is")
    run(&c, 2) { _ in .init(at: .zero, text: true) }; check(c.strength > 0.2 && c.strength < 0.4, "\(kind): faint over text")
    // At rest it is asked only when there is something new to show.
    var asked = 0, t: Float = 0
    while t < 8 { let p = c.pause ?? 1 / 60; t += p; asked += 1; c.step(p, .init(at: .zero)) }
    check(asked < 40, "\(kind): sits without much work (\(asked) looks in 8 s)")
    run(&c, 4) { _ in .init(at: .zero) }; check(c.pose == .sleep && !c.gone, "\(kind): falls asleep")
    run(&c, 18) { _ in .init(at: .zero) }; check(c.gone && c.strength == 0 && c.pause == .infinity, "\(kind): is gone after a long rest, and nothing runs")
    run(&c, 0.5) { t in .init(at: SIMD2(t * 100, 0)) }; check(!c.gone && c.strength == 1 && c.pose != .sleep, "\(kind): and back at the first move")
    run(&c, 2) { _ in .init(at: .zero, room: SIMD2(-1, -1)) }; check(c.body.x < 0 && c.body.y < 0 && c.facesRight, "\(kind): sits on the other side near an edge")

    let pictures = CreatureArt.all(kind, scale: 2)
    check(pictures.count == Creature.Pose.allCases.reduce(0) { $0 + $1.frames } + Creature.Pose.rest.frames, "\(kind): every picture is there")
    let cut = pictures.filter { _, p in
        let w = p.width, h = p.height, raw = PointerImage.Picture(p)!.plain!
        return (0..<w).contains { x in raw[x * 4 + 3] > 0 || raw[((h - 1) * w + x) * 4 + 3] > 0 } || (0..<h).contains { y in raw[y * w * 4 + 3] > 0 || raw[(y * w + w - 1) * 4 + 3] > 0 }
    }
    check(cut.isEmpty, "\(kind): no picture is cut off (\(cut.keys.map { "\($0.pose) \($0.frame)" }))")
}

try? FileManager.default.removeItem(at: root)
print("Pointer: \(passed) passed, \(failed) wrong")
exit(failed == 0 ? 0 : 1)
