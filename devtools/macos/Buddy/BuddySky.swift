import SwiftUI

// The weather, drawn: a two-tone sky for each kind of weather, and the chance of rain as one soft hill.

@MainActor private enum SkyTone {
    static var dark: Bool { BuddyTheme.now.dark }
    static func hex(_ h: Int) -> Color { Color(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
    static var rain: Color { hex(dark ? 0x6CB4F0 : 0x2D7DC4) }
    static var sun: [Color] { dark ? [hex(0xFFDD8A), hex(0xF6BE4B)] : [hex(0xFFD677), hex(0xEFA72B)] }
    static var cloud: [Color] { dark ? [hex(0xD5DCE4), hex(0x97A3B0)] : [hex(0xC3CCD6), hex(0x8F9BA8)] }
    static var moon: Color { hex(dark ? 0xE9E3C6 : 0xC9B978) }
    static var snow: Color { hex(dark ? 0xDDEBFA : 0x7FA6CC) }
}

/// What the sky looks like for a weather code. Drawn on a 48 × 48 grid.
struct SkyArt: View {
    var code: Int, daylight: Bool, size: CGFloat

    var body: some View {
        // Read here, not in the drawing block, which runs off the main actor.
        let sun = SkyTone.sun, cloud = SkyTone.cloud, moon = SkyTone.moon, rain = SkyTone.rain, snow = SkyTone.snow
        let code = code, daylight = daylight, big = size >= 56
        Canvas { c, s in
            c.scaleBy(x: s.width / 48, y: s.height / 48)
            func drawSun(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
                var rays = Path()
                for i in 0..<8 {
                    let a = Double(i) * .pi / 4, u = CGPoint(x: cos(a), y: sin(a))
                    rays.move(to: CGPoint(x: x + u.x * (r + 3.6), y: y + u.y * (r + 3.6)))
                    rays.addLine(to: CGPoint(x: x + u.x * (r + 6.6), y: y + u.y * (r + 6.6)))
                }
                c.stroke(rays, with: .color(sun[1]), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                let box = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                c.fill(Path(ellipseIn: box), with: .linearGradient(Gradient(colors: sun), startPoint: box.origin, endPoint: CGPoint(x: box.maxX, y: box.maxY)))
            }
            func drawMoon(_ dx: CGFloat, _ dy: CGFloat, _ k: CGFloat) {
                c.fill(Self.moonShape.applying(CGAffineTransform(translationX: dx, y: dy).scaledBy(x: k, y: k)), with: .color(moon))
            }
            func drawCloud(_ y: CGFloat) {
                c.fill(Self.cloudShape.offsetBy(dx: 0, dy: y), with: .linearGradient(Gradient(colors: cloud), startPoint: CGPoint(x: 24, y: 12 + y), endPoint: CGPoint(x: 24, y: 38 + y)))
                guard big else { return }
                var lit = Path()
                lit.move(to: CGPoint(x: 16.5, y: 22.5 + y)); lit.addSVGArc(to: CGPoint(x: 23.5, y: 16 + y), r: 8.5)
                c.stroke(lit, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
            func drops(_ at: [CGPoint], _ length: CGFloat) {
                var p = Path()
                for d in at { p.move(to: d); p.addLine(to: CGPoint(x: d.x - length * 0.37, y: d.y + length)) }
                c.stroke(p, with: .color(rain), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            }
            let under = [CGPoint(x: 15, y: 35), CGPoint(x: 23, y: 37), CGPoint(x: 31, y: 35)]
            switch code {
            case 0: daylight ? drawSun(24, 24, 9.5) : drawMoon(0, 0, 1)
            case 1, 2:
                daylight ? drawSun(32, 16, 7.5) : drawMoon(18, 0, 0.66)
                drawCloud(3)
            case 45, 48:
                drawCloud(-7)
                var p = Path()
                for (x, y, w) in [(9.0, 36.0, 27.0), (14.0, 41.5, 25.0)] { p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + w, y: y)) }
                c.stroke(p, with: .color(cloud[1]), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            case 51...57: drawCloud(-6); drops([CGPoint(x: 16, y: 36), CGPoint(x: 24, y: 39), CGPoint(x: 32, y: 36)], 2.6)
            case 61...67, 80...82: drawCloud(-6); drops(under, 6.5)
            case 71...77, 85, 86:
                drawCloud(-6)
                for d in [CGPoint(x: 14, y: 37), CGPoint(x: 23, y: 41.5), CGPoint(x: 32, y: 37)] { c.fill(Path(ellipseIn: CGRect(x: d.x - 2.1, y: d.y - 2.1, width: 4.2, height: 4.2)), with: .color(snow)) }
            case 95...:
                drawCloud(-6); drops([under[0], CGPoint(x: 34, y: 35)], 6.5)
                var bolt = Path()
                bolt.addLines([CGPoint(x: 26, y: 27), CGPoint(x: 19.5, y: 36.5), CGPoint(x: 24, y: 36.5), CGPoint(x: 21.5, y: 45), CGPoint(x: 30, y: 33.5), CGPoint(x: 25, y: 33.5), CGPoint(x: 28.5, y: 27)])
                bolt.closeSubpath()
                c.fill(bolt, with: .linearGradient(Gradient(colors: sun), startPoint: CGPoint(x: 24, y: 27), endPoint: CGPoint(x: 24, y: 45)))
            default: drawCloud(-2)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement().accessibilityLabel(Weather.words(code))
    }

    private nonisolated static let cloudShape: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 14, y: 38))
        p.addSVGArc(to: CGPoint(x: 13.2, y: 21.04), r: 8.5)
        p.addSVGArc(to: CGPoint(x: 35, y: 18.5), r: 11.5)
        p.addSVGArc(to: CGPoint(x: 36, y: 38), r: 9.8)
        p.closeSubpath()
        return p
    }()
    private nonisolated static let moonShape: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 28, y: 9))
        p.addSVGArc(to: CGPoint(x: 39.5, y: 31), r: 15.5, large: true, sweep: false)
        p.addSVGArc(to: CGPoint(x: 28, y: 9), r: 13)
        p.closeSubpath()
        return p
    }()
}

private extension Path {
    /// The SVG "A" command for a circle: from where the pen is, along a circle of this radius.
    mutating func addSVGArc(to b: CGPoint, r: CGFloat, large: Bool = false, sweep: Bool = true) {
        guard let a = currentPoint else { return }
        let dx = b.x - a.x, dy = b.y - a.y, chord = hypot(dx, dy), radius = max(r, chord / 2)
        let up = (radius * radius - chord * chord / 4).squareRoot() * (large == sweep ? 1 : -1)
        let m = CGPoint(x: (a.x + b.x) / 2 + up * dy / chord, y: (a.y + b.y) / 2 - up * dx / chord)
        addArc(center: m, radius: radius, startAngle: .radians(atan2(a.y - m.y, a.x - m.x)), endAngle: .radians(atan2(b.y - m.y, b.x - m.x)), clockwise: !sweep)
    }
}

/// The chance of rain over the next hours as one curve: only the ends, the first wet hour and the top are named.
struct RainHill: View {
    var hours: [Weather.Hour], clock: (Double) -> Int
    private static let head: CGFloat = 18, tall: CGFloat = 52

    var body: some View {
        let top = hours.indices.max { hours[$0].rain < hours[$1].rain } ?? 0, rain = SkyTone.rain
        VStack(spacing: 6) {
            GeometryReader { g in
                let p = hours.indices.map { CGPoint(x: x($0, g.size.width), y: Self.head + Self.tall * (1 - CGFloat(hours[$0].rain) / 100)) }
                curve(p, closed: true, foot: Self.head + Self.tall).fill(LinearGradient(colors: [rain.opacity(0.38), rain.opacity(0)], startPoint: .top, endPoint: .bottom))
                curve(p, closed: false, foot: 0).stroke(rain, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                Text("\(hours[top].rain)%").font(.system(size: 12, weight: .medium)).foregroundStyle(rain).fixedSize()
                    .position(x: min(max(p[top].x, 14), g.size.width - 14), y: p[top].y - 11)
            }
            .frame(height: Self.head + Self.tall)
            GeometryReader { g in
                ForEach(named, id: \.self) { i in
                    Text(L("\(clock(hours[i].at)):00", "\(clock(hours[i].at))h")).fixedSize()
                        .position(x: min(max(x(i, g.size.width), 13), g.size.width - 13), y: 8)
                }
            }
            .frame(height: 16).font(.system(size: 12)).monospacedDigit().foregroundStyle(Tone.quiet)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Chance of rain, highest \(hours[top].rain)% at \(clock(hours[top].at)):00", "Khả năng mưa, cao nhất \(hours[top].rain)% lúc \(clock(hours[top].at)) giờ"))
    }

    private var named: [Int] {
        let last = hours.count - 1, wet = hours.firstIndex { $0.rain >= Weather.likely }
        return [0, last] + (wet.map { $0 >= 2 && $0 <= last - 2 ? [$0] : [] } ?? [])
    }
    private func x(_ i: Int, _ width: CGFloat) -> CGFloat { CGFloat(i) * width / CGFloat(max(hours.count - 1, 1)) }
    private func curve(_ p: [CGPoint], closed: Bool, foot: CGFloat) -> Path {
        var d = Path()
        guard let a = p.first, let z = p.last else { return d }
        d.move(to: a)
        for (from, to) in zip(p, p.dropFirst()) {
            let m = (from.x + to.x) / 2
            d.addCurve(to: to, control1: CGPoint(x: m, y: from.y), control2: CGPoint(x: m, y: to.y))
        }
        if closed { d.addLine(to: CGPoint(x: z.x, y: foot)); d.addLine(to: CGPoint(x: a.x, y: foot)); d.closeSubpath() }
        return d
    }
}
