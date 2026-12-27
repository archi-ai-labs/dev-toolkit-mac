import AppKit
import QuartzCore

/// Lets the cat live on the screen: a clear window that no click can hit, over everything, on the screen with the pointer.
/// Looks at the pointer, never moves it. Mouse events need no permission. A picture is drawn once;
/// after that it is only shown or moved, with the screen while the cat walks. While the pointer rests nothing is drawn, only a look
/// twice a second whether the Mac became busy, and not even that once the cat is gone.
@MainActor final class CreatureStage: NSObject {
    private let server: SystemPointers
    private var creature: Creature?, pictures: [CreatureArt.Key: CGImage] = [:], mark: CGImage?, volume: VolumeWatch?
    private var window: NSPanel?, animal = CALayer(), link: CADisplayLink?, beat: Timer?, monitors: [Any] = []
    private var scrolled = false, louder = false
    private var last: CFTimeInterval = 0, looked: CFTimeInterval = 0, seed: Int32?
    private var waiting = false, text = false, pretend: CFTimeInterval = 0
    private let beam: CGSize?, ball: CGSize?
    /// How often it looked at what to show since it came on.
    private(set) var turns = 0
    /// For measuring: another place than the pointer's.
    var pretendPointer: (() -> CGPoint)?

    init(server: SystemPointers) {
        self.server = server
        beam = server.read("com.apple.coregraphics.IBeamS")?.size
        ball = server.read("com.apple.coregraphics.Wait")?.size
    }

    func show() {
        hide()
        open()
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged, .scrollWheel]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] e in self?.felt(e) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] e in self?.felt(e); return e }) { monitors.append(m) }
        volume = VolumeWatch { [weak self] in MainActor.assumeIsolated { self?.louder = true; self?.felt() } }
    }

    func hide() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []; volume?.stop(); volume = nil
        close(); creature = nil; pictures = [:]; mark = nil; turns = 0
    }
    private func close() { link?.invalidate(); link = nil; beat?.invalidate(); beat = nil; window?.orderOut(nil); window = nil }

    /// Shows for some seconds what happens while the Mac is busy.
    func pretendWaiting(_ seconds: Double) { pretend = CACurrentMediaTime() + seconds; felt() }

    // MARK: Screen

    private var pointer: CGPoint { pretendPointer?() ?? NSEvent.mouseLocation }
    private func screen() -> NSScreen? { let m = pointer; return NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main }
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
        pictures = [:]; mark = CreatureArt.mark(scale: scale)
        animal = CALayer(); animal.bounds = CGRect(x: 0, y: 0, width: CreatureArt.side, height: CreatureArt.side); animal.contentsScale = scale; animal.opacity = 0
        view.layer?.addSublayer(animal)
        w.setFrame(screen.frame, display: false); w.orderFrontRegardless()
        let link = view.displayLink(target: self, selector: #selector(turn)); link.isPaused = true
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60); link.add(to: .main, forMode: .common)
        window = w; self.link = link; creature = Creature(at: place(on: screen)); last = 0
        turn()
    }

    // MARK: Time

    /// The hand did something. While the cat walks it looks by itself.
    private func felt(_ event: NSEvent? = nil) {
        if event?.type == .scrollWheel { scrolled = true }
        if link?.isPaused == true { turn() }
    }

    private func lookAtPointer(_ now: CFTimeInterval) {
        guard now - looked > 0.2 else { return }
        looked = now
        let next = server.seed()
        if next != nil, next == seed { return }
        seed = next
        let size = NSCursor.currentSystem?.image.size
        waiting = size != nil && (size == ball || size == PointerArt.canvas(.busy)); text = size != nil && size == beam
    }

    @objc private func turn() {
        guard var c = creature, let window, let link, let screen = screen() else { return }
        if screen.frame != window.frame { open(); return }
        let now = CACurrentMediaTime(), dt = last == 0 ? 1 / 60 : now - last, clicks = c.clicks
        last = now; turns += 1
        lookAtPointer(now)
        let at = place(on: screen), w = Float(screen.frame.width)
        c.step(Float(dt), .init(at: at, pressed: NSEvent.pressedMouseButtons != 0, scrolled: scrolled, louder: louder, waiting: waiting || now < pretend, text: text,
                                room: SIMD2(at.x < 75 ? 1 : at.x > w - 75 ? -1 : 0, at.y < 80 ? 1 : -1)))
        scrolled = false; louder = false
        creature = c
        show(c, height: screen.frame.height, scale: screen.backingScaleFactor)
        if c.clicks != clicks { leaveMark(CGPoint(x: CGFloat(at.x), y: screen.frame.height - CGFloat(at.y))) }
        // Walks: with the screen. Sits: one look per picture, and often enough to see that the Mac became busy.
        beat?.invalidate(); beat = nil
        link.isPaused = c.pause != nil
        if let pause = c.pause, pause.isFinite {
            let t = Timer(timeInterval: Double(min(pause, 0.5)), repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.turn() } }
            t.tolerance = Double(pause) * 0.1; RunLoop.main.add(t, forMode: .common); beat = t
        }
    }

    private func show(_ c: Creature, height: CGFloat, scale: CGFloat) {
        let key = CreatureArt.Key(pose: c.pose, frame: c.frame, right: c.facesRight)
        if pictures[key] == nil { pictures[key] = CreatureArt.picture(key, scale: scale) }
        let picture = pictures[key]
        let spot = CGPoint(x: (CGFloat(c.body.x) * scale).rounded() / scale, y: ((height - CGFloat(c.body.y)) * scale).rounded() / scale)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if (animal.contents as AnyObject?) !== picture { animal.contents = picture }
        if animal.position != spot { animal.position = spot }
        CATransaction.commit()
        if animal.opacity != c.strength { animal.opacity = c.strength }   // fades by itself
    }

    /// Grows and fades by itself, then is taken away.
    private func leaveMark(_ spot: CGPoint) {
        guard let mark, let root = window?.contentView?.layer else { return }
        let l = CALayer(); l.bounds = animal.bounds; l.contentsScale = animal.contentsScale; l.contents = mark; l.position = spot; l.opacity = 0
        root.insertSublayer(l, below: animal)
        let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.45; grow.toValue = 1.1
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
        let both = CAAnimationGroup(); both.animations = [grow, fade]; both.duration = 0.55; both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        CATransaction.begin(); CATransaction.setCompletionBlock { l.removeFromSuperlayer() }; l.add(both, forKey: "mark"); CATransaction.commit()
    }
}
