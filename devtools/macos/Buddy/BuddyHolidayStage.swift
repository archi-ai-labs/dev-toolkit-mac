import AppKit

/// Puts a holiday scene on the screen: a window of its own over the buddy's, bigger than it, that clicks go through. The
/// pictures are drawn once when they first appear and then only moved. Exists only while a scene plays.
@MainActor final class HolidayStage {
    let scene: HolidayScene
    /// With Reduce Motion: one picture that stays a while instead of a scene.
    let still: Bool
    private let room: HolidayRoom, look: BuddyLook, gift: Int, zoom: CGFloat, scale: CGFloat, began: Double
    private let panel = BuddyPanel(), root = CALayer()
    private var layers: [CALayer] = [], shown: [HolidayArt?] = [], pictures: [HolidayArt: CGImage] = [:], arm: (CGPoint, Double)?
    /// The frame on the screen now.
    private(set) var frame: HolidayFrame
    var side: CGFloat { room.side }
    /// Around the buddy's window, in its own large size's points.
    private static let margin = CGSize(width: 68, height: 60)

    /// Where the window of a scene goes for a buddy standing at `buddy`.
    static func frame(_ buddy: CGRect, zoom: CGFloat) -> CGRect { buddy.insetBy(dx: -margin.width * zoom, dy: -margin.height * zoom) }

    init(_ scene: HolidayScene, over window: NSWindow, look: BuddyLook, zoom: CGFloat, gift: Int, avoid: CGRect?, room given: HolidayRoom? = nil, still: Bool, now: Double) {
        self.scene = scene; self.look = look; self.zoom = zoom; self.gift = gift; self.still = still; began = now
        let area = window.screen?.visibleFrame ?? window.frame
        room = given ?? HolidayRoom.around(window.frame, area: area, avoid: avoid, zoom: zoom)
        scale = window.backingScaleFactor
        frame = HolidayShow.frame(scene, still ? scene.still : 0, room: room, look: look, gift: gift)
        let f = Self.frame(window.frame, zoom: zoom), view = NSView(frame: CGRect(origin: .zero, size: f.size))
        view.wantsLayer = true
        panel.contentView = view
        panel.ignoresMouseEvents = true
        panel.setAccessibilityElement(false)
        panel.setFrame(f, display: false)
        root.anchorPoint = .zero; root.bounds = CGRect(origin: .zero, size: f.size)
        // From here on everything is in the points of the large buddy's window.
        root.sublayerTransform = CATransform3DConcat(CATransform3DMakeTranslation(Self.margin.width, Self.margin.height, 0), CATransform3DMakeScale(zoom, zoom, 1))
        view.layer?.addSublayer(root)
        apply()
        if still {
            let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.toValue = 1; a.duration = 0.3
            root.add(a, forKey: "in")
        }
        panel.order(.above, relativeTo: window.windowNumber)
    }

    /// Moves on to this moment. False when the scene is over.
    func step(_ now: Double) -> Bool {
        let t = now - began
        if still { return t < HolidayScene.stillFor }
        guard t < scene.length else { return false }
        frame = HolidayShow.frame(scene, t, room: room, look: look, gift: gift)
        apply()
        return true
    }

    /// Everything is gone at once.
    func close() { panel.orderOut(nil); panel.close(); root.sublayers = nil; layers = []; pictures = [:] }

    private func apply() {
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        while layers.count < frame.sprites.count {
            let l = CALayer(); l.contentsGravity = .resize; root.addSublayer(l); layers.append(l); shown.append(nil)
        }
        for (i, l) in layers.enumerated() {
            guard i < frame.sprites.count else { if !l.isHidden { l.isHidden = true }; continue }
            let s = frame.sprites[i]
            if s.art == .arm {
                l.isHidden = frame.reach <= 0.02
                guard !l.isHidden else { continue }
                if shown[i] != .arm { shown[i] = .arm; l.transform = CATransform3DIdentity; l.anchorPoint = CGPoint(x: 0.5, y: 0.5); l.frame = HolidayArt.armFrame; l.opacity = 1; arm = nil }
                if arm.map({ $0.0 != frame.hand || $0.1 != frame.reach }) ?? true {
                    arm = (frame.hand, frame.reach)
                    l.contents = HolidayArt.arm(look, side: room.side, frame.hand, frame.reach, scale: scale * zoom)
                }
                continue
            }
            if shown[i] != s.art {
                shown[i] = s.art
                let b = s.art.box
                l.bounds = CGRect(origin: .zero, size: b.size)
                l.anchorPoint = CGPoint(x: -b.minX / b.width, y: b.maxY / b.height)
                l.contents = picture(s.art)
            }
            l.isHidden = false; l.opacity = Float(s.alpha)
            l.position = BuddyArt.place(CGPoint(x: s.x, y: s.y))
            l.transform = CATransform3DScale(CATransform3DMakeRotation(-s.turn * .pi / 180, 0, 0, 1), s.sx * BuddyArt.zoom, s.sy * BuddyArt.zoom, 1)
        }
    }

    private func picture(_ art: HolidayArt) -> CGImage? {
        if let p = pictures[art] { return p }
        // A little sharper than needed: things grow past their size as they pop up.
        let p = art.picture(scale: scale * zoom * BuddyArt.zoom * 1.15)
        pictures[art] = p
        return p
    }
}
