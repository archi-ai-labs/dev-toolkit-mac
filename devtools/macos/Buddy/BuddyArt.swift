import AppKit

/// Who the buddy is and in which colours.
struct BuddyLook: Hashable {
    var character = BuddyCharacter.screen
    /// Which of the character's `turns`; 0 is how the character was drawn.
    var tint = 0
}

/// How big it stands on the screen. `large` is how the characters were drawn.
enum BuddySize: String, CaseIterable {
    case large, medium, small, tiny
    var name: String { switch self { case .large: L("Large", "To"); case .medium: L("Medium", "Vừa"); case .small: L("Small", "Nhỏ"); case .tiny: L("Tiny", "Tí hon") } }
    /// Quarters, so that the window comes out in whole points.
    var zoom: CGFloat { switch self { case .large: 1; case .medium: 0.75; case .small: 0.5; case .tiny: 0.25 } }
    var window: CGSize { CGSize(width: BuddyArt.size.width * zoom, height: BuddyArt.size.height * zoom) }
}

/// Draws the buddy. Each character has its own body, eyes and manners; moods and the pointer move them all the same way.
/// The body is kept as a picture and drawn again only while the pose changes; the face is drawn while it moves.
enum BuddyArt {
    static let size = CGSize(width: 164, height: 168)
    /// The 200 × 200 canvas inside the window, with room left for the shadow, jumps and floating.
    static let zoom: CGFloat = 0.77
    private static let corner = CGPoint(x: 5, y: 7)
    /// The middle of the body, to tell how near the pointer is.
    static let middle = CGPoint(x: 82, y: 82)
    /// How far the gaze may travel, in points.
    static let reach = CGSize(width: 7.5, height: 6.5)
    /// Every character comes in this many colours.
    static let tints = 0..<4

    /// From the canvas to the window (y up).
    static func place(_ p: CGPoint) -> CGPoint { CGPoint(x: corner.x + p.x * zoom, y: size.height - corner.y - p.y * zoom) }

    /// The canvas in a picture of `part` of the window, `scale` pixels a point.
    private static func canvas(_ part: CGRect, _ scale: CGFloat) -> CGAffineTransform {
        CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: corner.x - part.minX, y: size.height - corner.y - part.minY).scaledBy(x: zoom, y: -zoom)
    }
    /// A solid character for the screen, made and kept by the graphics processor. nil: draw it as a `picture`.
    static func film(_ film: Buddy3D.Film, scale: CGFloat, _ look: BuddyLook, part: CGRect, _ mood: Mood, _ p: FaceParams, _ gaze: [CGVector], _ blink: Double, _ beat: Double) -> IOSurface? {
        let who = look.character
        guard p.rest <= 0.4, let model = Buddy3D.model(who) else { return nil }   // asleep, its Zs are drawn over it
        let (p, gaze) = who.mannered(mood, p, gaze, beat)
        return model.film(film, Int(part.width * scale), Int(part.height * scale), at: canvas(part, scale), scale: scale, turn: who.turns[look.tint], who, mood, p, gaze, blink, beat)
    }

    /// `part`: only this piece of the window, in points.
    static func picture(scale: CGFloat, _ look: BuddyLook, shadow: Bool = false, part: CGRect = CGRect(origin: .zero, size: size), _ draw: (BuddyPen) -> Void) -> CGImage? {
        let c = CGContext(data: nil, width: Int(part.width * scale), height: Int(part.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)   // the screen's own layout
        guard let c else { return nil }
        c.concatenate(canvas(part, scale))
        // A small dark shadow keeps light characters visible on a light wallpaper. Its size is in pixels.
        if shadow { c.setShadow(offset: CGSize(width: 0, height: -1.5 * scale), blur: 5 * scale, color: BuddyPen.rgb(0x000000, 0.28)); c.beginTransparencyLayer(auxiliaryInfo: nil) }
        draw(BuddyPen(c: c, turn: look.character.turns[look.tint]))
        if shadow { c.endTransparencyLayer() }
        return c.makeImage()
    }

    /// The whole character in one mood, for the menu.
    static func portrait(_ look: BuddyLook, _ mood: Mood = .bored, gaze: CGVector = .zero, beat: Double = 0, scale: CGFloat = 1) -> CGImage? {
        let p = look.character.face(mood).alive(mood, beat)
        return picture(scale: scale, look, shadow: true) { pen in
            // On the bar, the bar stays and the rest hangs below it, as in the window.
            if p.bar > 0.02, p.ledge < 0.5 { look.character.drawBar(pen, p) }
            pen.c.saveGState(); pen.c.translateBy(x: 0, y: CGFloat(BuddyCharacter.hang(p)))
            look.character.drawBehind(pen); look.character.drawWhole(pen, mood, p, [gaze, gaze], 0, beat)
            look.character.drawProps(pen, p, beat)
            pen.c.restoreGState()
        }
    }

    /// The hat as drawn; `hatBrim` is the middle of its brim, where it rests on the head.
    static let hatSize = CGSize(width: 34, height: 30), hatBrim = CGPoint(x: 17, y: 6)

    /// The day's hat, drawn in its own small picture (y up).
    static func hat(_ day: BuddyDay, _ s: CGSize, scale: CGFloat) -> CGImage? {
        guard let c = CGContext(data: nil, width: Int(s.width * scale), height: Int(s.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.scaleBy(x: scale * s.width / hatSize.width, y: scale * s.height / hatSize.height)   // drawn on 34 × 30, at any size
        c.setShadow(offset: CGSize(width: 0, height: -1), blur: 2, color: BuddyPen.rgb(0x000000, 0.25))
        func fill(_ hex: Int, _ path: CGPath) { c.addPath(path); c.setFillColor(BuddyPen.rgb(hex, 1)); c.fillPath() }
        switch day {
        case .christmas:
            // A red cap leaning right, a white brim and a white bobble.
            let cone = CGMutablePath(); cone.move(to: CGPoint(x: 5, y: 7)); cone.addQuadCurve(to: CGPoint(x: 30, y: 21), control: CGPoint(x: 14, y: 30)); cone.addLine(to: CGPoint(x: 29, y: 7)); cone.closeSubpath()
            fill(0xD8302F, cone)
            fill(0xF6F3EE, CGPath(roundedRect: CGRect(x: 2, y: 2, width: 30, height: 8), cornerWidth: 4, cornerHeight: 4, transform: nil))
            fill(0xF6F3EE, CGPath(ellipseIn: CGRect(x: 26.5, y: 16.5, width: 7, height: 7), transform: nil))
        case .newYear:
            // A striped party hat.
            let cone = CGMutablePath(); cone.move(to: CGPoint(x: 8, y: 3)); cone.addLine(to: CGPoint(x: 17, y: 26)); cone.addLine(to: CGPoint(x: 26, y: 3)); cone.closeSubpath()
            fill(0x3F7DE8, cone)
            c.saveGState(); c.addPath(cone); c.clip(); c.setShadow(offset: .zero, blur: 0)
            for y in stride(from: 6.0, to: 26, by: 7) { fill(0xF4C430, CGPath(rect: CGRect(x: 0, y: y, width: 34, height: 3), transform: nil)) }
            c.restoreGState()
            fill(0xF06292, CGPath(ellipseIn: CGRect(x: 13.5, y: 22.5, width: 7, height: 7), transform: nil))
        case .tet:
            // An apricot blossom (hoa mai): five yellow petals and an orange heart.
            for i in 0..<5 {
                let a = Double(i) / 5 * 2 * .pi + .pi / 2
                fill(0xF7C531, CGPath(ellipseIn: CGRect(x: 17 + 6.5 * cos(a) - 5.5, y: 14 + 6.5 * sin(a) - 5.5, width: 11, height: 11), transform: nil))
            }
            fill(0xE8742A, CGPath(ellipseIn: CGRect(x: 13.5, y: 10.5, width: 7, height: 7), transform: nil))
        case .midAutumn:
            // A star lantern (đèn ông sao).
            let star = CGMutablePath()
            for i in 0..<10 {
                let a = Double(i) / 10 * 2 * .pi + .pi / 2, r = i % 2 == 0 ? 13.0 : 5.5
                let p = CGPoint(x: 17 + r * cos(a), y: 14 + r * sin(a))
                i == 0 ? star.move(to: p) : star.addLine(to: p)
            }
            star.closeSubpath()
            fill(0xE53935, star)
            fill(0xFFD54F, CGPath(ellipseIn: CGRect(x: 14, y: 11, width: 6, height: 6), transform: nil))
        }
        return c.makeImage()
    }

    /// The character as layers: what turns by itself, the body, the face.
    final class Layers {
        let root = CALayer()
        var look: BuddyLook { didSet { if look != oldValue { renew() } } }
        private var scale: CGFloat = 2
        private let stage = CALayer(), behind = CALayer(), body = CALayer(), front = CALayer(), props = CALayer(), hat = CALayer()
        /// `figure` holds the character and goes down while it hangs from the bar; `bar` stays where it is.
        private let figure = CALayer(), bar = CALayer()
        /// The small picture by the head (Emote), and which one it shows.
        private let mark = CALayer()
        private(set) var emote: Emote?
        private var emoteToken = 0
        private var barShown = -1.0, hung = 0.0, ledgeShown = false
        /// Room above the window for the hands, which reach up to the bar while the figure hangs lower.
        private static let reach: CGFloat = 16
        /// A hat for the day: sits on the top of whatever character is shown.
        var day: BuddyDay? { didSet { if day != oldValue { dress() } } }
        private var shown: (mood: Mood, params: FaceParams, gaze: [CGVector], blink: Double, beat: Double)
        private var pose: [Double] = [], hold: [Double] = []   // what the body and the hands were last drawn for
        private var whole: (mood: Mood, params: FaceParams, gaze: [CGVector], blink: Double, beat: Double)?   // the same for a solid character
        private var outline: CGImage?, film = Buddy3D.Film(), filmed: IOSurface?

        init(_ look: BuddyLook = BuddyLook()) {
            self.look = look
            shown = (.bored, look.character.face(.bored), [.zero, .zero], 0, 0)
            root.bounds = CGRect(origin: .zero, size: BuddyArt.size); root.anchorPoint = .zero
            stage.frame = root.bounds
            root.addSublayer(stage)
            for l in [body, front, props, figure, bar] { l.frame = root.bounds }
            // Turns around the middle of the canvas.
            let hub = BuddyArt.place(CGPoint(x: 100, y: 100))
            behind.bounds = root.bounds
            behind.anchorPoint = CGPoint(x: hub.x / BuddyArt.size.width, y: hub.y / BuddyArt.size.height); behind.position = hub
            for l in [behind, body, front, props, hat] { figure.addSublayer(l) }
            stage.addSublayer(bar); stage.addSublayer(figure)
            mark.bounds = CGRect(x: 0, y: 0, width: Emote.shown, height: Emote.shown)
            root.addSublayer(mark)
            renew()
        }

        func rescale(_ scale: CGFloat) { if scale != self.scale { self.scale = scale; renew() } }

        private func renew() {
            pose = []; hold = []; barShown = -1; whole = nil
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let look = look
            behind.contents = look.character == .sun ? picture(scale: scale, look, shadow: true) { look.character.drawBehind($0) } : nil
            CATransaction.commit()
            stir(false); stir(true)
            show(shown.mood, shown.params, gaze: shown.gaze, blink: shown.blink, beat: shown.beat)
            dress()   // the hat depends on who it is and the screen's scale, not on the pose
            if let e = emote { CATransaction.begin(); CATransaction.setDisableActions(true); mark.contentsScale = scale; mark.contents = Emote.picture(e, scale: scale); mark.bounds.size = CGSize(width: e.points, height: e.points); mark.position = spot(e); CATransaction.commit() }
        }

        func show(_ mood: Mood, _ p: FaceParams, gaze: [CGVector], blink: Double, beat: Double = 0) {
            shown = (mood, p, gaze, blink, beat)
            let look = look
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let now = [p.arms, p.rest, p.held, p.flail, p.kick, p.walk, p.stride, p.bar, p.lift, BuddyCharacter.busy(p, left: true) ? 1 : 0, BuddyCharacter.busy(p, left: false) ? 1 : 0]
            // A solid character is drawn whole, for any change: its head turns with its eyes.
            let solid = look.character.solid, moved = solid && !(whole.map { $0 == (mood, p, gaze, blink, beat) } ?? false)
            if solid ? moved : pose != now {
                pose = now; whole = solid ? (mood, p, gaze, blink, beat) : nil
                // On the bar the hands are above the window, and come into view as the figure hangs lower.
                let part = CGRect(x: 0, y: 0, width: BuddyArt.size.width, height: BuddyArt.size.height + (p.bar > 0.02 ? Self.reach : 0))
                if body.frame != part { body.frame = part }
                let made = solid ? BuddyArt.film(film, scale: scale, look, part: part, mood, p, gaze, blink, beat) : nil
                let drawn = made != nil ? nil : picture(scale: scale, look, shadow: true, part: part) { solid ? look.character.drawWhole($0, mood, p, gaze, blink, beat) : look.character.drawBody($0, p) }
                body.contents = made ?? drawn
                // What a click may land on: the body as it stands, in the window's own size.
                if p.bar <= 0.02 { outline = drawn; filmed = made }
            }
            // Awake, only the piece with the face is drawn: it goes to the window server on every frame.
            let part = p.rest > 0 ? root.bounds : look.character.faceFrame
            if front.frame != part { front.frame = part }
            // Turned away (sulking): the face slides to one side and narrows, and is gone when the back is to you.
            let away = CGFloat(max(0, min(1, p.away)))
            front.opacity = Float(max(0, min(1, (1 - away) * 3.2)))
            front.transform = away < 0.005 ? CATransform3DIdentity : CATransform3DScale(CATransform3DMakeTranslation(-away * 30, 0, 0), 1 - away * 0.5, 1, 1)
            front.contents = away > 0.95 || solid ? nil : picture(scale: scale, look, part: part) { look.character.drawFace($0, mood, p, gaze, blink) }
            let held = [p.book, p.scratch, p.ear, beat, p.bar, p.lift, p.glass, p.sip]
            if BuddyCharacter.busy(p, left: false) {
                if hold != held {
                    hold = held
                    props.contents = picture(scale: scale, look, shadow: true) { look.character.drawProps($0, p, beat) }
                }
            } else if !hold.isEmpty { hold = []; props.contents = nil }
            if p.bar != barShown || (p.ledge > 0.5) != ledgeShown {
                ledgeShown = p.ledge > 0.5
                barShown = p.bar
                bar.contents = p.bar > 0.02 && p.ledge < 0.5 ? picture(scale: scale, look, shadow: true) { look.character.drawBar($0, p) } : nil
            }
            let down = BuddyCharacter.hang(p) * Double(BuddyArt.zoom)
            if down != hung { hung = down; figure.transform = CATransform3DMakeTranslation(0, -CGFloat(down), 0) }
            CATransaction.commit()
        }

        /// Puts the day's hat on the character's own spot for it: where it rests, how big, and how it leans.
        private func dress() {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            guard let day else { hat.contents = nil; return }
            let spot = look.character.hat, size = CGSize(width: BuddyArt.hatSize.width * spot.scale, height: BuddyArt.hatSize.height * spot.scale)
            hat.transform = CATransform3DIdentity
            hat.bounds = CGRect(origin: .zero, size: size)
            hat.anchorPoint = CGPoint(x: BuddyArt.hatBrim.x / BuddyArt.hatSize.width, y: BuddyArt.hatBrim.y / BuddyArt.hatSize.height)
            hat.position = BuddyArt.place(spot.at)
            hat.transform = CATransform3DMakeRotation(-spot.tilt * .pi / 180, 0, 0, 1)
            hat.contentsScale = scale
            hat.contents = BuddyArt.hat(day, size, scale: scale)
        }

        /// The sun's rays turn and the ghost floats. The window server does it, and only while the buddy is awake.
        private var stirring = false
        /// Quiet mode: breathing only. Changing it starts the motion again.
        var calm = false { didSet { if calm != oldValue, stirring { stir(false); stir(true) } } }
        func stir(_ on: Bool) {
            guard on != stirring else { return }
            stirring = on
            // Drawn less because of the Mac: it comes to rest from where it is instead of jumping there.
            let from = !on && Ease.now > .full ? stage.presentation()?.transform : nil, turned = from == nil ? nil : behind.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double
            stage.removeAnimation(forKey: "rest"); stage.removeAnimation(forKey: "float"); stage.removeAnimation(forKey: "bounce"); behind.removeAnimation(forKey: "turn")
            if let from {
                let a = CABasicAnimation(keyPath: "transform"); a.fromValue = NSValue(caTransform3D: from); a.toValue = NSValue(caTransform3D: stage.transform)
                a.duration = 0.5; a.timingFunction = CAMediaTimingFunction(name: .easeOut); stage.add(a, forKey: "rest")
            }
            // The sun's rays stay where they are; they turn on from there.
            if let turned, look.character == .sun { CATransaction.begin(); CATransaction.setDisableActions(true); behind.setValue(turned, forKeyPath: "transform.rotation.z"); CATransaction.commit() }
            guard on else { return }
            if look.character != .ghost {
                // Squashes and stretches around its feet, so they stay on the ground.
                let feet = 14 - stage.bounds.height * stage.anchorPoint.y
                let a = CAKeyframeAnimation(keyPath: "transform")
                let steady = look.character == .archi
                let keys = calm ? IdleBounce.calmKeys : steady ? IdleBounce.steadyKeys : IdleBounce.keys
                let period = calm ? IdleBounce.calmPeriod : steady ? IdleBounce.steadyPeriod : IdleBounce.period
                a.values = keys.map { k in
                    var m = CATransform3DMakeTranslation(0, feet + k.up, 0)
                    m = CATransform3DScale(m, 1 - k.squash * 0.5, 1 + k.squash, 1)
                    return NSValue(caTransform3D: CATransform3DTranslate(m, 0, -feet, 0))
                }
                a.keyTimes = keys.map { NSNumber(value: $0.t / period) }
                a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: keys.count - 1)
                a.duration = period; a.repeatCount = .infinity
                a.beginTime = CACurrentMediaTime() + Double.random(in: 0...2)   // two buddies, or a restart, are not in step
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                stage.add(a, forKey: "bounce")
            }
            if look.character == .sun {
                let a = CABasicAnimation(keyPath: "transform.rotation.z")
                let at = behind.value(forKeyPath: "transform.rotation.z") as? Double ?? 0
                a.fromValue = at; a.toValue = at - 2 * Double.pi; a.duration = 48; a.repeatCount = .infinity
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
                behind.add(a, forKey: "turn")
            }
            if look.character == .ghost {
                let a = CABasicAnimation(keyPath: "transform.translation.y")
                a.fromValue = -2; a.toValue = 4; a.duration = 1.9; a.autoreverses = true; a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.timeOffset = 0.76   // where it passes its resting place, so it starts without a step
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                stage.add(a, forKey: "float")
            }
        }

        /// Where an emote sits for this character, in the window (y up): over the head, beside it, or by the cheek. Kept
        /// inside the window.
        func spot(_ e: Emote) -> CGPoint {
            let who = look.character, half = e.points / 2
            let p: CGPoint = switch e.spot {
            case .crown: { let a = BuddyArt.place(CGPoint(x: 100, y: who.hat.at.y + 24)); return a }()
            case .top: { let a = BuddyArt.place(CGPoint(x: 100, y: who.hat.at.y)); return CGPoint(x: a.x, y: a.y + 12) }()
            case .side: { let a = BuddyArt.place(who.hat.at); return CGPoint(x: a.x + 18, y: a.y + 4) }()
            case .cheek: { let a = BuddyArt.place(who.eyes[1]); return CGPoint(x: a.x + 20, y: a.y - 6) }()
            }
            return CGPoint(x: min(max(p.x, half + 2), BuddyArt.size.width - half - 2), y: min(max(p.y, half + 2), BuddyArt.size.height - half - 2))
        }

        /// Shows an emote, or takes it away (nil). One that does not last goes by itself after `Emote.life`.
        /// `still` (Reduce Motion): it only fades in and out.
        func show(emote e: Emote?, still: Bool) {
            emoteToken += 1
            let token = emoteToken
            mark.removeAllAnimations()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            emote = e
            guard let e else { mark.contents = nil; CATransaction.commit(); return }
            mark.contentsScale = scale
            mark.contents = Emote.picture(e, scale: scale)
            mark.bounds.size = CGSize(width: e.points, height: e.points)
            mark.position = spot(e)
            mark.opacity = 1
            CATransaction.commit()
            let start = CACurrentMediaTime()
            let fadeIn = CABasicAnimation(keyPath: "opacity"); fadeIn.fromValue = 0; fadeIn.toValue = 1; fadeIn.duration = 0.18
            mark.add(fadeIn, forKey: "in")
            if !still {
                let pop = CAKeyframeAnimation(keyPath: "transform.scale")
                pop.values = [0.25, 1.18, 0.94, 1]; pop.keyTimes = [0, 0.55, 0.8, 1]; pop.duration = 0.32
                mark.add(pop, forKey: "pop")
                let a: CAAnimation
                switch e.motion {
                case .rise, .fall:
                    let m = CABasicAnimation(keyPath: "transform.translation.y")
                    m.fromValue = 0; m.toValue = e.motion == .rise ? 11 : -9; m.duration = Emote.life; m.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    m.fillMode = .forwards; m.isRemovedOnCompletion = false; a = m
                case .pulse:
                    let m = CABasicAnimation(keyPath: "transform.scale"); m.fromValue = 1; m.toValue = 1.16; m.duration = 0.28; m.autoreverses = true; m.repeatCount = .infinity
                    m.beginTime = start + 0.32; a = m
                case .shake:
                    let m = CAKeyframeAnimation(keyPath: "transform.translation.x"); m.values = [0, -2.2, 2.2, -1.4, 1.4, 0]; m.duration = 0.32; m.repeatCount = .infinity; a = m
                case .spin:
                    let m = CABasicAnimation(keyPath: "transform.rotation.z"); m.fromValue = 0; m.toValue = -2 * Double.pi; m.duration = 1.1; m.repeatCount = .infinity; a = m
                case .twinkle:
                    let m = CABasicAnimation(keyPath: "transform.scale"); m.fromValue = 1; m.toValue = 0.82; m.duration = 0.26; m.autoreverses = true; m.repeatCount = .infinity
                    m.beginTime = start + 0.32; a = m
                case .bob:
                    let m = CABasicAnimation(keyPath: "transform.translation.y"); m.fromValue = -1.5; m.toValue = 2.5; m.duration = 0.9; m.autoreverses = true; m.repeatCount = .infinity
                    m.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut); a = m
                case .jump:
                    let m = CAKeyframeAnimation(keyPath: "transform.translation.y"); m.values = [0, 7, 0, 3, 0]; m.keyTimes = [0, 0.3, 0.55, 0.75, 1]; m.duration = 0.6; a = m
                }
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                mark.add(a, forKey: "move")
            }
            guard !e.lasts else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + Emote.life) { [weak self] in
                guard let self, self.emoteToken == token else { return }
                self.fadeEmote()
            }
        }

        /// Takes the emote away softly.
        func fadeEmote() {
            guard emote != nil else { return }
            emoteToken += 1
            let token = emoteToken
            let out = CABasicAnimation(keyPath: "opacity"); out.fromValue = 1; out.toValue = 0; out.duration = 0.25
            mark.add(out, forKey: "out")
            CATransaction.begin(); CATransaction.setDisableActions(true); mark.opacity = 0; CATransaction.commit()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { [weak self] in
                guard let self, self.emoteToken == token else { return }
                self.show(emote: nil, still: true)
            }
        }

        /// Munching through a biscuit: whole, bitten, bitten, crumbs, over `seconds`.
        func munch(_ seconds: Double, still: Bool) {
            show(emote: .cookie(bites: 0), still: still)
            let frames = (0...3).compactMap { Emote.picture(.cookie(bites: $0), scale: scale) }
            let a = CAKeyframeAnimation(keyPath: "contents"); a.values = frames; a.calculationMode = .discrete; a.duration = seconds
            a.fillMode = .forwards; a.isRemovedOnCompletion = false
            mark.add(a, forKey: "munch")
        }

        /// Whether there is something of the body at this point of the window.
        func covers(_ p: CGPoint) -> Bool {
            guard CGRect(origin: .zero, size: BuddyArt.size).contains(p) else { return false }
            if let filmed {
                filmed.lock(options: .readOnly, seed: nil); defer { filmed.unlock(options: .readOnly, seed: nil) }
                let x = min(filmed.width - 1, Int(p.x * scale)), y = min(filmed.height - 1, max(0, Int((BuddyArt.size.height - p.y) * scale)))
                return filmed.baseAddress.load(fromByteOffset: y * filmed.bytesPerRow + x * 4 + 3, as: UInt8.self) > 110
            }
            guard let outline else { return false }
            var pixel: [UInt8] = [0, 0, 0, 0]
            let c = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.draw(outline, in: CGRect(x: -p.x, y: -p.y, width: BuddyArt.size.width, height: BuddyArt.size.height))
            return pixel[3] > 110   // more than the shadow
        }
    }
}
