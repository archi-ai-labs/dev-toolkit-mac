import AppKit

/// Who the buddy is and in which colours.
struct BuddyLook: Hashable {
    var character = BuddyCharacter.screen
    /// Which of the character's `turns`; 0 is how the character was drawn.
    var tint = 0
}

/// Draws the buddy. Each character has its own body, eyes and manners; moods and the pointer move them all the same way.
/// The body is kept as a picture and drawn again only while the pose changes; the face is drawn while it moves.
enum BuddyArt {
    static let size = CGSize(width: 164, height: 168)
    /// The 200 × 200 canvas inside the window, with room left for the shadow, jumps and floating.
    private static let zoom: CGFloat = 0.77
    private static let corner = CGPoint(x: 5, y: 7)
    /// The middle of the body, to tell how near the pointer is.
    static let middle = CGPoint(x: 82, y: 82)
    /// How far the gaze may travel, in points.
    static let reach = CGSize(width: 7.5, height: 6.5)
    /// Every character comes in this many colours.
    static let tints = 0..<4

    /// From the canvas to the window (y up).
    static func place(_ p: CGPoint) -> CGPoint { CGPoint(x: corner.x + p.x * zoom, y: size.height - corner.y - p.y * zoom) }

    /// `part`: only this piece of the window, in points.
    static func picture(scale: CGFloat, _ look: BuddyLook, shadow: Bool = false, part: CGRect = CGRect(origin: .zero, size: size), _ draw: (BuddyPen) -> Void) -> CGImage? {
        let c = CGContext(data: nil, width: Int(part.width * scale), height: Int(part.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)   // the screen's own layout
        guard let c else { return nil }
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: corner.x - part.minX, y: size.height - corner.y - part.minY); c.scaleBy(x: zoom, y: -zoom)
        // A small dark shadow keeps light characters visible on a light wallpaper. Its size is in pixels.
        if shadow { c.setShadow(offset: CGSize(width: 0, height: -1.5 * scale), blur: 5 * scale, color: BuddyPen.rgb(0x000000, 0.28)); c.beginTransparencyLayer(auxiliaryInfo: nil) }
        draw(BuddyPen(c: c, turn: look.character.turns[look.tint]))
        if shadow { c.endTransparencyLayer() }
        return c.makeImage()
    }

    /// The whole character in one mood, for the menu.
    static func portrait(_ look: BuddyLook, _ mood: Mood = .bored, gaze: CGVector = .zero, beat: Double = 0, scale: CGFloat = 1) -> CGImage? {
        let p = look.character.face(mood).alive(mood, beat)
        return picture(scale: scale, look, shadow: true) {
            look.character.drawBehind($0); look.character.drawBody($0, p); look.character.drawFace($0, mood, p, [gaze, gaze], 0); look.character.drawProps($0, p, beat)
        }
    }

    /// The character as layers: what turns by itself, the body, the face.
    final class Layers {
        let root = CALayer()
        var look: BuddyLook { didSet { if look != oldValue { renew() } } }
        private var scale: CGFloat = 2
        private let stage = CALayer(), behind = CALayer(), body = CALayer(), front = CALayer(), props = CALayer()
        private var shown: (mood: Mood, params: FaceParams, gaze: [CGVector], blink: Double, beat: Double)
        private var pose: [Double] = [], hold: [Double] = []   // what the body and the hands were last drawn for
        private var outline: CGImage?

        init(_ look: BuddyLook = BuddyLook()) {
            self.look = look
            shown = (.bored, look.character.face(.bored), [.zero, .zero], 0, 0)
            root.bounds = CGRect(origin: .zero, size: BuddyArt.size); root.anchorPoint = .zero
            stage.frame = root.bounds
            root.addSublayer(stage)
            for l in [body, front, props] { l.frame = root.bounds }
            // Turns around the middle of the canvas.
            let hub = BuddyArt.place(CGPoint(x: 100, y: 100))
            behind.bounds = root.bounds
            behind.anchorPoint = CGPoint(x: hub.x / BuddyArt.size.width, y: hub.y / BuddyArt.size.height); behind.position = hub
            for l in [behind, body, front, props] { stage.addSublayer(l) }
            renew()
        }

        func rescale(_ scale: CGFloat) { if scale != self.scale { self.scale = scale; renew() } }

        private func renew() {
            pose = []; hold = []
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let look = look
            behind.contents = look.character == .sun ? picture(scale: scale, look, shadow: true) { look.character.drawBehind($0) } : nil
            CATransaction.commit()
            stir(false); stir(true)
            show(shown.mood, shown.params, gaze: shown.gaze, blink: shown.blink, beat: shown.beat)
        }

        func show(_ mood: Mood, _ p: FaceParams, gaze: [CGVector], blink: Double, beat: Double = 0) {
            shown = (mood, p, gaze, blink, beat)
            let look = look
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let now = [p.arms, p.rest, p.held, p.flail, p.kick, BuddyCharacter.busy(p, left: true) ? 1 : 0, BuddyCharacter.busy(p, left: false) ? 1 : 0]
            if pose != now {
                pose = now
                outline = picture(scale: scale, look, shadow: true) { look.character.drawBody($0, p) }
                body.contents = outline
            }
            // Awake, only the piece with the face is drawn: it goes to the window server on every frame.
            let part = p.rest > 0 ? root.bounds : look.character.faceFrame
            if front.frame != part { front.frame = part }
            front.contents = picture(scale: scale, look, part: part) { look.character.drawFace($0, mood, p, gaze, blink) }
            let held = [p.book, p.scratch, p.ear, beat]
            if BuddyCharacter.busy(p, left: false) {
                if hold != held { hold = held; props.contents = picture(scale: scale, look, shadow: true) { look.character.drawProps($0, p, beat) } }
            } else if !hold.isEmpty { hold = []; props.contents = nil }
            CATransaction.commit()
        }

        /// The sun's rays turn and the ghost floats. The window server does it, and only while the buddy is awake.
        private var stirring = false
        func stir(_ on: Bool) {
            guard on != stirring else { return }
            stirring = on
            stage.removeAnimation(forKey: "float"); behind.removeAnimation(forKey: "turn")
            guard on else { return }
            if look.character == .sun {
                let a = CABasicAnimation(keyPath: "transform.rotation.z")
                a.fromValue = 0; a.toValue = -2 * Double.pi; a.duration = 48; a.repeatCount = .infinity
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
                behind.add(a, forKey: "turn")
            }
            if look.character == .ghost {
                let a = CABasicAnimation(keyPath: "transform.translation.y")
                a.fromValue = -2; a.toValue = 4; a.duration = 1.9; a.autoreverses = true; a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                stage.add(a, forKey: "float")
            }
        }

        /// Whether there is something of the body at this point of the window.
        func covers(_ p: CGPoint) -> Bool {
            guard let outline, CGRect(origin: .zero, size: BuddyArt.size).contains(p) else { return false }
            var pixel: [UInt8] = [0, 0, 0, 0]
            let c = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.draw(outline, in: CGRect(x: -p.x, y: -p.y, width: BuddyArt.size.width, height: BuddyArt.size.height))
            return pixel[3] > 110   // more than the shadow
        }
    }
}
