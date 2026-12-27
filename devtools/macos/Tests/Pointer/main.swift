import CoreGraphics
import Foundation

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
    func write(_ name: String, _ image: PointerImage) -> Int32 { writes += 1; if !ignores.contains(name) { store[name] = image }; return 0 }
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
func look(_ l: PointerArt.Look) -> [PointerRole: PointerImage] { [.arrow: PointerArt.pointer(.arrow, l), .hand: PointerArt.pointer(.hand, l)] }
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
    try k.apply(look(.ghost))
    check(k.entries[0].original!.matches(apple), "a second look does not become the original")
    check(try k.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0) && s.store[hand]!.matches(appleHand, tolerance: 0), "both given back, pixel for pixel")
    let drawn = s.refreshes
    check(try drawn == 3 && k.restore().isEmpty && k.state() == .off && s.refreshes == drawn, "drawn anew after every change; giving back twice is harmless")
}

// MARK: After a crash

do {
    let (s, dir) = fresh()
    var k: PointerKeeper? = try PointerKeeper(server: s, folder: dir)
    check(k!.claim(), "claimed"); try k!.apply(look(.screen))
    let other = try PointerKeeper(server: s, folder: dir)
    check(!other.claim() && trouble { try other.restore() } == .elsewhere, "a second copy may not touch it while the first lives")
    k = nil   // died without giving back
    check(other.claim(), "the claim is free once its holder is gone")
    check(try other.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0), "the next one gives the originals back")
}
do {
    let (s, dir) = fresh(), k = try PointerKeeper(server: s, folder: dir)
    _ = k.claim(); try k.apply(look(.screen))
    try Data("broken".utf8).write(to: dir.appendingPathComponent("changed.plist"))
    check(try k.restore().count == 2 && s.store[arrow]!.matches(apple, tolerance: 0), "a broken list: our art is known by its size, the first originals are used")
    try k.apply(look(.screen)); try FileManager.default.removeItem(at: dir.appendingPathComponent("changed.plist"))
    try k.apply(look(.cat))
    check(k.entries[0].original!.matches(apple), "a lost list: our own art is not taken for the original")
    try FileManager.default.removeItem(at: dir); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    check(trouble { try k.apply(look(.ghost)) } == .noOriginal(arrow), "everything lost: refuses rather than keeping our art as the original")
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

func alpha(_ i: CGImage, _ x: Int, _ y: Int) -> Int { Int(PointerImage.Picture(i)!.plain![(y * i.width + x) * 4 + 3]) }
for look in PointerArt.Look.allCases {
    for role in PointerRole.allCases {
        let p = PointerArt.pointer(role, look), size = PointerArt.canvas(role)
        check(p.pictures.map(\.width) == [1, 2, 5, 10].map { Int(size.width) * $0 }, "\(look) \(role): four resolutions")
        let big = PointerArt.picture(role, look, scale: 10)!, plain = PointerImage.Picture(big)!.plain!
        var top = Int.max, left = Int.max, right = 0, bottom = 0
        for y in 0..<big.height { for x in 0..<big.width where plain[(y * big.width + x) * 4 + 3] > 200 { top = min(top, y); left = min(left, x); right = max(right, x); bottom = max(bottom, y) } }
        let hot = CGPoint(x: p.hot.x * 10, y: p.hot.y * 10)
        check(alpha(big, Int(hot.x) + (role == .arrow ? 1 : 0), Int(hot.y) + 4) > 200, "\(look) \(role): the hot spot is on the shape")
        check(CGFloat(top) > hot.y - 25 && CGFloat(top) < hot.y && (role == .hand || (CGFloat(left) > hot.x - 25 && CGFloat(left) < hot.x)), "\(look) \(role): only the rim is beyond the hot spot")
        check(right < big.width - 10 && bottom < big.height - 10, "\(look) \(role): nothing is cut off")
        check(right - left < 200 && bottom - top < 250, "\(look) \(role): no bigger than needed (\(right - left) × \(bottom - top))")
    }
}
let blink = PointerArt.pointer(.arrow, .screen, blinks: true)
check(blink.frames == 24 && blink.pictures[0].height == 37 * 24 && !blink.matches(PointerArt.pointer(.arrow, .screen)), "the blinking one has its frames below each other")
let back = try PropertyListDecoder().decode(PointerImage.self, from: PropertyListEncoder().encode(blink))
check(back.matches(blink, tolerance: 0), "written and read again it is the same")
let still = PointerArt.pointer(.arrow, .screen), one = still.pictures[1].plain!, many = blink.pictures[1].plain!
check(zip(many, one).allSatisfy { abs(Int($0) - Int($1)) <= 8 }, "the first frame is the still pointer")

try? FileManager.default.removeItem(at: root)
print("Pointer: \(passed) passed, \(failed) wrong")
exit(failed == 0 ? 0 : 1)
