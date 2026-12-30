import AppKit

// ⌘C C while Dev Buddy reads a selection by pressing ⌘C itself (Clip/CopyKeys.swift, SelectionGrabber.swift). The keys, the app in
// front and the clipboard are made up: no key is pressed, and the pasteboard is one of the test's own.
struct TranslateError: Error { let message: String }   // the app's is in Translators.swift

@MainActor final class GrabRig {
    /// What the hands do, in seconds from the start: a key from … until.
    typealias Hold = ClosedRange<Double>
    let board = NSPasteboard(name: .init("local.devtools.copy-tests.\(UUID().uuidString)")), watcher: PasteboardWatcher, keys = CopyKeys()
    var command: [Hold] = [], c: [Hold] = [], shift: [Hold] = []
    var cards: [Double] = [], recorded: [String] = [], own = 0, grabbed: String?, ended: Double?
    /// The app in front: what is selected in it, and how long it takes to write a copy.
    var selected: String? = "https://example.com/selected", slow = 0.03
    private var began = 0.0, downs: [Double] = [], ownAt = -10.0, done = 0, timer: Timer?
    private lazy var grabber = SelectionGrabber(pasteboard: board, watcher: watcher, keys: keys, mayPress: { true }, press: { [unowned self] _ in ownPress() },
                                                held: { [unowned self] in NSEvent.ModifierFlags(at(command) ? [.command] : []).union(at(shift) ? [.shift] : []) })
    var now: Double { ProcessInfo.processInfo.systemUptime - began }
    func at(_ holds: [Hold]) -> Bool { let t = now; return holds.contains { $0.contains(t) } }

    /// `asks`: macOS says which keys are down.
    init(asks: Bool, before: String = "copied long ago") {
        board.clearContents(); board.setString(before, forType: .string)
        watcher = PasteboardWatcher(pasteboard: board)
        // Dev Buddy's own press shows in what macOS says of all keys, for a moment, and in their number; not in what it says of the hands.
        keys.sense = .init(mayAsk: { asks },
                           command: { [unowned self] hands in at(command) && !at(shift) || !hands && now - ownAt < 0.03 },
                           c: { [unowned self] hands, _ in at(c) || !hands && now - ownAt < 0.03 },
                           downs: { [unowned self] in   // brought up to date every half second
                               let told = (ProcessInfo.processInfo.systemUptime * 2).rounded(.down) / 2 - began
                               return UInt32(1_000 + downs.count { $0 <= told }) },
                           board: { [unowned self] in board.changeCount })
        keys.onDouble = { [unowned self] _ in cards.append(now) }
        watcher.onCopy = { [unowned self] _, text, _ in recorded.append(text ?? "") }
    }
    private func write() {
        guard let selected else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + slow) { [self] in board.clearContents(); board.setString(selected, forType: .string) }
    }
    private func ownPress() { own += 1; ownAt = now; downs.append(now); write() }

    /// Runs for `time` seconds; `reads`: when Dev Buddy reads the selection, and whether nobody asked for it.
    func run(_ time: Double = 2, reads: Double? = nil, silent: Bool = true) async {
        began = ProcessInfo.processInfo.systemUptime
        watcher.start(); keys.start(key: 8)
        // The app in front sees each press of C with ⌘.
        timer = Timer(timeInterval: 0.004, repeats: true) { [unowned self] _ in MainActor.assumeIsolated {
            while done < c.count, c[done].lowerBound <= now { done += 1; downs.append(now); write() }
        } }
        timer?.tolerance = 0; RunLoop.main.add(timer!, forMode: .common)
        if let reads {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(reads))
                grabbed = try? await grabber.grab(silent: silent); ended = now
            }
        }
        try? await Task.sleep(for: .seconds(time))
        timer?.invalidate(); keys.stop(); watcher.stop()
    }
    var text: String? { board.string(forType: .string) }
    deinit { board.releaseGlobally() }
}

@MainActor func grabTests() async {
    let link = "https://example.com/selected", old = "copied long ago"
    // The runs take real time, so they go side by side.
    await withTaskGroup(of: Void.self) { all in
        for asks in [true, false] {
            let how = asks ? "keys:" : "counts:"
            /// `cards`: how many; `ends`: what is on the clipboard then.
            @MainActor func add(_ what: String, _ set: @escaping @MainActor (GrabRig) -> Void = { _ in }, reads: Double? = 0.3, silent: Bool = true, cards: Int, ends: String, recorded: Bool? = nil,
                                also: @escaping @MainActor (GrabRig) -> Bool = { _ in true }) {
                all.addTask { @MainActor in
                    let r = GrabRig(asks: asks); set(r)
                    await r.run(3, reads: reads, silent: silent)
                    check(r.cards.count == cards && r.text == ends && r.recorded.contains(link) == (recorded ?? (ends == link)) && also(r),
                          "\(how) \(what): \(r.cards.count) card(s) at \(r.cards), \(r.text == link ? "the copy" : r.text == old ? "the old one" : "something else") on the clipboard, recorded \(r.recorded.count), own presses \(r.own), read \(r.grabbed != nil) until \(r.ended ?? -1)")
                }
            }
            // The report: a selection, then at once ⌘ held and C C.
            add("⌘C C while the read waits for ⌘", { $0.command = [0.2...1.1]; $0.c = [0.45...0.52, 0.7...0.77] }, cards: 1, ends: link) { $0.own == 0 }
            add("⌘C C just before the read", { $0.command = [0.05...0.5]; $0.c = [0.12...0.18, 0.3...0.36] }, reads: 0.55, cards: 1, ends: link) { $0.own == 0 }
            add("one press before the read, one after it began", { $0.command = [0.1...0.25, 0.4...0.6]; $0.c = [0.15...0.21, 0.48...0.54] }, reads: 0.3, cards: 1, ends: link)
            add("⌘C C right after Dev Buddy's own ⌘C", { $0.command = [0.32...0.9]; $0.c = [0.37...0.43, 0.6...0.66] }, cards: 1, ends: link)
            add("the same, the app slow to copy", { $0.slow = 0.15; $0.command = [0.32...0.9]; $0.c = [0.36...0.42, 0.62...0.68] }, cards: 1, ends: link)
            add("⌘C C while nothing comes of the own ⌘C", { r in
                r.selected = nil; r.command = [0.45...1.1]; r.c = [0.6...0.66, 0.85...0.91]
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { r.selected = link }
            }, cards: 1, ends: link)
            add("⌘C C after the read", { $0.command = [0.8...1.4]; $0.c = [0.9...0.96, 1.15...1.21] }, cards: 1, ends: link)
            // One press is one press, whatever Dev Buddy does.
            add("⌘C once while the read waits", { $0.command = [0.2...0.8]; $0.c = [0.45...0.52] }, cards: 0, ends: link)
            add("⌘C once right after the own ⌘C", { $0.command = [0.32...0.6]; $0.c = [0.38...0.44] }, cards: 0, ends: link)
            add("⌘C once after the read", { $0.command = [0.5...0.8]; $0.c = [0.6...0.66] }, cards: 0, ends: link)
            add("⌘C once just before a read somebody asked for", { $0.command = [0.05...0.25]; $0.c = [0.12...0.18] }, silent: false, cards: 0, ends: link)
            // Nobody pressed: no card, the old clipboard back, nothing recorded.
            add("the read alone", cards: 0, ends: old) { $0.own == 1 && $0.grabbed == link }
            add("⌘ held, C not pressed", { $0.command = [0.31...1] }, cards: 0, ends: old)
            // A shortcut held by the user: waiting for it is right.
            add("a shortcut still held", { $0.shift = [0...0.7] }, silent: false, cards: 0, ends: old) { $0.own == 1 && $0.grabbed == link && $0.ended ?? 0 > 0.7 }
            add("a shortcut with ⌘ still held", { $0.command = [0...0.7] }, silent: false, cards: 0, ends: old) { $0.own == 1 && $0.grabbed == link }
        }
    }
    // Two reads one after the other, the number of keys not yet up to date in between.
    var ownKeys = OwnCopy()
    func seen(_ downs: UInt32, _ board: Int, at now: Double) -> [Int] { let n = ownKeys.without(.init(command: true, downs: downs, board: board), at: now); return [Int(n.downs), n.board] }
    ownKeys.begin(downs: 10, board: 5, at: 1)
    check(seen(10, 6, at: 1.1) == [10, 5], "during a read the clipboard stands still")
    ownKeys.end(board: 7, kept: false)
    check(seen(10, 7, at: 1.2) == [10, 5], "after it too, once the old one is back")
    ownKeys.begin(downs: 10, board: 7, at: 1.3); ownKeys.end(board: 9, kept: true)
    check(seen(10, 9, at: 1.4) == [10, 6], "kept for the user: one copy, theirs")
    check(seen(13, 9, at: 1.5) == [11, 6], "two own presses among three")
    check(seen(14, 10, at: 1.6) == [12, 7], "and the next is the user's")
    ownKeys.begin(downs: 14, board: 10, at: 2); ownKeys.end(board: 10, kept: false)
    check(seen(14, 10, at: 2.7) == [12, 7] && seen(15, 11, at: 2.8) == [13, 8], "an own press that macOS never counted takes none of the user's")
}
