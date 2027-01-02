import AppKit
import UniformTypeIdentifiers

/// The floating window. Never becomes the active app and joins every Space.
final class BuddyPanel: NSPanel, StepsBack {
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
        becomesKeyOnlyIfNeeded = true
    }
    override var canBecomeKey: Bool { false }
    var steps: Bool { true }
    func reallyOrderFront() { super.orderFrontRegardless() }
    override func orderFrontRegardless() { if !StepBack.shared.holds(self) { super.orderFrontRegardless() } }
    override func orderOut(_ sender: Any?) { StepBack.shared.forget(self); super.orderOut(sender) }
    override func close() { StepBack.shared.forget(self); super.close() }
}

/// Something dropped on the buddy.
/// A picture keeps the file it came from, if any, so it can be sent on.
enum BuddyDrop { case text(String), image(NSImage, URL?), file(URL) }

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
            if mood != nil { endScene() }
            wake()
            let now = movedAt
            // A short answer arrives in a blink: let the buddy finish its sentence.
            if oldValue == .talking, mood == nil, now - moodAt < 1.6 { flash = (.talking, moodAt + 1.6) }
            if mood == .thinking { questions += 1; touch() }
            if mood != nil { moodAt = now }
        }
    }
    private var moodAt = 0.0, questions = -1
    private(set) var redraws = 0   // the CPU probe reads it
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }   // the CPU probe feeds a still or a circling one

    private let art = BuddyArt.Layers()
    var look: BuddyLook { get { art.look } set { if newValue != art.look { endScene() }; art.look = newValue; settled = nil } }
    /// Everything is drawn in the large size's points; the layers are scaled, and drawn with just the pixels that needs.
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { endScene(); rescale(); pose(); settled = nil } } }
    private func rescale() { art.rescale((window?.backingScaleFactor ?? 2) * zoom) }
    private var middle: CGPoint { CGPoint(x: BuddyArt.middle.x * zoom, y: BuddyArt.middle.y * zoom) }
    private var face = (params: FaceParams(), gaze: [CGVector.zero, .zero], blink: 0.0)
    private var drawn = Mood.bored
    private var timer: Timer?, changedAt = 0.0
    private(set) var pace = Pace.full
    private var looked: [CGVector] = []   // where the eyes were last drawn
    private var last = 0.0
    private var blinker = Blinker(now: ProcessInfo.processInfo.systemUptime)
    private var cursor = CGPoint.zero, movedAt = ProcessInfo.processInfo.systemUptime
    private var flash: (mood: Mood, until: Double)?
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
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, !busy, !ledge else { return false }
        workoutAt = ProcessInfo.processInfo.systemUptime; wake(); settled = nil
        return true
    }

    // MARK: A holiday scene (BuddyHoliday)

    private var stage: HolidayStage?
    /// A scene began or ended. BuddyLife watches the moment, and the strip of numbers makes room.
    var onScene: (Bool) -> Void = { _ in }
    /// The pointer rests on it: which side a scene would play on, or nil when none may; and then, play it.
    var maySurprise: () -> CGFloat? = { nil }
    var surprise: () -> Void = {}
    private var visit = HolidayVisit()
    /// A scene is about to begin: it looks curious, toward where the scene will be.
    private var peeking: CGFloat? { didSet { if peeking != oldValue { settled = nil } } }
    /// The pointer is on its figure, with no button down.
    private func pointed(_ at: CGPoint, _ f: CGRect) -> Bool {
        NSEvent.pressedMouseButtons == 0 && art.covers(CGPoint(x: (at.x - f.minX - tuck) / zoom, y: (at.y - f.minY) / zoom))
    }
    var staging: Bool { stage != nil }
    /// Nothing else going on: awake, on its feet, at its place. `asked`: you pressed the button, so asleep or following the
    /// Mac's mood does not matter.
    func canPlay(asked: Bool) -> Bool {
        guard ticking, window?.screen != nil, stage == nil, !busy, !exercising, !ledge, walking == nil, home == nil else { return false }
        return asked || (!quiet && !focused && mood == nil && ![.sleepy, .lonely].contains(drawn))
    }
    func play(_ scene: HolidayScene, gift: Int, avoid: CGRect?, room: HolidayRoom? = nil, asked: Bool) -> Bool {
        guard canPlay(asked: asked), let window else { return false }
        art.fadeEmote(); wake(); settled = nil; flash = nil
        stage = HolidayStage(scene, over: window, look: look, zoom: zoom, gift: gift, avoid: avoid, room: room,
                             still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, now: ProcessInfo.processInfo.systemUptime)
        onScene(true)
        return true
    }
    /// The scene is over, or something else comes first: everything on the stage is gone at once.
    func endScene() {
        guard let s = stage else { return }
        stage = nil; s.close(); settled = nil
        onScene(false)
    }

    // MARK: Antics (BuddyAntics): thrown, dizzy, sulking, won back with a biscuit; tickled; poked asleep; hiding

    private var antics = Antics()
    private var flight: Flight?, tossed = Toss.none, sense = ThrowSense()
    /// Asleep, the pointer has to keep moving a while to wake it.
    private var stir = Stir()
    /// Running to the side of the screen to hide, or back; where it came from; which side it hides on.
    private var dash: Dash?, hideFrom: CGPoint?, hideRight = true
    /// How far the figure has slid past the side of the window while it hides (window points; minus is left).
    private var tuck: CGFloat = 0
    /// In the air, dizzy, sulking, eating, giggling, hiding…: no strolls, no workout.
    var busy: Bool { antics.busy || stage != nil || flight != nil || dash != nil }
    private var poppedAt = -10.0, sparkledAt = -10.0
    /// The pointer going round it.
    private var circling = Circling()
    /// Hanging from the top of the screen, put there by hand.
    private(set) var ledge = false
    /// Put down by hand: the edges are looked at once the swing has settled.
    private var putDown = false
    /// In your hand: when the hand last moved, and whether it has dozed off.
    private var handMovedAt = 0.0, dozing = false
    /// When somebody last clicked, stroked, carried, fed or talked to it. BuddyLife says whether it may mope at all.
    private var touchedAt = ProcessInfo.processInfo.systemUptime
    var mopes = true

    /// Somebody did something with it: left alone a long time, it is glad of it.
    private func touch() {
        if drawn == .lonely { react(.happy, for: 2.5); pop(.heart) }
        touchedAt = ProcessInfo.processInfo.systemUptime
    }

    /// After midnight while you still work: a yawn, then a coffee. Not when it is busy, talking, asleep or kept quiet.
    var canYawn: Bool { !busy && !quiet && !focused && mood == nil && drawn != .sleepy && home == nil }
    func lateNight() {
        guard canYawn else { return }
        let now = ProcessInfo.processInfo.systemUptime, b = antics.phase
        antics.lateNight(now: now)
        if antics.phase != b { entered(antics.phase, from: b) }
    }

    /// Picked up: lying in the sun, a yawn, a coffee, a full belly or a dizzy spell is over.
    private func getUp() {
        guard [.basking, .yawning, .coffee, .woozy, .full].contains(antics.phase) else { return }
        antics.end(now: ProcessInfo.processInfo.systemUptime); art.fadeEmote()
    }

    /// Settled after being put down by hand: at the top of the screen it grabs the edge; on the floor it lies in the sun.
    private func settle(_ at: CGPoint) {
        guard putDown, let window, let area = window.screen?.visibleFrame else { return }
        putDown = false
        let frame = CGRect(origin: at, size: window.frame.size)
        if Edge.top(frame, area: area) {
            let bar = BuddyArt.place(CGPoint(x: 0, y: look.character.barY)).y * zoom
            let to = Edge.hang(frame, area: area, bar: bar)
            ledge = true; window.setFrameOrigin(to); onMoved(to); settled = nil
        } else if Edge.bottom(frame, area: area), !quiet, !focused {
            let now = ProcessInfo.processInfo.systemUptime, b = antics.phase
            antics.putDown(now: now)
            if antics.phase != b { entered(antics.phase, from: b) }
        }
    }

    /// Pops up a small picture by the head. Not while you focus; in quiet mode not at all.
    private func pop(_ e: Emote) {
        if angryAt != nil, [.anger, .grawlix, .steam].contains(e) { return }   // it is shouting there already
        guard !focused, !quiet else { return }
        poppedAt = ProcessInfo.processInfo.systemUptime
        art.show(emote: e, still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// What the face just turned to, and the emote that goes with it. Events that pop their own come first.
    private func popFor(_ shown: Mood, after old: Mood, _ now: Double) {
        guard !antics.busy, stage == nil, now - poppedAt > 0.6 else { return }
        switch shown {
        case .happy where now - sparkledAt > 6: sparkledAt = now; pop(.sparkle)
        case .worried: pop(.sweat)
        case .annoyed: pop(.anger)
        case .walking: pop(.note)
        case .talking where [.thinking, .reading, .scratching, .itching].contains(old): pop(.bulb)
        case .lonely: pop(.dots)
        default: break
        }
    }

    /// A new phase of the antics, and what it shows. `old`: the phase it comes from.
    private func entered(_ phase: Antics.Phase, from old: Antics.Phase) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        settled = nil
        // A jump in its sleep, or the pillow, leaves it asleep.
        let nap: [Antics.Phase] = [.startled, .pillow]
        if !nap.contains(phase), !nap.contains(old) { wake() }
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
        case .giggling: pop(.giggle)
        case .sneezing:
            art.fadeEmote()
            DispatchQueue.main.asyncAfter(deadline: .now() + Sneeze.ah) { [weak self] in
                guard let self, self.antics.phase == .sneezing else { return }
                self.pop(.sneeze)   // achoo
            }
        case .startled: break   // its emote comes with the click
        case .pillow: pop(.pillow)
        case .fleeing, .hiding: break
        case .woozy: pop(.swirl)
        case .basking: pop(.sun)
        case .yawning: art.fadeEmote()
        case .coffee: pop(.coffee)
        case .full:
            DispatchQueue.main.asyncAfter(deadline: .now() + Antics.burpAt) { [weak self] in
                guard let self, self.antics.phase == .full else { return }
                self.pop(.burp)
            }
        case .returning:
            guard let window, let from = hideFrom else { antics.end(now: ProcessInfo.processInfo.systemUptime); return entered(.calm, from: phase) }
            dash = Dash(from: window.frame.origin, to: from, speed: Hide.walk); walking = from.x >= window.frame.origin.x
        case .calm:
            art.fadeEmote()
            if old == .eating { react(.happy, for: 2.2); pop(.heart) }   // friends again
            if old == .returning || old == .fleeing || { if case .hiding = old { true } else { false } }() {
                dash = nil; walking = nil
                if let h = hideFrom, let window { window.setFrameOrigin(h); onMoved(h) }
                hideFrom = nil
                if old == .returning { react(.happy, for: 2); pop(.heart) }   // back, and glad to see you
            }
        }
    }

    /// Eight pokes in a row: it runs to the nearer side of the screen and hides there.
    private func hide() {
        guard let window, let area = window.screen?.visibleFrame else { return antics.end(now: ProcessInfo.processInfo.systemUptime) }
        onCarry(window.frame.origin)   // any stroll or perch stops
        land()
        let from = window.frame.origin, to = Hide.spot(window.frame, area: area)
        hideFrom = from; hideRight = to.right; ledge = false
        dash = Dash(from: from, to: to.at, speed: Hide.run); walking = to.right
        pop(.sweat)
        settled = nil; wake()
    }

    /// Stops hiding at once: picked up (it stays in the hand), or put away (`back`: back at its place).
    private func stopHiding(back: Bool) {
        guard antics.away || dash != nil || hideFrom != nil else { return }
        dash = nil; walking = nil; tuck = 0; pose()
        if back, let h = hideFrom { window?.setFrameOrigin(h); onMoved(h) }
        hideFrom = nil
        antics.end(now: ProcessInfo.processInfo.systemUptime)
        art.fadeEmote()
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
            endScene(); strikeAt = nil; angryAt = nil; strike?.close(); strike = nil
            // Put away mid-air: it lands where it is. Hiding: back at its place.
            if let f = flight { flight = nil; window?.setFrameOrigin(f.at); onMoved(f.at) }
            stopHiding(back: true)
            return
        }
        guard timer == nil else { return }
        last = ProcessInfo.processInfo.systemUptime; changedAt = last
        run(Pace.full)
    }

    private func run(_ every: Double) {
        timer?.invalidate(); pace = every
        let t = Timer(timeInterval: every, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = every / 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Every look ends here: `changed` when something on it moved. Slows down once it stands still, and speeds up again at once.
    private func paced(_ now: Double, changed: Bool, followed: Bool) {
        if changed { changedAt = now }
        guard timer != nil else { return }
        let moving = held || flight != nil || dash != nil || home != nil || walking != nil || stage != nil || peeking != nil || antics.busy || angryAt != nil || strike != nil
        let next = Pace.next(drawn, stillFor: now - changedAt, moving: moving, ease: Ease.now,
                             acting: look.character == .archi ? Beat.act(beat).map { Beat.idleRates[$0.0] } : nil, followed: followed)
        if next != pace { run(next) }
    }

    private func wake() {
        movedAt = ProcessInfo.processInfo.systemUptime
        if timer != nil, pace != Pace.full { changedAt = movedAt; run(Pace.full) }
    }
    /// How much was drawn at the last look (Ease): a change is eased into like any other look of the face.
    private var eased = Ease.full, rested = false

    /// Quiet mode (BuddyEnergy): drowsy when it stands about, no bounce, asleep sooner.
    var quiet = false { didSet { guard quiet != oldValue else { return }; settled = nil; art.calm = quiet; if quiet { endScene() } } }
    /// Focusing with you: it keeps its nose in a book, eyes along the lines, instead of dozing off.
    var focused = false { didSet { if focused != oldValue { settled = nil; if focused { endScene() } } } }

    private func tick() {
        guard let window else { return }
        let now = ProcessInfo.processInfo.systemUptime, dt = min(now - last, 0.1)
        // Reading, scratching and talking go on for a while: once under way, half the frames are enough.
        if Beat.acts.contains(drawn), now - drawnSince > 0.4, now - last < 0.06 { return }
        last = now
        if eased != Ease.now { eased = Ease.now; settled = nil }
        strike(now)
        if var f = flight {
            f.step(dt); flight = f
            window.setFrameOrigin(f.at); onCarry(f.at)
            if f.done {
                flight = nil; onMoved(f.at); wake()
                if tossed == .wild || f.hardest >= Toss.wildHit { antics.landed(.wild, now: now); entered(antics.phase, from: .calm) }
                else { anger(for: 2.2); pop(.grawlix) }
            }
        }
        if var d = dash {
            d.step(dt); dash = d
            window.setFrameOrigin(d.at)
            if d.done {
                dash = nil; walking = nil
                let before = antics.phase
                antics.arrived(now: now)
                if antics.phase != before { entered(antics.phase, from: before) }
            }
        }
        if case .hiding = antics.phase {
            let p = pointer(), f = window.frame
            antics.pointer(near: hypot(p.x - f.midX, p.y - f.midY) < Antics.near, now: now)
        }
        let before = antics.phase
        if antics.update(now: now) { entered(antics.phase, from: before) }
        // Slides past the side of the screen while it hides: a peek, or only a sliver when it ducks.
        var goal: CGFloat = 0
        if case .hiding(let ducked) = antics.phase { goal = (hideRight ? 1 : -1) * window.frame.width * Hide.tuck(ducked: ducked) }
        if goal != tuck {
            tuck = abs(goal - tuck) < 0.5 ? goal : tuck + (goal - tuck) * Gaze.share(dt: dt, time: abs(goal) > abs(tuck) ? 0.06 : 0.12)
            pose(); settled = nil
        }
        if home != nil { sway(now, dt) }
        let at = pointer()
        let origin = window.frame.origin
        // Moved off the edge by something else (a perch): no longer hanging.
        if ledge, let area = window.screen?.visibleFrame, !Edge.top(window.frame, area: area) { ledge = false; settled = nil }
        // Held still in your hand a while: it nods off.
        let doze = held && now - handMovedAt > 5
        if doze != dozing { dozing = doze; settled = nil; if doze { pop(.snore) } else if art.emote == .snore { art.fadeEmote() } }
        let moved = at != cursor
        // It follows a moving pointer at the full rate, asleep too: you may be stroking it. While its eyes hold still, only near it.
        let followed = moved && (eased < .least || window.frame.insetBy(dx: -60, dy: -60).contains(at))
        if moved {
            cursor = at
            visit.move(at, inside: window.frame.contains(at), at: now)
            // Round and round it: dizzy. Not while it is held, busy, or kept quiet.
            if !held, flight == nil, dash == nil, antics.phase == .calm, !quiet, !focused, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                let f = window.frame
                if circling.move(dx: at.x - f.midX, dy: at.y - f.midY, now: now) { antics.circled(now: now); entered(.woozy, from: .calm) }
            }
            // Asleep, a nudge of the mouse does not wake it: you can creep up and poke it.
            if drawn == .sleepy || antics.napping {
                if stir.moved(now: now) {
                    movedAt = now
                    if antics.napping { let b = antics.phase; antics.end(now: now); entered(.calm, from: b) }
                }
            } else { stir.reset(); movedAt = now }
            // Over the top half of the window, not while carried.
            let head = CGRect(x: origin.x, y: origin.y + self.middle.y, width: window.frame.width, height: window.frame.height - self.middle.y)
            if !held, pets.move(x: at.x, t: now, overHead: head.contains(at)) {
                visit.spend()
                // Stroked again and again: shy, then giggling, then a sneeze.
                let b = antics.phase
                touch()
                switch antics.pet(now: now) {
                case .heart: pop(.heart)
                case .blush: pop(.blush)
                case .giggle: if antics.phase == b { pop(.giggle) }
                case .sneeze, .none: break
                }
                if antics.phase != b { entered(antics.phase, from: b) }
                onPet()
            }
        }
        switch visit.step(now, ready: { pointed(at, window.frame) && drawn != .sleepy && { peeking = maySurprise(); return peeking != nil }() }) {
        case .play: peeking = nil; surprise()
        case .hint: wake(); pop(.sparkle)
        case .none: if !visit.hinting, peeking != nil { peeking = nil; if art.emote == .sparkle { art.fadeEmote() } }
        }
        if let s = stage {
            // Anything of its own comes first; else the scene moves on.
            if antics.busy || flight != nil || home != nil || !s.step(now) { endScene() } else { wake() }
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
        // Left alone an hour while you are at the Mac: it mopes until you do something with it.
        let lonely = mopes && !quiet && Lonely.now(touched: touchedAt, now: now, awake: now - movedAt < IdleMood.sleepAfter)
        let idle: Mood = ledge ? .hanging : lonely ? .lonely : IdleMood.pick(distance: hypot(at.x - middle.x, at.y - middle.y), stillFor: now - movedAt, quiet: quiet)
        let calmMood: Mood = antics.mood ?? routine ?? flash?.mood ?? mood ?? (focused ? .reading : idle)
        var shown: Mood = held ? (dozing ? .dozing : .carried) : flight != nil ? .carried : walking != nil ? .walking : chatting ? mood! : stage?.frame.mood ?? (peeking != nil ? .curious : calmMood)

        if shown == .thinking { shown = ThinkingScene.pick(after: now - moodAt, turn: max(0, questions)) }
        if shown != drawn {
            drawnSince = now
            if drawn == .lonely, art.emote == .dots { art.fadeEmote() }
            popFor(shown, after: drawn, now)
        }
        let calm = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion   // no blinking, no gliding between moods
        let holds = eased == .least   // the face still turns to a new mood, then holds: a solid character lets go of its graphics memory
        let blink = shown == .sleepy || calm || holds ? 0 : blinker.amount(now: now)
        let acting = now - drawnSince
        // Archi's little acts while it stands about: one under way is finished, no new one begins, and afterwards none starts in the middle.
        if eased > .full { if beat == 0 { rested = true } } else if rested, look.character.beat(shown, acting) == 0 { rested = false }
        let step = calm || holds && Beat.acts.contains(shown) ? 0 : shown == .annoyed && angryAt != nil ? ((now - angryAt!) * 30).rounded(.down) / 30 : look.character.beat(shown, acting, quiet: quiet || rested)
        if let right = walking {
            // The bob and the lean follow the clock, not the steps of the drawing, so the body glides.
            let s = calm ? 0 : sin(acting * 2 * .pi * Walking.cadence)
            let next = (Walking.bob(s, legs: look.character.legs), Walking.lean(toRight: right, s))
            if next != stepped { stepped = next; pose() }
        }
        // Nothing moved and the face has settled: most ticks end here.
        let scene = (holds ? .zero : at, origin, shown, shown == .reading && !calm && !holds ? (acting * Beat.glances).rounded(.down) : 0)
        art.stir(!calm && eased == .full && !quiet && stage == nil && ![.sleepy, .carried, .walking, .pullUp, .drinking].contains(shown))
        if stage == nil, let s = settled, s == scene, blink == face.blink, step == beat { return paced(now, changed: followed, followed: followed) }
        var want = quiet && shown == .bored ? IdleMood.drowsy(look.character.face(shown)) : look.character.face(shown)
        if shown == .sulking { want.away = antics.turned }   // each biscuit turns it a little further round
        // The scene has borrowed a hand: the body leaves it out and stands still, so that it stays on its shoulder.
        let taken = stage.map { $0.frame.reach > 0.02 ? Double($0.side) : 0 } ?? 0
        if taken != 0 { want.stretch = 0 }
        var params = face.params.eased(to: want, calm ? 1 : Gaze.share(dt: dt, time: 0.11))
        params.taken = taken
        let k = Gaze.share(dt: dt, time: 0.07)
        let gaze = look.character.eyes.map(BuddyArt.place).enumerated().map { i, eye in
            let target = if let s = stage { s.frame.look } else if let peeking, shown == .curious { CGVector(dx: 7 * peeking, dy: 4) } else { switch shown {
            case .thinking: CGVector(dx: 4, dy: 7)   // looks up while it thinks
            case .scratching: CGVector(dx: -4, dy: 6)
            case .reading: calm || holds ? CGVector(dx: 0, dy: -6) : Beat.line(acting)
            case .walking: CGVector(dx: walking == true ? 6 : -6, dy: -1)   // where it is going
            case .pullUp: CGVector(dx: 0, dy: 7)                               // up at the bar
            case .drinking: CGVector(dx: 3, dy: 1)
            case .lonely: CGVector(dx: -3, dy: -7)   // looking at the floor
            case .hanging: CGVector(dx: 0, dy: -6)   // down: it is a long way
            default: holds ? .zero : Gaze.offset(eye: CGPoint(x: origin.x + eye.x * zoom + tuck, y: origin.y + eye.y * zoom), cursor: at, reach: BuddyArt.reach)
            } }
            return Gaze.eased(face.gaze[i], to: target, k)
        }
        guard params != face.params || shown != drawn || gaze != face.gaze || blink != face.blink || step != beat else { settled = scene; return paced(now, changed: followed, followed: followed) }
        settled = nil
        let alive = params.alive(shown, step)
        if alive.stretch != stretched { stretched = alive.stretch; pose() }
        let same = params == face.params && shown == drawn && blink == face.blink && step == beat && !Pace.seen(gaze, looked)
        face = (params, gaze, blink)
        drawn = shown; beat = step
        defer { paced(now, changed: true, followed: followed) }
        if same { return }
        looked = gaze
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
        let scaled = CATransform3DConcat(CATransform3DConcat(CATransform3DConcat(Self.tall(s), step), turn), CATransform3DMakeScale(zoom, zoom, 1))
        art.root.transform = CATransform3DConcat(scaled, CATransform3DMakeTranslation(tuck, 0, 0))   // hiding: slid aside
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
        if !held, swing.still { window.setFrameOrigin(home); self.home = nil; settle(home) }
    }

    /// Hangs still at once: the window is about to be placed by somebody else.
    func land() { swing = Swing(); hand = 0; home = nil; pose() }

    private func pickUp(at p: CGPoint, from origin: CGPoint) {
        held = true; turns = 0; home = origin; handAt = origin; hand = 0
        // Always from above its middle: it hangs, however it was grabbed.
        grip = CGVector(dx: max(-24 * zoom, min(24 * zoom, p.x - origin.x - middle.x)), dy: max(38 * zoom, p.y - origin.y - middle.y))
    }

    /// You made it cross. Archi works itself up, then points at the pointer and strikes (BuddyBolt); not in quiet mode, while you
    /// focus, or with Reduce motion on.
    func anger(for seconds: Double) {
        let strikes = look.character == .archi && !quiet && !focused && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        react(.annoyed, for: strikes ? Bolt.over + 0.2 : seconds)
        guard strikes else { return }
        angryAt = ProcessInfo.processInfo.systemUptime; strikeAt = angryAt! + Bolt.charge
    }
    private(set) var strikeAt: Double?, angryAt: Double?
    private(set) var strike: BoltStrike?
    /// The tip of its finger on the screen, or the middle of that hand.
    private func fingerOnScreen(palm: Bool = false) -> CGPoint {
        guard let window else { return .zero }
        let o = window.frame.origin, p = BuddyArt.place(SolidArchi.fingertip(face.gaze.first ?? .zero, palm: palm))
        return CGPoint(x: o.x + p.x * zoom + tuck, y: o.y + p.y * zoom)
    }
    private func strike(_ now: Double) {
        if strike?.done == true || held || quiet { strike?.close(); strike = nil }
        if let a = angryAt, now - a > Bolt.over || held || quiet { angryAt = nil; strikeAt = nil }
        guard let at = strikeAt, now >= at else { return }
        strikeAt = nil
        guard drawn == .annoyed, !held, let window, let screen = window.screen, Bolt.hits(from: fingerOnScreen(), to: pointer(), screen: screen.frame) else { return }
        strike = BoltStrike(over: window, screen: screen.frame, now: now, zoom: zoom, lead: Bolt.after - Bolt.charge, hand: { [weak self] in self?.fingerOnScreen(palm: true) ?? .zero }, finger: { [weak self] in self?.fingerOnScreen() ?? .zero }, pointer: { [weak self] in self?.pointer() ?? .zero })
    }

    /// Shows a mood for a moment, then goes back to what it was doing.
    func react(_ m: Mood, for seconds: Double) { flash = (m, ProcessInfo.processInfo.systemUptime + seconds); wake() }

    // MARK: Mouse: click to talk, drag to move, right-click for the menu

    override func hitTest(_ point: NSPoint) -> NSView? {
        let p = convert(point, from: superview)
        return art.covers(CGPoint(x: (p.x - tuck) / zoom, y: p.y / zoom)) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        endScene(); visit.spend()
        let from = NSEvent.mouseLocation, origin = home ?? window.frame.origin
        var moved = false, releasedAt = event.timestamp
        sense.reset(); sense.add(from, at: event.timestamp)
        // Caught in the air: it stops flying and is held.
        if let f = flight { flight = nil; window.setFrameOrigin(f.at); onMoved(f.at) }
        while let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let p = NSEvent.mouseLocation
            sense.add(p, at: e.timestamp); releasedAt = e.timestamp
            if !moved, hypot(p.x - from.x, p.y - from.y) > 4 { moved = true; stopHiding(back: false); ledge = false; touch(); getUp(); land(); pickUp(at: from, from: origin) }
            if moved, e.type == .leftMouseDragged { handMovedAt = ProcessInfo.processInfo.systemUptime }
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
                land(); ledge = false
                tossed = toss
                flight = Flight(at: window.frame.origin, v: v, size: window.frame.size, area: area)
                return
            }
            if turns >= 5 { anger(for: 2) }   // shaken about
            if dozing { react(.surprised, for: 0.8) }   // woken up by being put down
            putDown = turns < 5
            if let home { onMoved(home) } else { settle(window.frame.origin) }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime, before = antics.phase
        // Poked in its sleep: it jumps and dozes off again; the third time, the pillow. No chat.
        if antics.phase == .startled || (antics.phase == .calm && drawn == .sleepy && !quiet) {
            switch antics.poke(now: now, asleep: true, canHide: false) {
            case .startled(let again): entered(.startled, from: before); pop(again ? .anger : .jolt)
            case .pillow: entered(.pillow, from: before)
            default: break
            }
            return
        }
        touch()
        // Dizzy, sulking, hiding…: a click is for it, not for the chat. Each one while it sulks holds out a bite of biscuit.
        // Lying in the sun or yawning, it gets up and the click goes on to the chat.
        let mine = antics.click(now: now)
        if antics.phase != before { entered(antics.phase, from: before) }
        if mine { return }
        let canHide = !quiet && !focused && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && window.screen != nil
        switch antics.poke(now: now, asleep: false, canHide: canHide) {
        case .chat(let fuss):
            if fuss { pop(.exclaim) }
            react(.surprised, for: 0.5)
            onPoke()
        case .cross: pop(.steam); anger(for: 2)   // enough: it does not open the chat any more
        case .hide: hide()
        default: break
        }
    }
    override func rightMouseDown(with event: NSEvent) { visit.spend(); onMenu(event) }

    // MARK: Dropped on it

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { endScene(); visit.spend(); react(.curious, for: 1.5); pop(.question); return .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let took = take(sender.draggingPasteboard)
        if took {
            // Fed one thing after another: a full belly.
            touch()
            let now = ProcessInfo.processInfo.systemUptime, b = antics.phase
            if antics.fed(now: now), !quiet, !focused { entered(antics.phase, from: b) } else if antics.phase == .full, quiet || focused { antics.end(now: now) }
        }
        return took
    }
    private func take(_ pb: NSPasteboard) -> Bool {
        if let u = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first {
            let isImage = (try? u.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .image) ?? false
            if isImage, let img = NSImage(contentsOf: u) { onDrop(.image(img, u)) } else { onDrop(.file(u)) }
            return true
        }
        if let s = pb.string(forType: .string), !s.isEmpty { onDrop(.text(s)); return true }
        if let img = NSImage(pasteboard: pb) { onDrop(.image(img, nil)); return true }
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
