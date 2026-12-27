import CoreGraphics
import Foundation

/// The pointers that go with the cat: a black dot with a white ring, the same with an orange ring where macOS shows its hand, and
/// one with a turning orange arc while the Mac is busy. The hot spot is the middle of the dot. The cat itself is a window beside
/// them (Creature.swift). Drawn anew for every resolution, so they stay sharp.
enum PointerArt {
    /// Unusual on purpose: no pointer of macOS has these sizes, which is how PointerKeeper knows our art from an original.
    static func canvas(_ role: PointerRole) -> CGSize {
        switch role { case .arrow: CGSize(width: 19, height: 21); case .hand: CGSize(width: 21, height: 23); case .busy: CGSize(width: 27, height: 29) }
    }
    /// What earlier trials put on, still known as ours.
    static let formerCanvases = [CGSize(width: 29, height: 37), CGSize(width: 29, height: 33), CGSize(width: 37, height: 39)]
    static func hot(_ role: PointerRole) -> CGPoint { let s = canvas(role); return CGPoint(x: s.width / 2, y: s.height / 2) }
    static func frames(_ role: PointerRole) -> Int { role == .busy ? 24 : 1 }
    static let frameSeconds = 0.04
    /// The four that macOS keeps for its arrow. The one that turns has two, or it would take many megabytes.
    static func scales(_ role: PointerRole) -> [CGFloat] { frames(role) > 1 ? [1, 2] : [1, 2, 5, 10] }

    static func pointer(_ role: PointerRole) -> PointerImage {
        let n = frames(role)
        return PointerImage(size: canvas(role), hot: hot(role), frames: n, seconds: n > 1 ? frameSeconds : 0, images: scales(role).compactMap { picture(role, scale: $0) })
    }
    static func set() -> [PointerRole: PointerImage] { Dictionary(uniqueKeysWithValues: PointerRole.allCases.map { ($0, pointer($0)) }) }

    static func picture(_ role: PointerRole, scale: CGFloat) -> CGImage? {
        let size = canvas(role), n = frames(role), w = Int(size.width * scale), h = Int(size.height * scale)
        guard let c = CGContext(data: nil, width: w, height: h * n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h * n)); c.scaleBy(x: scale, y: -scale); c.setLineCap(.round)
        let hot = hot(role)
        func disc(_ r: CGFloat, _ ink: Int) { c.setFillColor(BuddyPen.rgb(ink)); c.fillEllipse(in: CGRect(x: hot.x - r, y: hot.y - r, width: 2 * r, height: 2 * r)) }
        for i in 0..<n {
            c.saveGState(); c.translateBy(x: 0, y: size.height * CGFloat(i))
            // White round all of it on dark pages, black next to that on white ones.
            switch role {
            case .arrow: disc(6.4, CreatureArt.black); disc(5.6, CreatureArt.white); disc(3.6, CreatureArt.black)
            case .hand: disc(8, CreatureArt.white); disc(7, CreatureArt.black); disc(6.2, CreatureArt.orange); disc(3.6, CreatureArt.black)
            case .busy:
                disc(11, CreatureArt.white); disc(10, CreatureArt.black); disc(3.2, CreatureArt.white)
                let start = CGFloat(i) / CGFloat(n) * 2 * .pi
                c.setStrokeColor(BuddyPen.rgb(CreatureArt.orange)); c.setLineWidth(2.4)
                c.addArc(center: hot, radius: 6.8, startAngle: start, endAngle: start + 1.35 * .pi, clockwise: false); c.strokePath()
            }
            c.restoreGState()
        }
        return c.makeImage()
    }
}
