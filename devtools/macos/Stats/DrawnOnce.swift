import AppKit

/// Draws something once for each way macOS asks for it, and gives back the same pixels after that. One change of the item in the
/// menu bar is asked for about three times: for the button, for the picture the bar shows, and for the screen.
///
/// A picture is kept per scale, colour space and appearance, so the bar still follows light, dark, more contrast and another screen.
/// It lives as long as the NSImage that holds it. Where the pixels would not land one on one, it is drawn directly.
final class DrawnOnce: @unchecked Sendable {
    private struct Way: Equatable {
        let appearance: NSAppearance.Name?, scale: CGFloat, space: CGColorSpace?, bits: Int, info: UInt32
    }
    private var kept: [(way: Way, picture: CGImage)] = []
    private let lock = NSLock()
    private let follows: Bool
    /// How often it was really drawn. Tests read it.
    private(set) var times = 0

    /// `follows`: its colours follow the appearance. A template has none.
    init(follows: Bool) { self.follows = follows }

    func draw(_ rect: NSRect, _ paint: (NSRect) -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard let c = NSGraphicsContext.current?.cgContext, c.bitsPerComponent > 0, let space = c.colorSpace, Self.lands(c.ctm, rect) else {
            times += 1
            return paint(rect)
        }
        let scale = c.ctm.a, way = Way(appearance: follows ? NSAppearance.currentDrawing().name : nil, scale: scale, space: space, bits: c.bitsPerComponent, info: c.bitmapInfo.rawValue)
        if let k = kept.first(where: { $0.way == way }) { return put(k.picture, rect, c) }
        times += 1
        guard let own = CGContext(data: nil, width: Int((rect.width * scale).rounded()), height: Int((rect.height * scale).rounded()), bitsPerComponent: way.bits, bytesPerRow: 0, space: space, bitmapInfo: way.info) else {
            return paint(rect)
        }
        own.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: own, flipped: false)
        paint(rect)
        NSGraphicsContext.restoreGraphicsState()
        guard let picture = own.makeImage() else { return paint(rect) }
        kept.append((way, picture))
        put(picture, rect, c)
    }

    private func put(_ picture: CGImage, _ rect: NSRect, _ c: CGContext) {
        c.saveGState()
        c.interpolationQuality = .none
        c.draw(picture, in: rect)
        c.restoreGState()
    }
    /// Upright, as wide as high, and its corners on whole pixels.
    private static func lands(_ m: CGAffineTransform, _ r: NSRect) -> Bool {
        func whole(_ v: CGFloat) -> Bool { abs(v - v.rounded()) < 0.001 }
        return m.b == 0 && m.c == 0 && m.a == m.d && m.a > 0 && r.origin == .zero && whole(m.tx) && whole(m.ty) && whole(r.width * m.a) && whole(r.height * m.a)
    }
}
