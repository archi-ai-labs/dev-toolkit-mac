import AppKit
import UniformTypeIdentifiers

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

/// Something dropped on the buddy.
enum BuddyDrop { case text(String), image(NSImage), file(URL) }

/// The character. Reads the pointer's position (`NSEvent.mouseLocation`: no permission, all screens) about 30 times a
/// second and redraws only when something on the face actually moved.
final class BuddyView: NSView {
    var onPoke: () -> Void = {}
    var onMenu: (NSEvent) -> Void = { _ in }
    /// Dropped here.
    var onMoved: (CGPoint) -> Void = { _ in }
    /// Being carried: where the window would be without the swing.
    var onCarry: (CGPoint) -> Void = { _ in }
    /// The pointer rubbed back and forth over its head.
    var onPet: () -> Void = {}
    /// Something was dropped on it.
    var onDrop: (BuddyDrop) -> Void = { _ in }
    /// A hat for the day, or nil.
    var day: BuddyDay? { get { art.day } set { art.day = newValue } }
    private var pets = PetSense()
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
    /// Everything is drawn in the large size's points; the layers are scaled, and drawn with just the pixels that needs.
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { rescale(); pose(); settled = nil } } }
    private func rescale() { art.rescale((window?.backingScaleFactor ?? 2) * zoom) }
    private var middle: CGPoint { CGPoint(x: BuddyArt.middle.x * zoom, y: BuddyArt.middle.y * zoom) }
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
    /// Out for a stroll, and which way: true is to the right. BuddyLife moves the window; this only walks.
    var walking: Bool? { didSet { if walking != oldValue { wake(); settled = nil; if walking == nil { stepped = (0, 0); pose() } } } }
    /// The bob and lean of this moment of the walk, in canvas units and degrees.
    private var stepped = (bob: 0.0, lean: 0.0)
    /// Pull-ups, then a glass of water: when it started (uptime).
    private var workoutAt: Double?
    var exercising: Bool { workoutAt != nil }
    /// Shows you a short break: a few pull-ups and a drink. Not with Reduce Motion: the words say it then.
    @discardableResult func workout() -> Bool {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !busy else { return false }
        workoutAt = ProcessInfo.processInfo.systemUptime; wake(); settled = nil
        return true
    }

    // MARK: Rough handling (BuddyAntics): thrown, dizzy, sulking, won back with a biscuit

    private var antics = Antics()
    private var flight: Flight?, tossed = Toss.none, sense = ThrowSense()
    /// In the air, dizzy, sulking or eating: no strolls, no workout.
    var busy: Bool { antics.busy || flight != nil }
    private var poppedAt = -10.0, sparkledAt = -10.0, petTimes: [Double] = []

    /// Pops up a small picture by the head. Not while you focus; in quiet mode not at all.
    private func pop(_ e: Emote) {
        guard !focused, !quiet else { return }
        poppedAt = ProcessInfo.processInfo.systemUptime
        art.show(emote: e, still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// What the face just turned to, and the emote that goes with it. Events that pop their own come first.
    private func popFor(_ shown: Mood, after old: Mood, _ now: Double) {
        guard !antics.busy, now - poppedAt > 0.6 else { return }
        switch shown {
        case .happy where now - sparkledAt > 6: sparkledAt = now; pop(.sparkle)
        case .worried: pop(.sweat)
        case .annoyed: pop(.anger)
        case .walking: pop(.note)
        case .talking where [.thinking, .reading, .scratching, .itching].contains(old): pop(.bulb)
        default: break
        }
    }

    /// A new phase of the rough-handling story, and what it shows.
    private func entered(_ phase: Antics.Phase) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        settled = nil; wake()
        switch phase {
        case .dizzy: pop(.swirl)
        case .hurt: pop(.tear)
        case .sulking(fed: 0):
            pop(.huff)   // hmph! then the cloud
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
                guard let self, self.antics.phase == .sulking(fed: 0) else { return }
                self.pop(.storm)
            }
        case .sulking: pop(.cookie(bites: 0))   // a biscuit held out: it looks round
        case .eating: if !focused, !quiet { poppedAt = ProcessInfo.processInfo.systemUptime; art.munch(Antics.eatFor, still: still) }
        case .calm:
            art.fadeEmote()
            if drawn == .eating { react(.happy, for: 2.2); pop(.heart) }   // friends again
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(art.root)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L("Buddy", "Bạn nhỏ"))
        registerForDraggedTypes([.fileURL, .string, .tiff, .png])
    }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidChangeBackingProperties() { if window != nil { rescale() } }

    // MARK: Ticking

    var ticking: Bool { timer != nil }
    func setTicking(_ on: Bool) {
        if !on {
            timer?.invalidate(); timer = nil
            // Put away mid-air: it lands where it is.
            if let f = flight { flight = nil; window?.setFrameOrigin(f.at); onMoved(f.at) }
            return
        }
        guard timer == nil else { return }
        last = ProcessInfo.processInfo.systemUptime
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.006
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func wake() { movedAt = ProcessInfo.processInfo.systemUptime }

    /// Quiet mode (BuddyEnergy): drowsy when it stands about, no bounce, asleep sooner.
    var quiet = false { didSet { guard quiet != oldValue else { return }; settled = nil; art.calm = quiet } }
    /// Focusing with you: it keeps its nose in a book, eyes along the lines, instead of dozing off.
    var focused = false { didSet { if focused != oldValue { settled = nil } } }

    private func tick() {
        guard let window else { return }
        let now = ProcessInfo.processInfo.systemUptime, dt = min(now - last, 0.1)
        // Reading, scratching and talking go on for a while: once under way, half the frames are enough.
        if Beat.acts.contains(drawn), now - drawnSince > 0.4, now - last < 0.06 { return }
        last = now
        if var f = flight {
            f.step(dt); flight = f
            window.setFrameOrigin(f.at); onCarry(f.at)
            if f.done {
                flight = nil; onMoved(f.at); wake()
                if tossed == .wild || f.hardest >= Toss.wildHit { antics.landed(.wild, now: now); entered(antics.phase) }
                else { react(.annoyed, for: 2.2); pop(.grawlix) }
            }
        }
        if antics.update(now: now) { entered(antics.phase) }
        if home != nil { sway(now, dt) }
        let at = pointer()
        let origin = window.frame.origin
        if at != cursor {
            cursor = at; movedAt = now
            // Over the top half of the window, not while carried.
            let head = CGRect(x: origin.x, y: origin.y + self.middle.y, width: window.frame.width, height: window.frame.height - self.middle.y)
            if !held, pets.move(x: at.x, t: now, overHead: head.contains(at)) {
                if !antics.busy {
                    petTimes = petTimes.filter { now - $0 < 8 } + [now]
                    pop(petTimes.count >= 3 ? .blush : .heart)   // stroked again and again: it goes all shy
                }
                onPet()
            }
        }
        let middle = CGPoint(x: origin.x + self.middle.x, y: origin.y + self.middle.y)
        if let f = flash, now >= f.until { flash = nil }
        var routine: Mood?
        if let w = workoutAt {
            routine = Workout.mood(at: now - w)
            if routine == nil { workoutAt = nil; flash = (.happy, now + 2) }   // done: pleased with itself
        }
        // A question asked meanwhile comes first: the routine goes on in the background and may be over when it is answered.
        let chatting = mood.map { [.thinking, .working, .asking, .talking, .reading, .scratching, .itching].contains($0) } == true
        // Thrown, dizzy or sulking: that shows over everything but the chat (a question still gets its answer).
        var shown = held || flight != nil ? .carried : walking != nil ? .walking : chatting ? mood! : antics.mood ?? routine ?? flash?.mood ?? mood ?? (focused ? .reading : nil) ?? IdleMood.pick(distance: hypot(at.x - middle.x, at.y - middle.y), stillFor: now - movedAt, quiet: quiet)

        if shown == .thinking { shown = ThinkingScene.pick(after: now - moodAt, turn: max(0, questions)) }
        if shown != drawn { drawnSince = now; popFor(shown, after: drawn, now) }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion   // no blinking, no gliding between moods
        let blink = shown == .sleepy || calm ? 0 : blinker.amount(now: now)
        let acting = now - drawnSince, step = calm ? 0 : Beat.at(shown, acting)
        if let right = walking {
            // The bob and the lean follow the clock, not the steps of the drawing, so the body glides.
            let s = calm ? 0 : sin(acting * 2 * .pi * Walking.cadence)
            let next = (Walking.bob(s, legs: look.character.legs), Walking.lean(toRight: right, s))
            if next != stepped { stepped = next; pose() }
        }
        // Nothing moved and the face has settled: most ticks end here.
        let scene = (at, origin, shown, shown == .reading && !calm ? (acting * Beat.glances).rounded(.down) : 0)
        art.stir(!calm && !quiet && ![.sleepy, .carried, .walking, .pullUp, .drinking].contains(shown))
        if let s = settled, s == scene, blink == face.blink, step == beat { return }
        var want = quiet && shown == .bored ? IdleMood.drowsy(look.character.face(shown)) : look.character.face(shown)
        if shown == .sulking { want.away = antics.away }   // each biscuit turns it a little further round
        let params = face.params.eased(to: want, calm ? 1 : Gaze.share(dt: dt, time: 0.11))
        let k = Gaze.share(dt: dt, time: 0.07)
        let gaze = look.character.eyes.map(BuddyArt.place).enumerated().map { i, eye in
            let target = switch shown {
            case .thinking: CGVector(dx: 4, dy: 7)   // looks up while it thinks
            case .scratching: CGVector(dx: -4, dy: 6)
            case .reading: calm ? CGVector(dx: 0, dy: -6) : Beat.line(acting)
            case .walking: CGVector(dx: walking == true ? 6 : -6, dy: -1)   // where it is going
            case .pullUp: CGVector(dx: 0, dy: 7)                               // up at the bar
            case .drinking: CGVector(dx: 3, dy: 1)
            default: Gaze.offset(eye: CGPoint(x: origin.x + eye.x * zoom, y: origin.y + eye.y * zoom), cursor: at, reach: BuddyArt.reach)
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
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, s = still ? 0 : stretched, m = BuddyArt.middle
        turned = swing.angle
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let turn = CATransform3DTranslate(CATransform3DRotate(CATransform3DMakeTranslation(m.x, m.y, 0), still ? 0 : swing.angle, 0, 0, 1), -m.x, -m.y, 0)
        // A step: leans around its feet into the way it goes, and comes off the ground between steps.
        let feet = CGPoint(x: m.x, y: 14), lean = still ? 0 : stepped.lean * .pi / 180, up = still ? 0 : CGFloat(stepped.bob) * BuddyArt.zoom
        let step = CATransform3DTranslate(CATransform3DTranslate(CATransform3DRotate(CATransform3DMakeTranslation(feet.x, feet.y, 0), lean, 0, 0, 1), -feet.x, -feet.y, 0), 0, up, 0)
        art.root.transform = CATransform3DConcat(CATransform3DConcat(CATransform3DConcat(Self.tall(s), step), turn), CATransform3DMakeScale(zoom, zoom, 1))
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
        grip = CGVector(dx: max(-24 * zoom, min(24 * zoom, p.x - origin.x - middle.x)), dy: max(38 * zoom, p.y - origin.y - middle.y))
    }

    /// Shows a mood for a moment, then goes back to what it was doing.
    func react(_ m: Mood, for seconds: Double) { flash = (m, ProcessInfo.processInfo.systemUptime + seconds); wake() }

    // MARK: Mouse: click to talk, drag to move, right-click for the menu

    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        return art.covers(CGPoint(x: p.x / zoom, y: p.y / zoom)) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let from = NSEvent.mouseLocation, origin = home ?? window.frame.origin
        var moved = false, releasedAt = event.timestamp
        sense.reset(); sense.add(from, at: event.timestamp)
        // Caught in the air: it stops flying and is held.
        if let f = flight { flight = nil; window.setFrameOrigin(f.at); onMoved(f.at) }
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let p = NSEvent.mouseLocation
            sense.add(p, at: e.timestamp); releasedAt = e.timestamp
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
            // Let go while moving fast: thrown. It flies on, bounces off the edges and lands (see tick).
            let v = sense.velocity(at: releasedAt), toss = Toss.of(speed: hypot(v.dx, v.dy))
            if toss != .none, !quiet, !focused, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let area = window.screen?.visibleFrame {
                land()
                tossed = toss
                flight = Flight(at: window.frame.origin, v: v, size: window.frame.size, area: area)
                return
            }
            if turns >= 5 { react(.annoyed, for: 2) }   // shaken about
            if let home { onMoved(home) }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        // Dizzy or sulking, a click is for it, not for the chat: each one while it sulks holds out a bite of biscuit.
        let before = antics.phase
        if antics.click(now: now) { if antics.phase != before { entered(antics.phase) }; return }
        pokes = pokes.filter { now - $0 < 3 } + [now]
        if drawn == .sleepy || (2...3).contains(pokes.count) { pop(.exclaim) } else if pokes.count >= 4 { pop(.steam) }
        react(pokes.count >= 4 ? .annoyed : .surprised, for: pokes.count >= 4 ? 2 : 0.5)
        onPoke()
    }
    override func rightMouseDown(with event: NSEvent) { onMenu(event) }

    // MARK: Dropped on it

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { react(.curious, for: 1.5); pop(.question); return .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if let u = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first {
            let isImage = (try? u.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .image) ?? false
            if isImage, let img = NSImage(contentsOf: u) { onDrop(.image(img)) } else { onDrop(.file(u)) }
            return true
        }
        if let s = pb.string(forType: .string), !s.isEmpty { onDrop(.text(s)); return true }
        if let img = NSImage(pasteboard: pb) { onDrop(.image(img)); return true }
        return false
    }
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
    /// Another size in the same spot: the feet stay where they are, and all of it stays on the screen.
    static func resized(_ b: CGRect, to s: CGSize, area: CGRect) -> CGPoint {
        CGPoint(x: min(max(b.midX - s.width / 2, area.minX), max(area.minX, area.maxX - s.width)), y: min(max(b.minY, area.minY), max(area.minY, area.maxY - s.height)))
    }
}
