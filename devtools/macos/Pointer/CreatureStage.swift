import AppKit
import QuartzCore

/// Lets the cat, the robot or Archi live on the screen: a clear window that no click can hit, over everything, on the screen with the pointer.
/// Looks at the pointer, never moves it. Mouse events need no permission; only knowing a slider does (SliderWatch), and it does without. Draws with the screen as long as the cat moves, a few
/// times a second while only its tail does, and nothing at all once the pointer has rested for a while.
@MainActor final class CreatureStage: NSObject {
    private let server: SystemPointers, painter: CreaturePainter
    /// Who walks beside the pointer; can change while it is on.
    var kind = Creature.Kind.cat { didSet { if kind != oldValue, window != nil { open() } } }
    /// Whether it makes room for buttons and what they say.
    var yields = true
    /// Whether its own calls can be heard.
    var sounds = false
    private let voice = CreatureVoice()
    private var creature: Creature?, mark: CGImage?, calls: [CGImage?] = [], volume: VolumeWatch?
    /// It went away because the Mac is in trouble, and does not come back by itself: nothing is left beside the pointer.
    var onGone: () -> Void = {}
    private var window: NSPanel?, animal = CALayer(), live = CAMetalLayer(), bubble = CALayer(), snore = CALayer(), snores: [CALayer] = [], stars: [CALayer] = [], link: CADisplayLink?, later: Timer?, monitors: [Any] = []
    private var strike: BoltStrike?, muzzle = CGPoint.zero   // Archi's lightning, and the hand it leaves from, on the screen
    /// The golem at the slider that is dragged, on a layer of its own: Archi stays where it is.
    private var golem = Golem(), worker = CAMetalLayer()
    /// Archi as pictures of the solid one (ArchiAlbum.swift): which of them shows, on a layer that costs nothing while it stays the same.
    /// Where they are kept; none of it for the cat and the robot, and the live drawing until the pictures are there.
    private var archi = ArchiActor(), album: ArchiAlbum?, picture = CALayer(), zap: ArchiZapLayer?, wind: Float = 0, burnt: CFTimeInterval = 0, worked: CFTimeInterval = 0
    private var shown: ArchiActor.Picture?, working: ArchiActor.Picture?
    var pictures: URL? = SupportFolder.url.appendingPathComponent("Pointer/Archi", isDirectory: true)
    /// Whether the pictures show now, and how much memory they take.
    var usesPictures: Bool { kind == .archi && album?.here(.always) == true }
    var pictureSize: Int { album?.size ?? 0 }
    /// Where the button went down, until it is asked what is there; the slider that is there, and where its knob is.
    private var downAt: CGPoint?, startedAt = CGPoint.zero, handle: SliderWatch.Handle?, slides = false, upright = false, knob: CGPoint?, asks = false, drags = 0
    private var scrolled: Float = 0, louder = false
    private var last: CFTimeInterval = 0, looked: CFTimeInterval = 0, seed: Int32?
    private var waiting = false, text = false, overLink = false, pretend: CFTimeInterval = 0
    private let beam: CGSize?, ball: CGSize?
    /// Pictures drawn since it came on.
    private(set) var turns = 0
    /// What is on the screen now: a picture nobody could tell from it is not drawn (Creature.differs).
    private var drawn: Creature.Shape?
    /// For measuring: another place than the pointer's.
    var pretendPointer: (() -> CGPoint)?
    /// And other fingers: whether they press, and how far they scroll.
    var pretendHand: (() -> (pressed: Bool, scrolled: Float))?
    /// And what they press is a slider, whose knob is here.
    var pretendKnob: (() -> CGPoint?)?

    init(server: SystemPointers, painter: CreaturePainter) {
        self.server = server; self.painter = painter
        beam = server.read("com.apple.coregraphics.IBeamS")?.size
        ball = server.read("com.apple.coregraphics.Wait")?.size
    }

    func show() {
        hide()
        open()
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged, .scrollWheel]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] e in self?.felt(e) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] e in self?.felt(e); return e }) { monitors.append(m) }
        screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.on = nil } }
        volume = VolumeWatch { [weak self] in MainActor.assumeIsolated { self?.louder = true; self?.felt() } }
    }

    func hide() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []; volume?.stop(); volume = nil
        if let screens { NotificationCenter.default.removeObserver(screens) }; screens = nil; on = nil
        close(); creature = nil; mark = nil; calls = []; turns = 0
    }
    private func close() { album = nil; zap = nil; shown = nil; working = nil; picture.contents = nil; strike?.close(); strike = nil; later?.invalidate(); later = nil; link?.invalidate(); link = nil; window?.orderOut(nil); window = nil }

    /// Shows for some seconds what happens while the Mac is busy.
    func pretendWaiting(_ seconds: Double) { pretend = CACurrentMediaTime() + seconds; felt() }

    // MARK: Screen

    /// While the Mac is in real trouble it stays where it is: it sits down, sleeps and then is gone, as when the hand rests.
    private var stays: CGPoint?
    private var pointer: CGPoint { stays ?? pretendPointer?() ?? NSEvent.mouseLocation }
    private func ease() { if Ease.now < .least { stays = nil } else if stays == nil { stays = pointer } }
    /// The screen with the pointer. Kept while the pointer stays on it: making the list of screens for every picture costs more than moving the animal.
    private func screen() -> NSScreen? {
        let m = pointer
        if let on, NSMouseInRect(m, on.frame, false) { return on }
        on = NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main
        return on
    }
    private var on: NSScreen?, screens: NSObjectProtocol?
    /// The pointer from the upper left corner of the screen, y down.
    private func place(on screen: NSScreen) -> SIMD2<Float> { let m = pointer; return SIMD2(Float(m.x - screen.frame.minX), Float(screen.frame.maxY - m.y)) }

    private func open() {
        close()
        guard let screen = screen() else { return }
        let w = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.ignoresMouseEvents = true; w.hidesOnDeactivate = false; w.isReleasedWhenClosed = false
        w.level = NSWindow.Level(Int(CGWindowLevelForKey(.overlayWindow)))
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.setAccessibilityElement(false)
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size)); view.wantsLayer = true; w.contentView = view
        let scale = screen.backingScaleFactor
        mark = CreatureArt.mark(scale: scale); calls = [CreatureArt.bubble(kind, loud: false, scale: scale), CreatureArt.bubble(kind, loud: true, scale: scale)]
        func figure() -> CAMetalLayer {
            let l = CAMetalLayer(); l.device = painter.device; l.pixelFormat = CreaturePainter.format; l.isOpaque = false; l.framebufferOnly = true
            l.presentsWithTransaction = true; l.contentsScale = scale; l.colorspace = CGColorSpace(name: CGColorSpace.sRGB); l.opacity = 0
            l.bounds = CGRect(x: 0, y: 0, width: Creature.side, height: Creature.side); l.drawableSize = CGSize(width: (Creature.side * scale).rounded(), height: (Creature.side * scale).rounded())
            l.anchorPoint = CGPoint(x: CGFloat(Creature.foot.x) / Creature.side, y: 1 - CGFloat(Creature.foot.y) / Creature.side)
            return l
        }
        live = figure(); worker = figure(); golem = Golem(); archi = ArchiActor(); view.layer?.addSublayer(worker)
        animal = CALayer(); animal.bounds = live.bounds; animal.anchorPoint = live.anchorPoint; animal.opacity = 0; view.layer?.insertSublayer(animal, below: worker)
        live.position = CGPoint(x: CGFloat(Creature.foot.x), y: Creature.side - CGFloat(Creature.foot.y)); live.opacity = 1; animal.addSublayer(live)
        picture = CALayer(); picture.position = live.position; picture.isHidden = true; picture.magnificationFilter = .nearest; animal.addSublayer(picture)
        if kind == .archi, let pictures {
            let z = ArchiZapLayer(size: screen.frame.size, scale: scale); view.layer?.addSublayer(z.layer); zap = z
            ArchiAlbum.open(scale: max(1, min(3, Int(scale.rounded(.up)))), in: pictures, device: painter.device) { [weak self, weak w] a in
                guard let self, let w, self.window === w else { return }
                self.album = a; a.want([.always], CACurrentMediaTime())
            }
        }
        snore = CALayer(); snores = [CALayer(), CALayer(), CALayer()]; let z = CreatureArt.snore(scale: scale)
        for (l, p) in [(bubble, nil)] + snores.map({ ($0, z) }) {
            l.bounds = CGRect(x: 0, y: 0, width: CreatureArt.side, height: CreatureArt.side); l.contentsScale = scale; l.contents = p; l.opacity = 0; (p == nil ? animal : snore).addSublayer(l)
        }
        for (i, l) in snores.enumerated() {   // small beside the head, larger farther away
            let u = 0.12 + 0.3 * Double(i), size = 0.5 + 0.65 * u
            l.position = CGPoint(x: u * 17 + sin(u * 7) * 2.2, y: u * 38); l.setAffineTransform(.init(scaleX: size, y: size)); l.opacity = 1
        }
        snore.opacity = 0; animal.addSublayer(snore)
        let star = CreatureArt.star(scale: scale)
        stars = (0..<3).map { _ in
            let l = CALayer(); l.bounds = CGRect(x: 0, y: 0, width: CreatureArt.side, height: CreatureArt.side); l.contentsScale = scale; l.contents = star; l.opacity = 0; animal.addSublayer(l); return l
        }
        w.setFrame(screen.frame, display: false); w.orderFrontRegardless()
        let link = view.displayLink(target: self, selector: #selector(turn))
        link.add(to: .main, forMode: .common)
        window = w; self.link = link; creature = Creature(at: place(on: screen), kind: kind); last = 0; drawn = nil
    }

    // MARK: Time

    /// The hand did something. As long as the cat is alive it looks by itself.
    private func felt(_ event: NSEvent? = nil) {
        if let event, event.type == .scrollWheel {
            let x = event.scrollingDeltaX, y = event.scrollingDeltaY
            scrolled += Float(abs(y) >= abs(x) ? y : x) * (event.hasPreciseScrollingDeltas ? 1 : 10)   // a wheel counts lines
        }
        switch event?.type {
        case .leftMouseDown: letGo(); downAt = NSEvent.mouseLocation; startedAt = NSEvent.mouseLocation
        case .leftMouseUp: letGo()
        case .leftMouseDragged where kind == .archi:   // asked once for each drag, not for a click
            if let at = downAt { downAt = nil; let n = drags; SliderWatch.look(at: at) { [weak self] found in if let self, self.drags == n, let found { self.handle = found; self.slides = true; self.upright = found.upright } } }
        default: break
        }
        ease()
        if stays != nil, creature?.gone == true { scrolled = 0; onGone(); return }
        if link?.isPaused == true { last = 0; link?.isPaused = false }
    }

    private func letGo() { downAt = nil; handle = nil; slides = false; upright = false; knob = nil; drags += 1 }

    /// Where the knob is now. macOS says it for most sliders; else it is where the hand is, along the way the slider goes.
    private func lookAtKnob() -> CGPoint? {
        if let pretendKnob { return pretendKnob() }
        guard slides, stays == nil else { return nil }
        guard let handle else { let m = NSEvent.mouseLocation; return CGPoint(x: m.x, y: startedAt.y) }
        if !asks { asks = true; let n = drags; SliderWatch.knob(of: handle) { [weak self] p in guard let self else { return }; self.asks = false; if self.drags == n { if let p { self.knob = p } else if self.knob == nil { self.handle = nil } } } }
        return knob
    }

    private func lookAtPointer(_ now: CFTimeInterval) {
        guard now - looked > 0.2, pretendPointer == nil else { return }
        looked = now
        let next = server.seed()
        if next != nil, next == seed { return }
        seed = next
        let size = NSCursor.currentSystem?.image.size
        waiting = size != nil && (size == ball || size == PointerArt.canvas(.busy)); text = size != nil && size == beam; overLink = size != nil && size == PointerArt.canvas(.hand)
    }

    @objc private func turn() {
        ease()
        guard var c = creature, let window, let link, let screen = screen() else { return }
        if screen.frame != window.frame { open(); return }
        let now = CACurrentMediaTime(), dt = last == 0 ? 1 / 60 : now - last, clicks = c.clicks, called = c.calls, struck = c.strikes
        c.yields = yields
        last = now
        lookAtPointer(now)
        let at = place(on: screen)
        let fingers = stays != nil ? (pressed: false, scrolled: 0) : pretendHand?() ?? (pressed: NSEvent.pressedMouseButtons != 0, scrolled: scrolled)
        // A drag that changes the volume is one at a slider, even where the app does not say so.
        if louder, kind == .archi, fingers.pressed, c.carries, !slides { slides = true; knob = nil }
        if !fingers.pressed, slides { letGo() }
        let held = kind == .archi ? lookAtKnob().map { SIMD2(Float($0.x - screen.frame.minX), Float(screen.frame.maxY - $0.y)) } : nil
        if held != nil { louder = false }   // it has its hands full, and does not call out as well
        c.step(Float(dt), .init(at: at, pressed: fingers.pressed, knob: held, scrolled: fingers.scrolled, louder: louder && stays == nil, waiting: stays == nil && waiting || now < pretend, text: text, link: overLink))
        golem.step(Float(dt), knob: held, upright: upright, room: Float(screen.frame.width))
        scrolled = 0; louder = false
        creature = c
        if stays != nil, c.gone { onGone() }
        let scale = screen.backingScaleFactor
        func whole(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        func onScreen(_ p: SIMD2<Float>) -> CGPoint { CGPoint(x: whole(CGFloat(p.x)), y: whole(screen.frame.height - CGFloat(p.y))) }
        let spot = onScreen(c.body), hand: SIMD2<Float>
        if usesPictures, let album {
            archi.step(Float(dt), c, here: album.here)
            var wants = archi.wants(c); if golem.here || held != nil { wants.insert(.golem) }
            album.want(wants, now)
            showPicture(c, album, at: spot, now); work(album, now, dt, onScreen)
            hand = archi.muzzle
            if archi.bolt { let from = c.body + hand; draws { zap?.show(archi.hit, from: CGPoint(x: CGFloat(from.x), y: CGFloat(from.y)), to: CGPoint(x: CGFloat(at.x), y: CGFloat(at.y)), seed: archi.shots) } } else { draws { zap?.hide() } }
        } else {
            let shape = c.shape(); hand = shape.muzzle - Creature.foot
            // Not while something beside its body is to be seen, or in its sleep: the breath is small and slow, and shows every picture left out.
            let plain = c.lie < 0.02 && c.call == 0 && c.dizzy == 0 && snore.opacity == 0 && bubble.opacity == 0 && stars.allSatisfy { $0.opacity == 0 }
            let same = plain && spot == animal.position && drawn.map { !Creature.differs(shape, $0, strength: c.strength, scale: Float(scale)) } ?? false
            if !same, painter.draw(shape, on: live, place: { animal.position = spot; beside(c, CGPoint(x: CGFloat(shape.top.x), y: Creature.side - CGFloat(shape.top.y)), now) }) { drawn = shape; turns += 1 }
            if golem.here { painter.draw(golem.shape(), on: worker) { worker.position = onScreen(golem.ground); worker.opacity = 1 } }
        }
        if !golem.here, worker.opacity != 0 { draws { worker.opacity = 0 }; working = nil }
        if animal.opacity != c.strength { animal.opacity = c.strength }                                   // fades by itself
        if c.clicks != clicks { leaveMark(CGPoint(x: CGFloat(at.x), y: screen.frame.height - CGFloat(at.y))) }
        muzzle = CGPoint(x: screen.frame.minX + CGFloat(c.body.x + hand.x), y: screen.frame.maxY - CGFloat(c.body.y + hand.y))
        if strike?.done == true { strike = nil }
        if c.strikes != struck {
            strike?.close()
            strike = BoltStrike(over: window, figure: CGRect(x: screen.frame.minX + CGFloat(c.body.x) - 30, y: screen.frame.maxY - CGFloat(c.body.y), width: 60, height: 58), screen: screen.frame, now: ProcessInfo.processInfo.systemUptime, zoom: 0.6,
                                finger: { [weak self] in self?.muzzle ?? .zero }, pointer: { [weak self] in self?.pointer ?? .zero })
        }
        if c.calls != called, sounds { voice.say(kind) }
        // In trouble: 30 pictures while it does something, and else it holds quite still: a few pictures a second only look like a Mac that
        // stutters. It looks again when it is time to sit down, to sleep or to go. 30 is a whole part of both 60 and 120; at 40 a
        // screen with 60 a second stays at 60.
        let own = usesPictures ? archi.pace(c) : c.pace, works: Float = golem.here ? (usesPictures && golem.settled ? 30 : 120) : 0
        let still = Ease.now > .full && c.holds && !golem.here && (!usesPictures || archi.settled), pace = still ? 0 : Ease.now == .full ? max(own, works) : min(golem.here ? 30 : own, 30)
        if pace == 0, !still { album?.rest() }
        link.isPaused = pace == 0
        later?.invalidate(); later = nil
        if still, let wait = c.changesIn {
            let t = Timer(timeInterval: Double(wait) + 0.02, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.link?.isPaused = false } }   // `last` stays: the time has passed
            RunLoop.main.add(t, forMode: .common); later = t
        }
        if pace > 0 { link.preferredFrameRateRange = pace > 60 ? CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120) : CAFrameRateRange(minimum: pace * 0.8, maximum: pace * 1.2, preferred: pace) }
    }

    private func draws(_ work: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); work(); CATransaction.commit() }

    /// What floats beside its head: the z's of its sleep, the stars, its call. `top`: the top of the head on its square, y up.
    private func beside(_ c: Creature, _ top: CGPoint, _ now: CFTimeInterval) {
        // The z's stand beside its head. They do not rise, and do not go up and down with its breath either.
        if c.lie >= 0.02, c.lie < 0.99 || usesPictures { snore.position = CGPoint(x: top.x + (usesPictures ? 18 : 11), y: top.y - 3) }
        let z = c.lie < 0.02 ? 0 : c.lie
        if snore.opacity != z { snore.opacity = z }
        for (i, l) in stars.enumerated() where c.dizzy > 0 || l.opacity > 0 {   // round the head, smaller behind it; none for Archi, which is angry, not dizzy
            let a = now * 4.4 + Double(i) * 2.094, near = 0.85 + 0.2 * sin(a)
            l.position = CGPoint(x: top.x + cos(a) * 19, y: top.y - 5 - sin(a) * 5); l.setAffineTransform(.init(scaleX: near, y: near)); l.opacity = kind == .archi ? 0 : c.dizzy * (sin(a) < -0.3 ? 0.55 : 1)
        }
        guard c.call > 0 || bubble.opacity > 0 else { return }
        bubble.position = CGPoint(x: top.x - 6, y: top.y + 17)
        bubble.contents = calls[c.call > 0.75 ? 1 : 0]; bubble.opacity = min(1, c.call * 3); bubble.setAffineTransform(.init(scaleX: CGFloat(0.5 + 0.5 * c.call), y: CGFloat(0.5 + 0.5 * c.call)))
    }

    /// Archi from the album. What does not burn is only a part of a sheet that the window server already has.
    private func showPicture(_ c: Creature, _ album: ArchiAlbum, at spot: CGPoint, _ now: CFTimeInterval) {
        let p = archi.now; guard let page = album[p.act] else { return }
        let sheet = page.sheet, top = CGPoint(x: CGFloat(Creature.foot.x), y: Creature.side - CGFloat(Creature.foot.y) + CGFloat(archi.top))
        if sheet.vents.indices.contains(p.index), !sheet.vents[p.index].isEmpty {
            // Thirty pictures a second are enough for a fire.
            guard p != shown || now - burnt > 0.03 else { if spot != animal.position { draws { animal.position = spot } }; return }
            if painter.draw(.init(page: page, picture: p, time: Float(now.truncatingRemainder(dividingBy: 900))), on: live, place: { animal.position = spot; picture.isHidden = true; live.isHidden = false; beside(c, top, now) }) { burnt = now; shown = p; turns += 1 }
            return
        }
        draws {
            if animal.position != spot { animal.position = spot }
            beside(c, top, now)
            guard p != shown || picture.isHidden else { return }
            if picture.isHidden || shown?.act != p.act {
                picture.contents = page.surface; picture.bounds = CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height)
                picture.anchorPoint = CGPoint(x: sheet.footX / sheet.width, y: 1 - sheet.footY / sheet.height)
            }
            if picture.isHidden || shown?.left != p.left { picture.setAffineTransform(p.left ? CGAffineTransform(scaleX: -1, y: 1) : .identity) }
            let part = sheet.part(p.index); picture.contentsRect = CGRect(x: part.minX, y: 1 - part.maxY, width: part.width, height: part.height)
            picture.isHidden = false; live.isHidden = true; shown = p; turns += 1
        }
    }

    /// The golem from the album, in the fire that holds it together.
    private func work(_ album: ArchiAlbum, _ now: CFTimeInterval, _ dt: Double, _ onScreen: (SIMD2<Float>) -> CGPoint) {
        guard golem.here else { wind = 0; return }
        let (p, off) = golem.picture(Float(now.truncatingRemainder(dividingBy: 900))), spot = onScreen(golem.ground + off)
        wind += (0.24 * golem.toil - wind) * Float(min(1, dt * 8))
        guard let page = album[p.act] else { return }
        if working != nil, worker.opacity == 1, now - worked < 0.03 { if spot != worker.position { draws { worker.position = spot } }; return }
        if painter.draw(.init(page: page, picture: p, time: Float(now.truncatingRemainder(dividingBy: 900)), wind: wind), on: worker, place: { worker.position = spot; worker.opacity = 1 }) { worked = now; working = p }
    }

    /// Spreads and fades by itself, then is taken away.
    private func leaveMark(_ spot: CGPoint) {
        guard let mark, let root = window?.contentView?.layer else { return }
        let l = CALayer(); l.bounds = CGRect(x: 0, y: 0, width: CreatureArt.side, height: CreatureArt.side); l.contentsScale = animal.contentsScale; l.contents = mark; l.position = spot; l.opacity = 0
        root.insertSublayer(l, below: animal)
        let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.6; grow.toValue = 1
        let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [1, 1, 0]; fade.keyTimes = [0, 0.45, 1]
        let both = CAAnimationGroup(); both.animations = [grow, fade]; both.duration = 0.4; both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin(); CATransaction.setCompletionBlock { l.removeFromSuperlayer() }; l.add(both, forKey: "mark"); CATransaction.commit()
    }
}
