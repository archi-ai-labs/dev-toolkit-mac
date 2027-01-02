// The code ⌥⌘ and a flick (Clip/FlickCode.swift, FlickSign.swift): what counts, what does not, where the names stand. Shows nothing.
//   run-flick-tests [DIR]   with a folder, the names are drawn into pictures there too
import AppKit

setvbuf(stdout, nil, _IOLBF, 0)
var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failed += 1; print("FAILED: \(what)") } }
typealias E = FlickCode.Event
let none = E.mods(command: false, option: false, other: false), both = E.mods(command: true, option: true, other: false)
let cmd = E.mods(command: true, option: false, other: false), opt = E.mods(command: false, option: true, other: false)
let shift = E.mods(command: true, option: true, other: true)
func p(_ x: CGFloat, _ y: CGFloat) -> E { .at(CGPoint(x: x, y: y)) }
func run(_ what: String, _ events: [(Double, E)], _ want: [FlickCode.Result], idle: Bool = true, back: Bool = false) {
    var c = FlickCode(), got: [FlickCode.Result] = []
    c.hasBack = back
    for (at, e) in events { if let r = c.feed(e, at: at) { got.append(r) } }
    check(got == want, "\(what): \(got), expected \(want)")
    check(c.isIdle == idle, "\(what): \(idle ? "ready again" : "still at it")")
    check(!c.isIdle || !c.isShowing, "\(what): nothing left on the screen")
}
let touch: [(Double, E)] = [(0, opt), (0.01, both), (0.09, cmd), (0.1, none)]

run("touch, flick up", touch + [(0.15, p(100, 100)), (0.2, p(102, 120)), (0.25, p(104, 160))], [.show, .pick(.up)])
run("touch, flick left", touch + [(0.15, p(100, 100)), (0.25, p(40, 96))], [.show, .pick(.left)])
run("touch, flick right", touch + [(0.15, p(100, 100)), (0.25, p(160, 96))], [.show, .pick(.right)])
run("touch, flick down: never mind", touch + [(0.15, p(100, 100)), (0.25, p(100, 40))], [.show, .hide])
run("touch, arrow down: never mind", touch + [(0.5, .arrow(.down))], [.show, .hide])
run("something is open: down goes back", touch + [(0.15, p(100, 100)), (0.25, p(100, 40))], [.show, .pick(.down)], back: true)
run("something is open: arrow down", touch + [(0.5, .arrow(.down))], [.show, .pick(.down)], back: true)
run("something is open: held and flicked down", [(0, both), (0.03, p(0, 100)), (0.12, p(5, 30)), (0.2, none)], [.pick(.down)], back: true)
run("a small move is not a flick", touch + [(0.15, p(100, 100)), (0.25, p(130, 110))], [.show], idle: false)
run("touch, an arrow", touch + [(0.5, .arrow(.right))], [.show, .pick(.right)])
run("touch, Esc", touch + [(0.5, .close)], [.show, .hide])
run("touch, typing goes on", touch + [(0.5, .press)], [.show, .hide])
run("touch, nothing more", touch + [(3.9, .tick), (4.1, .tick)], [.show, .hide])
run("⌘ first, then ⌥", [(0, cmd), (0.02, both), (0.1, opt), (0.12, none)], [.show], idle: false)
run("held and flicked", [(0, both), (0.03, p(0, 0)), (0.12, p(60, 5)), (0.2, none)], [.pick(.right)])
run("one flick opens one thing", [(0, both), (0.03, p(0, 0)), (0.12, p(60, 0)), (0.18, p(160, 0)), (0.24, p(260, 0)), (0.3, none)], [.pick(.right)])
run("held still shows the names, letting go hides them", [(0, both), (0.1, .tick), (0.25, .tick), (0.26, .tick), (0.7, none)], [.show, .hide])
run("held still, then flicked", [(0, both), (0.05, p(0, 0)), (0.25, .tick), (0.6, p(0, 50)), (0.7, none)], [.show, .pick(.up)])
run("let go between showing and the longest touch: they stay", [(0, both), (0.23, .tick), (0.28, none)], [.show], idle: false)
run("⌥⌘ and a key is a shortcut of the app", [(0, both), (0.05, .press), (0.1, p(0, 0)), (0.15, p(90, 0)), (0.2, none)], [])
run("⌥⌘ and a click", [(0, both), (0.23, .tick), (0.4, .press), (0.5, p(0, 0)), (0.6, p(90, 0)), (0.7, none)], [.show, .hide])
run("⌥⇧⌘", [(0, both), (0.04, shift), (0.08, both), (0.1, none)], [])
run("only ⌘, only ⌥", [(0, cmd), (0.08, none), (0.2, opt), (0.28, none)], [])
run("⌘ held long, ⌥ touched late", [(0, cmd), (1, both), (1.05, none)], [])
run("the names wait, ⌘ goes down for something else", touch + [(0.5, cmd), (0.55, .press), (0.6, none)], [.show, .hide])
run("twice in a row", touch + [(0.2, .arrow(.up))] + touch.map { ($0.0 + 1, $0.1) } + [(1.2, .arrow(.left))], [.show, .pick(.up), .show, .pick(.left)])
run("nothing happens by moving alone", [(0, p(0, 0)), (0.1, p(300, 0)), (0.2, .tick), (0.3, .press)], [])

check(FlickSign.event([.maskCommand, .maskAlternate]) == both && FlickSign.event([]) == none && FlickSign.event([.maskCommand, .maskShift]) == .mods(command: true, option: false, other: true), "flags of macOS as events")
let area = NSRect(x: 0, y: 0, width: 1440, height: 900)
for at in [NSPoint(x: 0, y: 0), NSPoint(x: 1440, y: 900), NSPoint(x: 700, y: 400), NSPoint(x: 5, y: 890)] {
    check(area.contains(NSRect(origin: FlickRose.origin(at, in: area), size: FlickRose.size)), "every name is on the screen, pointer at \(at)")
}
check(FlickRose.origin(NSPoint(x: 700, y: 400), in: area) == NSPoint(x: 576, y: 276), "in the open the dot is under the pointer")
for lang in Lang.allCases {
    Lang.override = lang
    let ways = FlickCode.Way.allCases, boxes = ways.map(FlickRoseView.box), m = FlickRose.middle
    for (way, b) in zip(ways, boxes) {
        let far = [NSPoint(x: b.minX, y: b.minY), NSPoint(x: b.maxX, y: b.minY), NSPoint(x: b.minX, y: b.minY + 16), NSPoint(x: b.maxX, y: b.minY + 16)].map { hypot($0.x - m.x, $0.y - m.y) }.max()!
        check(far <= FlickRose.size.width / 2 - 8, "\(lang): \(FlickSign.name(way)) stands inside the disc, \(far)")
        check(NSImage(systemSymbolName: FlickRoseView.icon(way), accessibilityDescription: nil) != nil, "there is a symbol for \(way)")
        check(FlickRoseView.part(way).contains(NSPoint(x: b.midX, y: b.midY)), "\(way): the lit part is where the name is")
    }
    check(!(0..<4).contains { i in (0..<i).contains { boxes[$0].intersects(boxes[i]) } }, "\(lang): no name covers another")
    guard CommandLine.arguments.count > 1 else { continue }
    for dark in [false, true] { for only in [nil, FlickCode.Way.up] {
        let v = FlickRoseView(frame: NSRect(origin: .zero, size: FlickRose.size)); v.only = only; v.back = !dark
        v.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("flick-\(lang)-\(dark ? "dark" : "light")\(only == nil ? "" : "-pick").png"))
    } }
}
// MARK: One timer for all who look at the keys (Clip/KeyLoop.swift)

MainActor.assumeIsolated {
    final class Who {}
    let loop = KeyLoop(), copy = Who(), flick = Who()
    var c = 0, f = 0
    func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    check(loop.every == nil, "nobody there: it stands still")
    loop.join(copy, every: 0.04, slack: 0.008) { c += 1 }
    check(loop.every == 0.04, "the copy keys alone: their own pace")
    loop.join(flick, every: 1.0 / 30, slack: 0.006) { f += 1 }
    check(loop.every == 1.0 / 30, "both: the faster one")
    c = 0; f = 0; spin(1)
    check(c == f && (20...31).contains(c), "both look each time, \(c) and \(f) in a second, not 55 wakings")
    loop.join(copy, every: 0.01, slack: 0.001) { c += 1 }
    check(loop.every == 0.01, "⌘ down: a hundred a second")
    loop.join(flick, every: 1.0 / 60, slack: 0.002) { f += 1 }
    check(loop.every == 0.01, "the flick does not slow it")
    loop.join(copy, every: 0.04, slack: 0.008) { c += 1 }
    check(loop.every == 1.0 / 60, "⌥ alone: sixty")
    loop.leave(copy); c = 0; f = 0; loop.tick()
    check(c == 0 && f == 1, "who has left is not asked")
    loop.join(copy, every: 0.04, slack: 0.008) { loop.leave(flick); loop.leave(copy) }
    loop.join(flick, every: 1.0 / 60, slack: 0.002) { f += 1 }
    loop.tick()
    check(loop.every == nil, "leaving in the middle of a look is fine")
}

// MARK: Both of them on it, with made-up keys for the copy

MainActor.assumeIsolated {
    let keys = CopyKeys(), flick = FlickSign(), loop = KeyLoop.shared
    var held = false, c = false, doubles = 0
    keys.sense = .init(mayAsk: { true }, command: { _ in held }, c: { _, _ in c }, downs: { 0 }, board: { 0 })
    keys.onDouble = { _ in doubles += 1 }
    func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    keys.start(key: 8)
    check(loop.every == 0.04, "the copy keys work alone")
    flick.apply(on: true); flick.apply(on: true)
    check(loop.every == 1.0 / 30, "with the flick they share")
    held = true; spin(0.08)
    check(loop.every == 0.01, "⌘ is seen within a look, then faster")
    for _ in 0..<2 { c = true; spin(0.05); c = false; spin(0.05) }
    check(doubles == 1, "⌘C C is heard on the shared timer: \(doubles)")
    held = false; spin(0.7)
    check(loop.every == 1.0 / 30, "and back to rest")
    keys.stop()
    check(loop.every == 1.0 / 30, "the flick works alone")
    flick.stop()
    check(loop.every == nil, "both off: nothing wakes")
}

print("Flick: \(passed) checks\(failed == 0 ? " OK" : ", \(failed) FAILED")")
exit(failed == 0 ? 0 : 1)
