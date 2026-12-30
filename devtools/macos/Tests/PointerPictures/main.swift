import AppKit
import Metal

// The pictures of Archi beside the pointer (Pointer/ArchiStudio.swift), made here as the app makes them, into a temporary folder. Shows nothing.

var passed = 0, failed = 0
func check(_ ok: Bool, _ what: String, line: UInt = #line) { if ok { passed += 1 } else { failed += 1; print("  WRONG [line \(line)] \(what)") } }
let root = FileManager.default.temporaryDirectory.appendingPathComponent("archi-pictures-\(UUID().uuidString)", isDirectory: true)
defer { try? FileManager.default.removeItem(at: root) }
func end() -> Never { try? FileManager.default.removeItem(at: root); print("Pointer pictures: \(passed) passed, \(failed) wrong"); exit(failed == 0 ? 0 : 1) }

guard let device = MTLCreateSystemDefaultDevice() else { print("Pointer pictures: no graphics processor here, not checked"); exit(0) }
check(ArchiStudio.main([root.path]) != 0 && ArchiStudio.main([root.path, "9"]) != 0, "it wants a folder and a scale")
let scale = 2; check(ArchiStudio.main([root.path, "\(scale)"]) == 0, "the pictures are made")

/// One picture as premultiplied numbers, with the ground spot in the same place for all.
struct Shot { var p: [Int], w: Int, h: Int }
let W = 120 * scale, H = 110 * scale, footX = 60 * scale, footY = 95 * scale
var pages: [ArchiAct: ArchiAlbum.Page] = [:]
for a in ArchiAct.allCases { if let p = ArchiAlbum.Page(root, a, device) { pages[a] = p } }
check(pages.count == ArchiAct.allCases.count, "every act can be loaded (\(pages.count))"); if pages.count != ArchiAct.allCases.count { end() }
func shot(_ act: ArchiAct, _ i: Int) -> Shot {
    let page = pages[act]!, s = page.sheet, w = Int(s.width) * scale, h = Int(s.height) * scale, x0 = i % s.columns * w, y0 = i / s.columns * h; var out = Shot(p: Array(repeating: 0, count: W * H * 4), w: W, h: H)
    let raw = page.surface.baseAddress.assumingMemoryBound(to: UInt8.self), row = page.surface.bytesPerRow
    for y in 0..<h { let Y = y + footY - Int(s.footY) * scale; guard Y >= 0, Y < H else { continue }
        for x in 0..<w { let X = x + footX - Int(s.footX) * scale; if X >= 0, X < W { for k in 0..<4 { out.p[(Y * W + X) * 4 + k] = Int(raw[(y0 + y) * row + (x0 + x) * 4 + k]) } } } }
    return out
}
/// How different two pictures are: the mean over what is seen of either.
func apart(_ a: Shot, _ b: Shot) -> Double {
    var sum = 0, n = 0; for i in stride(from: 0, to: a.p.count, by: 4) where a.p[i + 3] > 8 || b.p[i + 3] > 8 { n += 1; for k in 0..<4 { sum += abs(a.p[i + k] - b.p[i + k]) } }
    return n == 0 ? 0 : Double(sum) / Double(n * 4)
}
/// The lowest row of the figure itself (not its white edge or shade), in points above the ground.
func low(_ s: Shot) -> Double {
    for y in stride(from: H - 1, through: 0, by: -1) { if (0..<W).filter({ let i = (y * W + $0) * 4; return s.p[i + 3] > 200 && max(s.p[i], s.p[i + 1], s.p[i + 2]) < 130 }).count >= 3 { return Double(footY - 1 - y) / Double(scale) } }
    return 99
}

// Feet on the ground.
for act in [ArchiAct.stand, .cross, .watch, .strike, .hold, .call, .play, .rage] {
    let l = stride(from: 0, to: act.count, by: max(1, act.count / 12)).map { low(shot(act, $0)) }
    check(l.min()! > -2.1 && l.max()! < 1 && l.max()! - l.min()! <= 0.5, "\(act): its feet stay on the ground (\(l.min()!)...\(l.max()!))")
}
for act in [ArchiAct.run, .carry] { let l = (0..<act.count).map { low(shot(act, $0)) }; check(l.min()! > -2.1 && l.max()! < 2.6, "\(act): a foot is on the ground or just above it (\(l.min()!)...\(l.max()!))") }

// No jump in place: from one act to the next no more changes than from picture to picture while it crosses its arms.
let crossing = (0..<ArchiAct.cross.count - 1).map { apart(shot(.cross, $0), shot(.cross, $0 + 1)) }.max()!
func last(_ a: ArchiAct) -> Int { a.count - 1 }
for (a, i, b, j) in [(.stand, 0, .cross, 0), (.cross, last(.cross), .watch, 0), (.watch, 0, .rise, 0), (.rise, last(.rise), .throne, 0), (.stand, 0, .call, 0), (.stand, last(.stand), .stand, 0), (.watch, last(.watch), .watch, 0), (.throne, last(.throne), .throne, 0),
                     (.stand, last(.stand) / 2, .cross, 0), (.watch, last(.watch) / 2, .cross, last(.cross))] as [(ArchiAct, Int, ArchiAct, Int)] {
    let d = apart(shot(a, i), shot(b, j)); check(d <= crossing, "\(a) \(i) to \(b) \(j) does not jump (\(d), crossing its arms \(crossing))")
}
let pushing = (0..<last(.golempush)).map { apart(shot(.golempush, $0), shot(.golempush, $0 + 1)) }.max()!, leaning = (0..<last(.golemlean)).map { apart(shot(.golemlean, $0), shot(.golemlean, $0 + 1)) }.max()!
for (a, i, b, j) in [(.golemrise, last(.golemrise), .golemrest, 0), (.golemrest, last(.golemrest), .golemrest, 0), (.golemrest, 0, .golemlean, 0), (.golemlean, last(.golemlean), .golempush, 0), (.golempush, last(.golempush), .golempush, 0)] as [(ArchiAct, Int, ArchiAct, Int)] {
    let d = apart(shot(a, i), shot(b, j)); check(d <= max(pushing, leaning), "\(a) \(i) to \(b) \(j) does not jump (\(d), pushing \(pushing), leaning \(leaning))")
}

// The hand the bolt leaves from is where the finger is.
do {
    let s = shot(.strike, 6), y = footY + Int(ArchiActor.hand.y) * scale; var tip = 0
    for x in 0..<W { let i = (y * W + x) * 4; if s.p[i + 3] > 200, max(s.p[i], s.p[i + 1], s.p[i + 2]) < 200 { tip = x } }
    let far = Double(tip - footX) / Double(scale); check(abs(far - Double(ArchiActor.hand.x)) < 4, "its finger is \(far) points out, the bolt starts at \(ArchiActor.hand.x)")
}

// With their fire, drawn as in the app: green round the golem's stones, mirrored when it looks the other way, nothing cut off at the edge.
guard let source = CommandLine.arguments.dropFirst().first.flatMap({ try? String(contentsOfFile: $0, encoding: .utf8) }), let painter = CreaturePainter(source: source) else { check(false, "the shader is compiled"); end() }
func drawn(_ act: ArchiAct, _ i: Int, _ t: Float, left: Bool = false) -> [UInt8] {
    let image = painter.picture(.init(page: pages[act]!, picture: .init(act: act, index: i, left: left), time: t), scale: CGFloat(scale))!, n = image.width; var raw = [UInt8](repeating: 0, count: n * n * 4)
    let c = CGContext(data: &raw, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!; c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n)); return raw
}
let n = Int(Creature.side) * scale
for (act, burns) in [(ArchiAct.golempush, true), (.golemrest, true), (.throne, true), (.chain, true), (.stand, false)] {
    let page = pages[act]!.sheet, x0 = Int(Creature.foot.x) - Int(page.footX), y0 = Int(Creature.foot.y) - Int(page.footY), now = drawn(act, 3, 1), later = drawn(act, 3, 1.4), other = drawn(act, 3, 1, left: true)
    let cell = pages[act]!, w = Int(page.width) * scale, x1 = 3 % page.columns * w, y1 = 3 / page.columns * Int(page.height) * scale, raw = cell.surface.baseAddress.assumingMemoryBound(to: UInt8.self); var wrong = 0, green = 0, moved = 0, edge = 0, mirror = 0
    for y in 0..<n { for x in 0..<n {
        let i = (y * n + x) * 4, inX = x - x0 * scale, inY = y - y0 * scale, m = (y * n + n - 1 - x) * 4   // the ground spot is in the middle of the square
        let inside = inX >= 0 && inX < w && inY >= 0 && inY < Int(page.height) * scale, solid = inside ? raw[(y1 + inY) * cell.surface.bytesPerRow + (x1 + inX) * 4 + 3] : 0
        if solid > 250, page.vents[3].isEmpty, (0..<3).contains(where: { abs(Int(now[i + $0]) - Int(raw[(y1 + inY) * cell.surface.bytesPerRow + (x1 + inX) * 4 + $0])) > 2 }) { wrong += 1 }
        if solid < 10, now[i + 1] > 60, now[i + 1] > now[i + 2] { green += 1 }
        if (0..<4).contains(where: { abs(Int(now[i + $0]) - Int(later[i + $0])) > 12 }) { moved += 1 }
        if x < 2 || y < 2 || x > n - 3 || y > n - 3, now[i + 3] > 3 { edge += 1 }
        if (0..<4).contains(where: { abs(Int(now[i + $0]) - Int(other[m + $0])) > 40 }) { mirror += 1 }
    } }
    check(wrong == 0 && edge == 0, "\(act): pixel on pixel, nothing cut off (\(wrong), \(edge))")
    check(burns ? (green > 60 || act == .chain) && moved > 60 : green == 0 && moved == 0, "\(act): \(burns ? "burns by the clock" : "does not burn") (\(green), \(moved))")
    check(mirror < 60, "\(act): mirrored about the ground spot (\(mirror))")
}

// What of the golem is under the ground does not burn.
for i in 0..<ArchiAct.golemrise.count {
    let raw = drawn(.golemrise, i, 2), y = (Int(Creature.foot.y) + 4) * scale; var under = 0; for j in y * n..<n * n where raw[j * 4 + 3] > 60 { under += 1 }
    check(under == 0, "golem coming up, picture \(i): no fire under the ground (\(under))")
}

// The album: pictures that are on disk already are opened, but never before the one who asks is done asking; acts come and go.
MainActor.assumeIsolated {
    let program = URL(fileURLWithPath: CommandLine.arguments[0]), facts = try! FileManager.default.attributesOfItem(atPath: program.path), shelf = root.appendingPathComponent("shelf"), name = "\(Int((facts[.modificationDate] as! Date).timeIntervalSince1970))-\(facts[.size] as! Int)-\(scale)x"
    try! FileManager.default.createDirectory(at: shelf.appendingPathComponent(name), withIntermediateDirectories: true)
    for a in ArchiAct.allCases { for e in ["png", "json"] { try! FileManager.default.copyItem(at: root.appendingPathComponent("\(a.rawValue).\(e)"), to: shelf.appendingPathComponent("\(name)/\(a.rawValue).\(e)")) } }
    var album: ArchiAlbum?; ArchiAlbum.open(scale: scale, in: shelf, device: device, program: program) { album = $0 }
    check(album == nil, "not at once")
    func wait(_ until: () -> Bool) { let end = Date().addingTimeInterval(5); while !until(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
    wait { album != nil }; guard let album else { check(false, "pictures on disk are opened"); return }
    album.want([.throne], 0); wait { album.here(.always) && album.here(.throne) }; check(album.here(.always) && album.here(.throne) && album[.throne] != nil && !album.here(.golem), "what is wanted is loaded, and only that")
    let full = album.size; album.want([], 2); check(album.here(.throne), "kept for a moment"); album.want([], 5); check(!album.here(.throne) && album[.throne] == nil && album.here(.always) && album.size < full, "then let go, but not the everyday ones")
    album.want([.golem], 6); wait { album.here(.golem) }; album.rest(); check(!album.here(.golem) && album.here(.always), "nothing but the everyday ones while it is gone")
}

// What it takes: the everyday acts stay in memory, the others come and go.
let bytes = Dictionary(grouping: pages, by: { $0.key.group }).mapValues { $0.reduce(0) { $0 + $1.value.surface.allocationSize } }, most = bytes.filter { $0.key != .always }.values.max()!
check(bytes[.always]! < 9_000_000 && most < 7_000_000, "memory: \(bytes.mapValues { $0 / 1_000 }) KB")
print("  memory of the pictures at \(scale)x in KB: \(bytes.map { "\($0.key) \($0.value / 1000)" }.sorted().joined(separator: ", "))")
end()
