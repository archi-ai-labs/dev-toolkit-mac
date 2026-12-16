import CoreGraphics
import Foundation

/// Drawing tools for the buddy. The canvas is 200 × 200 with y pointing down, like an SVG.
struct BuddyPen {
    let c: CGContext
    /// Degrees the body colours are turned around the colour wheel. Ink, whites and cheeks stay as they are.
    var turn: CGFloat = 0

    // MARK: Colours

    static func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }

    /// The same colour turned in OKLCH: another hue, just as light, so shading and contrast survive.
    static func turned(_ hex: Int, by degrees: CGFloat) -> Int {
        guard degrees != 0 else { return hex }
        func linear(_ s: Int) -> Double { let v = Double(hex >> s & 255) / 255; return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = linear(16), g = linear(8), b = linear(0)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b), m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b), s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let light = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s, bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        let hue = atan2(bb, a) + Double(degrees) * .pi / 180
        var chroma = hypot(a, bb)
        // Not every hue is as vivid at this lightness: fade until it fits the screen.
        while true {
            let x = chroma * cos(hue), y = chroma * sin(hue)
            let l3 = pow(light + 0.3963377774 * x + 0.2158037573 * y, 3), m3 = pow(light - 0.1055613458 * x - 0.0638541728 * y, 3), s3 = pow(light - 0.0894841775 * x - 1.2914855480 * y, 3)
            let out = [4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3, -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3, -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3]
            if chroma < 0.004 || out.allSatisfy({ $0 > -0.002 && $0 < 1.002 }) {
                return out.reduce(0) { sum, v in
                    let u = min(max(v, 0), 1), e = u <= 0.0031308 ? 12.92 * u : 1.055 * pow(u, 1 / 2.4) - 0.055
                    return sum << 8 | Int((e * 255).rounded())
                }
            }
            chroma *= 0.96
        }
    }
    /// A body colour, turned to the chosen tint.
    func t(_ hex: Int, _ a: CGFloat = 1) -> CGColor { Self.rgb(Self.turned(hex, by: turn), a) }

    // MARK: Shapes

    private static var parsed: [String: CGPath] = [:]
    /// Reads "M x y L x y Q … C … Z", absolute coordinates only. Kept, because the same outlines come back on every draw.
    static func path(_ d: String) -> CGPath {
        if let p = parsed[d] { return p }
        let p = CGMutablePath(), scan = Scanner(string: d)
        scan.charactersToBeSkipped = CharacterSet(charactersIn: " ,\n")
        var command = "M"
        func point() -> CGPoint { CGPoint(x: scan.scanDouble() ?? 0, y: scan.scanDouble() ?? 0) }
        while !scan.isAtEnd {
            if let next = scan.scanCharacters(from: CharacterSet(charactersIn: "MLQCZ")) { command = next }
            switch command {
            case "M": p.move(to: point())
            case "L": p.addLine(to: point())
            case "Q": let a = point(); p.addQuadCurve(to: point(), control: a)
            case "C": let a = point(), b = point(); p.addCurve(to: point(), control1: a, control2: b)
            default: p.closeSubpath(); command = "M"
            }
        }
        parsed[d] = p
        return p
    }
    static func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, turn: CGFloat = 0) -> CGPath {
        var t = CGAffineTransform(translationX: x, y: y).rotated(by: turn * .pi / 180)
        return CGPath(ellipseIn: CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry), transform: &t)
    }
    static func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: min(r, w / 2, h / 2), cornerHeight: min(r, w / 2, h / 2), transform: nil)
    }

    /// A stroke whose width changes along the way: `widths` at the start, the middle and the end, with round ends.
    static func stroke(_ a: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ b: CGPoint, _ widths: (CGFloat, CGFloat, CGFloat)) -> CGPath {
        let n = 28
        var left: [CGPoint] = [], right: [CGPoint] = [], angles: [CGFloat] = []
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n), u = 1 - t
            let x = u * u * u * a.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * b.x
            let y = u * u * u * a.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * b.y
            let q = min(max(t, 0.02), 0.98), v = 1 - q
            let dx = v * v * (c1.x - a.x) + 2 * v * q * (c2.x - c1.x) + q * q * (b.x - c2.x), dy = v * v * (c1.y - a.y) + 2 * v * q * (c2.y - c1.y) + q * q * (b.y - c2.y)
            let angle = atan2(dy, dx), w = (2 * u * (u - 0.5) * widths.0 + 4 * u * t * widths.1 + 2 * t * (t - 0.5) * widths.2) / 2
            angles.append(angle)
            left.append(CGPoint(x: x + sin(angle) * w, y: y - cos(angle) * w)); right.append(CGPoint(x: x - sin(angle) * w, y: y + cos(angle) * w))
        }
        let p = CGMutablePath()
        p.addLines(between: left)
        p.addArc(center: b, radius: widths.2 / 2, startAngle: angles[n] - .pi / 2, endAngle: angles[n] + .pi / 2, clockwise: false)
        p.addLines(between: right.reversed())
        p.addArc(center: a, radius: widths.0 / 2, startAngle: angles[0] + .pi / 2, endAngle: angles[0] + .pi * 1.5, clockwise: false)
        p.closeSubpath()
        return p
    }

    // MARK: Ink

    func fill(_ p: CGPath, _ color: CGColor) { c.setFillColor(color); c.addPath(p); c.fillPath() }
    func fill(_ d: String, _ color: CGColor) { fill(Self.path(d), color) }
    /// Top colour to bottom colour over the shape's own height. `lean` tips the light to the left.
    func fade(_ p: CGPath, _ top: CGColor, _ bottom: CGColor, lean: CGFloat = 0.25) {
        let b = p.boundingBoxOfPath
        inside(p) {
            let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [top, bottom] as CFArray, locations: [0, 1])!
            c.drawLinearGradient(g, start: CGPoint(x: b.midX - b.width * lean, y: b.minY), end: CGPoint(x: b.midX + b.width * lean, y: b.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }
    func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [color, color.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
        c.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
    }
    /// The shade where a page goes down into the spine of the book.
    func spine(_ x: CGFloat, _ y: CGFloat, _ side: CGFloat) {
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [Self.rgb(0x8A7350, 0.45), Self.rgb(0x8A7350, 0)] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: x, y: y), end: CGPoint(x: x + side * 12, y: y), options: [])
    }
    func inside(_ p: CGPath, _ draw: () -> Void) { c.saveGState(); c.addPath(p); c.clip(); draw(); c.restoreGState() }
    func turned(_ degrees: CGFloat, around x: CGFloat, _ y: CGFloat, _ draw: () -> Void) {
        c.saveGState(); c.translateBy(x: x, y: y); c.rotate(by: degrees * .pi / 180); c.translateBy(x: -x, y: -y); draw(); c.restoreGState()
    }
    /// A pen line: thin at both ends, full in the middle.
    func line(_ a: CGPoint, _ middle: CGPoint, _ b: CGPoint, _ width: CGFloat, _ color: CGColor, ends: CGFloat = 0.45) {
        let c1 = CGPoint(x: a.x + (middle.x - a.x) * 2 / 3, y: a.y + (middle.y - a.y) * 2 / 3), c2 = CGPoint(x: b.x + (middle.x - b.x) * 2 / 3, y: b.y + (middle.y - b.y) * 2 / 3)
        fill(Self.stroke(a, c1, c2, b, (width * ends, width, width * ends)), color)
    }
}
