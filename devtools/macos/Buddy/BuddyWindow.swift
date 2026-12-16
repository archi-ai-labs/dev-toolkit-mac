import AppKit

/// The floating window. Never becomes the active app, joins every Space, and stays out of all screen captures.
final class BuddyPanel: NSPanel {
    init() {
        super.init(contentRect: CGRect(origin: .zero, size: BuddyArt.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        canHide = false   // picking a clip hides the app; this window stays
        isReleasedWhenClosed = false
        sharingType = .none
        becomesKeyOnlyIfNeeded = true
    }
    override var canBecomeKey: Bool { false }
}

/// The character. Reads the pointer's position (`NSEvent.mouseLocation`: no permission, all screens) about 30 times a
/// second and redraws only when something on the face actually moved.
final class BuddyView: NSView {
    var onPoke: () -> Void = {}
    var onMenu: (NSEvent) -> Void = { _ in }
    /// Dropped here.
    var onMoved: (CGPoint) -> Void = { _ in }
    /// Being carried: where the window would be without the swing.
    var onCarry: (CGPoint) -> Void = { _ in }
    /// Set by the controller. nil: the buddy follows the pointer and gets bored or sleepy by itself.
    var mood: Mood? {
        didSet {
            guard mood != oldValue else { return }
            wake()
            let now = movedAt
            // A short answer arrives in a blink: let the buddy finish its sentence.
            if oldValue == .talking, mood == nil, now - moodAt < 1.6 { flash = (.talking, moodAt + 1.6) }
            if mood == .thinking { questions += 1 }
            if mood != nil { moodAt = now }
        }
    }
    private var moodAt = 0.0, questions = -1
    private(set) var redraws = 0   // the CPU probe reads it
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }   // the CPU probe feeds a still or a circling one

    private let art = BuddyArt.Layers()
    var look: BuddyLook { get { art.look } set { art.look = newValue; settled = nil } }
    private var face = (params: FaceParams(), gaze: [CGVector.zero, .zero], blink: 0.0)
    private var drawn = Mood.bored
    private var timer: Timer?
    private var last = 0.0
    private var blinker = Blinker(now: ProcessInfo.processInfo.systemUptime)
    private var cursor = CGPoint.zero, movedAt = ProcessInfo.processInfo.systemUptime
    private var flash: (mood: Mood, until: Double)?
    private var pokes: [Double] = []
    private var settled: (CGPoint, CGPoint, Mood, Double)?, beat = 0.0, drawnSince = 0.0, stretched = 0.0
    /// From the moment it is picked up until it hangs still again: where the window belongs, swing aside.
    private(set) var home: CGPoint?
    private var held = false, grip = CGVector.zero, swing = Swing(), handAt = CGPoint.zero, hand = 0.0, turned = 0.0, turns = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(art.root)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L("Buddy", "Bạn nhỏ"))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeBackingProperties() { if let s = window?.backingScaleFactor { art.rescale(s) } }

    // MARK: Ticking

    var ticking: Bool { timer != nil }
    func setTicking(_ on: Bool) {
        if !on { timer?.invalidate(); timer = nil; return }
        guard timer == nil else { return }
        last = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.006
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func wake() { movedAt = ProcessInfo.processInfo.systemUptime }

    private func tick() {
        guard let window else { return }
        let now = ProcessInfo.processInfo.systemUptime, dt = min(now - last, 0.1)
        // Reading, scratching and talking go on for a while: once under way, half the frames are enough.
        if Beat.acts.contains(drawn), now - drawnSince > 0.4, now - last < 0.06 { return }
        last = now
        if home != nil { sway(now, dt) }
        let at = pointer()
        if at != cursor { cursor = at; movedAt = now }
        let origin = window.frame.origin
        let middle = CGPoint(x: origin.x + BuddyArt.middle.x, y: origin.y + BuddyArt.middle.y)
        if let f = flash, now >= f.until { flash = nil }
        var shown = held ? .carried : flash?.mood ?? mood ?? IdleMood.pick(distance: hypot(at.x - middle.x, at.y - middle.y), stillFor: now - movedAt)

        if shown == .thinking { shown = ThinkingScene.pick(after: now - moodAt, turn: max(0, questions)) }
        if shown != drawn { drawnSince = now }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion   // no blinking, no gliding between moods
        let blink = shown == .sleepy || calm ? 0 : blinker.amount(now: now)
        let acting = now - drawnSince, step = calm ? 0 : Beat.at(shown, acting)
        // Nothing moved and the face has settled: most ticks end here.
        let scene = (at, origin, shown, shown == .reading && !calm ? (acting * Beat.glances).rounded(.down) : 0)
        art.stir(!calm && shown != .sleepy && shown != .carried)
        if let s = settled, s == scene, blink == face.blink, step == beat { return }
        let params = face.params.eased(to: look.character.face(shown), calm ? 1 : Gaze.share(dt: dt, time: 0.11))
        let k = Gaze.share(dt: dt, time: 0.07)
        let gaze = look.character.eyes.map(BuddyArt.place).enumerated().map { i, eye in
            let target = switch shown {
            case .thinking: CGVector(dx: 4, dy: 7)   // looks up while it thinks
            case .scratching: CGVector(dx: -4, dy: 6)
            case .reading: calm ? CGVector(dx: 0, dy: -6) : Beat.line(acting)
            default: Gaze.offset(eye: CGPoint(x: origin.x + eye.x, y: origin.y + eye.y), cursor: at, reach: BuddyArt.reach)
            }
            return Gaze.eased(face.gaze[i], to: target, k)
        }
        guard params != face.params || shown != drawn || gaze != face.gaze || blink != face.blink || step != beat else { settled = scene; return }
        settled = nil
        let alive = params.alive(shown, step)
        if alive.stretch != stretched { stretched = alive.stretch; pose() }
        face = (params, gaze, blink)
        drawn = shown; beat = step
        art.show(shown, alive, gaze: gaze, blink: blink, beat: step)
        redraws += 1
    }

    static func tall(_ s: Double) -> CATransform3D { CATransform3DTranslate(CATransform3DMakeScale(1 - s * 0.5, 1 + s, 1), BuddyArt.size.width * s * 0.25, 0, 0) }

    /// Stretched by a mood, then turned around its middle by the swing.
    private func pose() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let s = stretched, m = BuddyArt.middle
        turned = swing.angle
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let turn = CATransform3DTranslate(CATransform3DRotate(CATransform3DMakeTranslation(m.x, m.y, 0), swing.angle, 0, 0, 1), -m.x, -m.y, 0)
        art.root.transform = CATransform3DConcat(Self.tall(s), turn)
        CATransaction.commit()
    }

    private func sway(_ now: Double, _ dt: Double) {
        guard let home, let window else { return }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { swing = Swing() }
        else if dt > 0 {
            let was = hand
            hand += ((held ? (home.x - handAt.x) / dt : 0) - hand) * Gaze.share(dt: dt, time: 0.05)
            if abs(hand) < 1 { hand = 0 }
            if was * hand < 0, abs(hand) > 60 { turns += 1 }
            handAt = home
            swing.step(hand: hand, wriggle: held ? 0.06 * sin(now * 9) : 0, dt: dt)
        }
        let by = swing.shift(grip: grip)
        window.setFrameOrigin(CGPoint(x: home.x + by.dx, y: home.y + by.dy))
        if swing.angle != turned { pose() }
        if !held, swing.still { window.setFrameOrigin(home); self.home = nil }
    }

    /// Hangs still at once: the window is about to be placed by somebody else.
    func land() { swing = Swing(); hand = 0; home = nil; pose() }

    private func pickUp(at p: CGPoint, from origin: CGPoint) {
        held = true; turns = 0; home = origin; handAt = origin; hand = 0
        // Always from above its middle: it hangs, however it was grabbed.
        grip = CGVector(dx: max(-24, min(24, p.x - origin.x - BuddyArt.middle.x)), dy: max(38, p.y - origin.y - BuddyArt.middle.y))
    }

    /// Shows a mood for a moment, then goes back to what it was doing.
    func react(_ m: Mood, for seconds: Double) { flash = (m, ProcessInfo.processInfo.systemUptime + seconds); wake() }

    // MARK: Mouse: click to talk, drag to move, right-click for the menu

    override func hitTest(_ point: NSPoint) -> NSView? { art.covers(convert(point, from: superview)) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let from = NSEvent.mouseLocation, origin = home ?? window.frame.origin
        var moved = false
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let p = NSEvent.mouseLocation
            if !moved, hypot(p.x - from.x, p.y - from.y) > 4 { moved = true; land(); pickUp(at: from, from: origin) }
            if moved {
                let to = CGPoint(x: origin.x + p.x - from.x, y: origin.y + p.y - from.y), by = swing.shift(grip: grip)
                home = to
                window.setFrameOrigin(CGPoint(x: to.x + by.dx, y: to.y + by.dy)); onCarry(to)
                if ProcessInfo.processInfo.systemUptime - last > 1.0 / 70 { tick() }
            }
            if e.type == .leftMouseUp { break }
        }
        if moved {
            held = false; wake()
            if turns >= 5 { react(.annoyed, for: 2) }   // shaken about
            if let home { onMoved(home) }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        pokes = pokes.filter { now - $0 < 3 } + [now]
        react(pokes.count >= 4 ? .annoyed : .surprised, for: pokes.count >= 4 ? 2 : 0.5)
        onPoke()
    }
    override func rightMouseDown(with event: NSEvent) { onMenu(event) }
    override func accessibilityPerformPress() -> Bool { onPoke(); return true }
}

/// The character's home on screen: remembers the spot, and comes back when a display goes away.
enum BuddyPlace {
    static let key = "buddy.origin"
    static func restored(_ saved: [Double]?, screens: [CGRect], size: CGSize) -> CGPoint {
        if let s = saved, s.count == 2 {
            let body = CGRect(origin: CGPoint(x: s[0], y: s[1]), size: size)
            if screens.contains(where: { $0.contains(CGPoint(x: body.midX, y: body.midY)) }) { return body.origin }
        }
        guard let main = screens.first else { return .zero }
        return CGPoint(x: main.maxX - size.width - 24, y: main.minY + 12)
    }
}
