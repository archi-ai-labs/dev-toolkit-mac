import AppKit
import QuartzCore

/// Lets a Creature live on the screen: a clear window that no click can hit, over everything, on the screen with the pointer.
/// Looks at the pointer, never moves it. Mouse events need no permission. Draws only while something moves, and nothing at all
/// once the pointer has rested for a while.
@MainActor final class CreatureStage: NSObject {
    private let server: SystemPointers, painter: CreaturePainter
    private var creature: Creature?
    private var window: NSPanel?, layer: CAMetalLayer?, link: CADisplayLink?, monitors: [Any] = []
    private var last: CFTimeInterval = 0, looked: CFTimeInterval = 0, seed: Int32?
    private var waiting = false, text = false, pretend: CFTimeInterval = 0
    private let beam: CGSize?, ball: CGSize?
    /// Pictures drawn since it came on.
    private(set) var drawn = 0

    init(server: SystemPointers, painter: CreaturePainter) {
        self.server = server; self.painter = painter
        beam = server.read("com.apple.coregraphics.IBeamS")?.size
        ball = server.read("com.apple.coregraphics.Wait")?.size
    }

    func show(_ kind: Creature.Kind) {
        hide()
        guard let screen = Self.screen() else { return }
        creature = Creature(kind, at: place(on: screen, kind))
        open(on: screen, kind)
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged, .scrollWheel]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in self?.wake() }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] e in self?.wake(); return e }) { monitors.append(m) }
    }

    func hide() {
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        link?.invalidate(); link = nil; window?.orderOut(nil); window = nil; layer = nil; creature = nil; drawn = 0
    }

    /// Shows for some seconds what happens while the Mac is busy.
    func pretendWaiting(_ seconds: Double) { pretend = CACurrentMediaTime() + seconds; wake() }

    // MARK: Screen

    private static func screen() -> NSScreen? { let m = NSEvent.mouseLocation; return NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main }
    /// The pointer in the creature's own points, from the upper left corner of the screen.
    private func place(on screen: NSScreen, _ kind: Creature.Kind) -> SIMD2<Float> {
        let m = NSEvent.mouseLocation, k = Creature.size(kind)
        return SIMD2(Float((m.x - screen.frame.minX) / k), Float((screen.frame.maxY - m.y) / k))
    }

    private func open(on screen: NSScreen, _ kind: Creature.Kind) {
        link?.invalidate(); window?.orderOut(nil)
        let w = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.ignoresMouseEvents = true; w.hidesOnDeactivate = false; w.isReleasedWhenClosed = false
        w.level = NSWindow.Level(Int(CGWindowLevelForKey(.overlayWindow)))
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.setAccessibilityElement(false)
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size)); view.wantsLayer = true; w.contentView = view
        let l = CAMetalLayer(), side = Creature.side * Creature.size(kind), scale = screen.backingScaleFactor
        l.device = painter.device; l.pixelFormat = CreaturePainter.format; l.isOpaque = false; l.framebufferOnly = true; l.presentsWithTransaction = true
        l.contentsScale = scale; l.bounds = CGRect(x: 0, y: 0, width: side, height: side); l.drawableSize = CGSize(width: (side * scale).rounded(), height: (side * scale).rounded())
        l.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.layer?.addSublayer(l)
        w.setFrame(screen.frame, display: false); w.orderFrontRegardless()
        let link = view.displayLink(target: self, selector: #selector(tick)); link.add(to: .main, forMode: .common)
        window = w; layer = l; self.link = link; last = 0
    }

    // MARK: Time

    private func wake() { if link?.isPaused == true { last = 0; link?.isPaused = false } }

    private func lookAtPointer(_ now: CFTimeInterval) {
        guard now - looked > 0.2 else { return }
        looked = now
        let next = server.seed()
        if next != nil, next == seed { return }
        seed = next
        let size = NSCursor.currentSystem?.image.size
        waiting = size != nil && (size == ball || size == PointerArt.canvas(.busy)); text = size != nil && size == beam
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard var c = creature, let layer, let window, let screen = Self.screen() else { return }
        if screen.frame != window.frame { open(on: screen, c.kind); creature = Creature(c.kind, at: place(on: screen, c.kind)); return }
        let now = CACurrentMediaTime(), dt = last == 0 ? 1 / 60 : now - last
        last = now
        lookAtPointer(now)
        let at = place(on: screen, c.kind), k = Creature.size(c.kind), far = SIMD2(Float(screen.frame.width / k), Float(screen.frame.height / k)) - at
        c.step(Float(dt), .init(at: at, pressed: NSEvent.pressedMouseButtons != 0, waiting: waiting || now < pretend, text: text, room: SIMD2(far.x < 80 ? -1 : 1, far.y < 80 ? -1 : 1)))
        creature = c
        // Quick while the hand moves, calm while it only breathes.
        link.preferredFrameRateRange = c.idle > 1.5 ? CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30) : CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        let spot = CGPoint(x: CGFloat(c.body.x) * k, y: screen.frame.height - CGFloat(c.body.y) * k)
        painter.draw(c, on: layer) { layer.position = spot }
        drawn += 1
        if c.still { link.isPaused = true }
    }
}
