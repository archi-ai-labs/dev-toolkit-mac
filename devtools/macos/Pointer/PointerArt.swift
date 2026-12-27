import CoreGraphics
import Foundation

/// The pointers after the buddy's characters. Drawn in points with y pointing down, the size macOS draws its own at,
/// so every resolution is drawn anew and stays sharp when the pointer is made larger.
/// A dark line and a white rim around it keep the shape readable on any background, as on Apple's own pointers.
enum PointerArt {
    enum Look: String, CaseIterable { case screen, cat, ghost }

    /// Unusual on purpose: no pointer of macOS has these sizes, which is how PointerKeeper knows our art from an original.
    static func canvas(_ role: PointerRole) -> CGSize { role == .arrow ? CGSize(width: 29, height: 37) : CGSize(width: 29, height: 33) }
    static let tip = CGPoint(x: 5, y: 5)          // of the arrow
    static let finger = CGPoint(x: 12, y: 5)      // the end of the pointing finger
    static let scales: [CGFloat] = [1, 2, 5, 10]  // the four that macOS keeps for its arrow

    /// One blink in `blinkFrames` frames. Only the two everyday resolutions, or the frames would take many megabytes.
    static let blinkFrames = 24, blinkSeconds = 0.15

    static func pointer(_ role: PointerRole, _ look: Look, blinks: Bool = false) -> PointerImage {
        let frames = blinks ? blinkFrames : 1
        return PointerImage(size: canvas(role), hot: role == .arrow ? tip : finger, frames: frames, seconds: blinks ? blinkSeconds : 0,
                            images: (blinks ? [1, 2] : scales).compactMap { picture(role, look, scale: $0, frames: frames) })
    }

    /// How open the eyes are: closed for one frame, half on either side.
    static func open(_ frame: Int, of frames: Int) -> CGFloat {
        if frames < 2 { return 1 }
        switch frame { case frames - 2: return 0.12; case frames - 3, frames - 1: return 0.5; default: return 1 }
    }

    static func picture(_ role: PointerRole, _ look: Look, scale: CGFloat, frames: Int = 1) -> CGImage? {
        let size = canvas(role), w = Int(size.width * scale), h = Int(size.height * scale)
        guard let c = CGContext(data: nil, width: w, height: h * frames, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h * frames)); c.scaleBy(x: scale, y: -scale)
        for i in 0..<frames {
            c.saveGState()
            c.translateBy(x: 0, y: size.height * CGFloat(i)); c.clip(to: CGRect(origin: .zero, size: size))
            let pen = BuddyPen(c: c), open = open(i, of: frames)
            if role == .arrow { arrow(pen, look, open, scale) } else { hand(pen, look, open, scale) }
            c.restoreGState()
        }
        return c.makeImage()
    }

    // MARK: Colours

    private struct Coat { var top: Int, bottom: Int, line: Int, limbTop: Int, limbBottom: Int }
    private static func coat(_ look: Look) -> Coat {
        switch look {
        case .screen: Coat(top: 0xFFF1DA, bottom: 0xF3D3A7, line: 0x4A2A18, limbTop: 0xFF8A5C, limbBottom: 0xE2491F)
        case .cat: Coat(top: 0xFFC98A, bottom: 0xF0923F, line: 0x4A2410, limbTop: 0xFFB866, limbBottom: 0xE5822E)
        case .ghost: Coat(top: 0xFFFFFF, bottom: 0xD8CEF8, line: 0x37305C, limbTop: 0xF1ECFF, limbBottom: 0xC6B9F1)
        }
    }

    // MARK: Shapes

    private static func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    /// The head of the arrow: a straight left side and a 45° right side that meet exactly at the tip.
    private static let head: CGPath = {
        let p = CGMutablePath()
        p.move(to: tip)
        p.addArc(tangent1End: at(17.4, 17.4), tangent2End: at(12, 17.6), radius: 1)
        p.addQuadCurve(to: at(9.2, 18.4), control: at(11, 17.5))
        p.addArc(tangent1End: at(5, 22), tangent2End: tip, radius: 1)
        p.closeSubpath()
        return p
    }()

    private static func tail(_ look: Look) -> CGPath {
        switch look {
        case .screen: BuddyPen.stroke(at(10.2, 16.5), at(11, 18.5), at(11.9, 20.8), at(12.8, 23), (3.4, 3.4, 3.5))   // its orange leg
        case .cat: BuddyPen.stroke(at(9.8, 16.5), at(10.4, 23.8), at(15.4, 27), at(18.6, 23), (3.4, 3.2, 2.4))   // curls up
        case .ghost: BuddyPen.stroke(at(10, 15.5), at(10.4, 20.5), at(14.4, 20), at(14.2, 24.6), (5, 3.8, 1.2))      // the end of a sheet
        }
    }

    private static let mitten: CGPath = {
        let finger = BuddyPen.box(9.7, 5, 4.6, 17, 2.3), palm = BuddyPen.box(9.7, 14.6, 12.6, 11.4, 4.6)
        let knuckles = BuddyPen.box(13.5, 12.6, 4.8, 8, 2.4).union(BuddyPen.box(17.6, 13.5, 4.7, 8, 2.35))
        let thumb = BuddyPen.stroke(at(12, 23), at(9.4, 21.6), at(8, 19.4), at(7.2, 17.6), (4.6, 4, 3.5))
        return finger.union(palm).union(knuckles).union(thumb)
    }()
    private static func cuff(_ look: Look) -> CGPath {
        switch look {
        case .screen: BuddyPen.box(10.8, 24.2, 10.4, 4.2, 1.6)
        case .cat: BuddyPen.box(11.6, 22, 8.8, 6.2, 2.6)
        case .ghost: BuddyPen.path("M10.2 22L21.8 22Q21.8 26 22.8 28.8Q20.6 29.4 19.2 27.4Q17.6 30 16 27.6Q14.2 30 12.8 27.4Q11.4 29.2 9.4 28.6Q10.4 26 10.2 22Z")
        }
    }

    // MARK: Drawing

    /// White rim, dark line and a soft shadow behind the whole shape, then nothing of them shows inside it.
    private static func rim(_ pen: BuddyPen, _ shape: CGPath, _ line: Int, _ scale: CGFloat) {
        let c = pen.c
        c.setLineJoin(.round); c.setLineCap(.round)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -0.8 * scale), blur: 2 * scale, color: BuddyPen.rgb(0, 0.35))   // in pixels
        c.setStrokeColor(BuddyPen.rgb(0xFFFFFF)); c.setLineWidth(3.2); c.addPath(shape); c.strokePath()
        c.restoreGState()
        c.setStrokeColor(BuddyPen.rgb(line)); c.setLineWidth(1.7); c.addPath(shape); c.strokePath()
        pen.fill(shape, BuddyPen.rgb(line))
    }

    private static func eyes(_ pen: BuddyPen, _ look: Look, _ a: CGPoint, _ b: CGPoint, _ open: CGFloat) {
        let colour = BuddyPen.rgb(look == .screen ? 0x7DFFB5 : look == .cat ? 0x3A2214 : 0x2A2A4E)
        for e in [a, b] {
            pen.fill(BuddyPen.oval(e.x, e.y, 1, max(1.4 * open, 0.35)), colour)
            if look != .screen, open > 0.4 { pen.fill(BuddyPen.oval(e.x - 0.25, e.y - 0.5 * open, 0.35, 0.4 * open), BuddyPen.rgb(0xFFFFFF, 0.9)) }
        }
    }

    private static func arrow(_ pen: BuddyPen, _ look: Look, _ open: CGFloat, _ scale: CGFloat) {
        let coat = coat(look), tail = tail(look)
        rim(pen, head.union(tail), coat.line, scale)
        pen.fade(tail, BuddyPen.rgb(coat.limbTop), BuddyPen.rgb(coat.limbBottom), lean: 0)
        pen.fade(head, BuddyPen.rgb(coat.top), BuddyPen.rgb(coat.bottom))
        switch look {
        case .screen:
            pen.fade(BuddyPen.path("M6.5 9.4Q6.5 8.3 7.3 9.1L14 15.5Q14.7 16.2 13.7 16.2Q10.4 16.1 8.1 17.8L7.3 18.4Q6.5 19 6.5 18Z"), BuddyPen.rgb(0x1D4740), BuddyPen.rgb(0x0C2320))
            eyes(pen, look, at(7.9, 13.9), at(10.6, 14.6), open)
        case .cat:
            pen.inside(head) {
                for y: CGFloat in [9.6, 11.6] { pen.line(at(4.6, y), at(6, y + 0.1), at(7.1, y + 0.8), 0.9, BuddyPen.rgb(0xC9641E, 0.85), ends: 0.4) }
                pen.fill(BuddyPen.oval(9, 17.4, 3, 1.9), BuddyPen.rgb(0xFFF3E2))
            }
            pen.fill(BuddyPen.oval(9.1, 16.2, 0.9, 0.65), BuddyPen.rgb(0xF27A8A))
            pen.inside(tail) { for (x, y) in [(11.8, 22), (14.8, 24.6)] as [(CGFloat, CGFloat)] { pen.line(at(x - 1.4, y + 1.4), at(x, y), at(x + 1.4, y - 1.4), 0.9, BuddyPen.rgb(0xB9551A, 0.8), ends: 0.6) } }
            eyes(pen, look, at(7.3, 14.3), at(11, 14.3), open)
        case .ghost:
            eyes(pen, look, at(7.7, 13.5), at(11, 14), open)
            pen.fill(BuddyPen.oval(9.2, 16.6, 0.65, 0.75), BuddyPen.rgb(0x2A2A4E))
            for x: CGFloat in [6.4, 12.4] { pen.fill(BuddyPen.oval(x, 16, 0.9, 0.55), BuddyPen.rgb(0xFF86B0, 0.75)) }
        }
    }

    private static func hand(_ pen: BuddyPen, _ look: Look, _ open: CGFloat, _ scale: CGFloat) {
        // Drawn a little larger than Apple's hand, so brought down to its size, around the hot spot.
        pen.c.translateBy(x: finger.x, y: finger.y); pen.c.scaleBy(x: 0.88, y: 0.88); pen.c.translateBy(x: -finger.x, y: -finger.y)
        let coat = coat(look), cuff = cuff(look)
        rim(pen, mitten.union(cuff), coat.line, scale)
        let sleeve = look == .screen ? (coat.limbTop, coat.limbBottom) : (coat.bottom, coat.bottom)
        pen.fade(cuff, BuddyPen.rgb(sleeve.0), BuddyPen.rgb(sleeve.1), lean: 0)
        pen.fade(mitten, BuddyPen.rgb(coat.top), BuddyPen.rgb(coat.bottom))
        // Where the folded fingers part.
        for (x, y) in [(14.1, 14.6), (18.0, 15.0)] as [(CGFloat, CGFloat)] { pen.line(at(x, y), at(x, y + 1), at(x, y + 2.2), 0.8, BuddyPen.rgb(coat.line, 0.75), ends: 0.6) }
        switch look {
        case .screen:
            pen.fade(BuddyPen.box(11.3, 17.9, 9.6, 5.6, 1.9), BuddyPen.rgb(0x1D4740), BuddyPen.rgb(0x0C2320))
            eyes(pen, look, at(14.2, 20.7), at(18, 20.7), open)
        case .cat:
            pen.inside(mitten) {
                pen.fill(BuddyPen.oval(12, 5.4, 3, 3), BuddyPen.rgb(0xFFF3E2))
                pen.fill(BuddyPen.oval(16.2, 23.4, 3.2, 1.9), BuddyPen.rgb(0xFFF3E2))
            }
            pen.fill(BuddyPen.oval(16.2, 22.4, 0.9, 0.65), BuddyPen.rgb(0xF27A8A))
            eyes(pen, look, at(13.9, 20.3), at(18.5, 20.3), open)
        case .ghost:
            eyes(pen, look, at(14.2, 19.8), at(18.2, 19.8), open)
            pen.fill(BuddyPen.oval(16.2, 22.6, 0.65, 0.75), BuddyPen.rgb(0x2A2A4E))
            for x: CGFloat in [12.5, 19.9] { pen.fill(BuddyPen.oval(x, 22, 0.9, 0.55), BuddyPen.rgb(0xFF86B0, 0.75)) }
        }
    }

    // MARK: To look at

    /// Every look on light, grey and dark: at the real size (`scale` pixels per point) and four times as large.
    static func sheet(scale: CGFloat = 2) -> CGImage? {
        let cell = CGSize(width: 250, height: 170), rows = Look.allCases.count, grounds = [0xFFFFFF, 0x8E8E93, 0x1C1C1E]
        guard let c = CGContext(data: nil, width: Int(cell.width * 3 * scale), height: Int(cell.height * CGFloat(rows) * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: scale, y: scale); c.interpolationQuality = .none
        for (row, look) in Look.allCases.enumerated() {
            for (column, ground) in grounds.enumerated() {
                let o = CGPoint(x: CGFloat(column) * cell.width, y: CGFloat(rows - 1 - row) * cell.height)
                c.setFillColor(BuddyPen.rgb(ground)); c.fill(CGRect(origin: o, size: cell))
                for (i, role) in PointerRole.allCases.enumerated() {
                    let s = canvas(role), x = o.x + CGFloat(i) * 122 + 6
                    if let small = picture(role, look, scale: scale) { c.draw(small, in: CGRect(x: x + 40, y: o.y + 132 - 0, width: s.width, height: s.height)) }
                    if let large = picture(role, look, scale: scale * 3.5) { c.draw(large, in: CGRect(x: x, y: o.y + 2, width: s.width * 3.5, height: s.height * 3.5)) }
                }
            }
        }
        return c.makeImage()
    }
}
