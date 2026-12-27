import SwiftUI

/// The view at the top of the card of today: one lake under mountains, in the light of the hour and the weather outside.
/// The day runs from left to right: the sun goes its way until 18:00, then the moon takes it on, and what is to do hangs on
/// that way at its time. The view is a 3D picture made by code (BuddyDayPainter.swift); the light and the path are in
/// BuddyDayLight.swift. Nothing moves by itself.
struct DayScene: View {
    var minute: Int, code: Int?, beads: [(at: Int, done: Bool)]
    /// The next thing to do: its bead is the big one.
    var next: Int?
    @ObservedObject private var painter = DayPainter.shared
    @Environment(\.accessibilityReduceMotion) private var still

    init(minute: Int, code: Int?, beads: [(at: Int, done: Bool)], next: Int?) { self.minute = minute; self.code = code; self.beads = beads; self.next = next }

    private var grey: Bool { DaySky.weather(code).cover > 0.9 }
    private var rains: Bool { code.map { (51...67).contains($0) || (80...82).contains($0) || $0 >= 95 } ?? false }
    private var snows: Bool { code.map { (71...77).contains($0) || $0 == 85 || $0 == 86 } ?? false }

    var body: some View {
        ZStack {
            Color(red: 0.2, green: 0.29, blue: 0.4)   // the moment before the first picture
            if let i = painter.picture { Image(decorative: i, scale: 2).resizable().interpolation(.high).id(ObjectIdentifier(i)).transition(.opacity) }
            // White words are read on it at any hour: a soft shade right behind them, so that the rest of the sky keeps its colour.
            shade(at: CGPoint(x: 34, y: 18), far: 104, 0.6)
            shade(at: CGPoint(x: 196, y: 16), far: 84, 0.54)
            drawing
        }
        .animation(still ? nil : .easeInOut(duration: 0.6), value: painter.picture.map { ObjectIdentifier($0) })
        .frame(width: DayPath.size.width, height: DayPath.size.height).clipped()
        .onAppear { painter.want(minute: minute, code: code) }
        .onChange(of: minute) { painter.want(minute: minute, code: code) }
        .onChange(of: code) { painter.want(minute: minute, code: code) }
    }

    private func shade(at p: CGPoint, far: CGFloat, _ dark: Double) -> some View {
        RadialGradient(stops: [.init(color: .black.opacity(dark), location: 0), .init(color: .black.opacity(dark * 0.88), location: 0.2), .init(color: .black.opacity(dark * 0.5), location: 0.48), .init(color: .black.opacity(dark * 0.16), location: 0.76), .init(color: .clear, location: 1)],
                       center: UnitPoint(x: p.x / DayPath.size.width, y: p.y / DayPath.size.height), startRadius: 0, endRadius: far)
    }
    private var drawing: some View {
        let minute = minute, beads = DayPath.beads(beads), next = next, grey = grey, rains = rains, snows = snows
        return Canvas { c, _ in
            if rains { Self.rain(&c) }
            if snows { Self.snow(&c) }
            Self.path(&c, minute, beads, next, grey)
        }
    }

    /// The same "random" numbers every time.
    private nonisolated static func chance(_ i: Int, _ k: Int) -> CGFloat { let v = sin(Double(i) * 12.9898 + Double(k) * 78.233) * 43758.5453; return CGFloat(v - v.rounded(.down)) }
    private nonisolated static func rain(_ c: inout GraphicsContext) {
        for i in 0..<90 {
            let near = chance(i, 43), x = chance(i, 41) * 236 - 4, y = chance(i, 42) * 124, t = 4 + 8 * near
            var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x - t * 0.2, y: y + t))
            c.stroke(p, with: .color(.white.opacity(0.1 + 0.2 * near)), style: StrokeStyle(lineWidth: 0.3 + 0.4 * near, lineCap: .round))
        }
    }
    private nonisolated static func snow(_ c: inout GraphicsContext) {
        c.drawLayer { g in
            g.addFilter(.blur(radius: 0.35))
            for i in 0..<110 { let r = 0.3 + 0.9 * chance(i, 53) * chance(i, 55); g.fill(Path(ellipseIn: CGRect(x: chance(i, 51) * 220, y: chance(i, 52) * 128, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.5 + 0.45 * chance(i, 54)))) }
        }
    }

    /// The way of the day, the sun or the moon on it, and what hangs there.
    private nonisolated static func path(_ c: inout GraphicsContext, _ minute: Int, _ beads: [(at: Int, done: Bool)], _ next: Int?, _ grey: Bool) {
        func line(_ a: Int, _ b: Int) -> Path { var p = Path(); p.move(to: DayPath.point(a)); for m in stride(from: a, through: b, by: 5) { p.addLine(to: DayPath.point(m)) }; return p }
        func disc(_ p: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
        let now = min(max(minute, DayPath.first), 1440), at = DayPath.point(now), day = minute >= DayPath.first && minute < 1085
        c.stroke(line(DayPath.first, 1440), with: .color(.white.opacity(0.42)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round, dash: [0.1, 3.6]))
        c.stroke(line(DayPath.first, now), with: .color(.white.opacity(0.4)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
        // The sun and the moon are in the painted sky. When it is closed, a soft light says where the day is.
        let tint = day ? Color(red: 1, green: 0.95, blue: 0.84) : Color(red: 0.84, green: 0.89, blue: 1)
        c.drawLayer { g in g.addFilter(.blur(radius: 2.2)); g.fill(disc(at, 5.5), with: .color(tint.opacity(grey ? 0.45 : 0.3))) }
        c.fill(disc(at, grey ? 3 : 4.4), with: .color(tint.opacity(grey ? 0.9 : 0.55)))
        for b in beads {
            let p = DayPath.point(b.at), big = b.at == next && !b.done, r: CGFloat = big ? 3.4 : b.done ? 2.6 : 1.9
            if big { c.fill(disc(p, r + 2.4), with: .color(.white.opacity(0.28))) }
            c.drawLayer { g in g.addFilter(.shadow(color: .black.opacity(0.5), radius: 1.6, y: 0.6)); g.fill(disc(p, r + 0.8), with: .color(.white)) }
            if b.done {
                c.fill(disc(p, r), with: .color(Color(red: 0.18, green: 0.56, blue: 0.34)))
                var t = Path(); t.move(to: CGPoint(x: p.x - 1.3, y: p.y + 0.1)); t.addLine(to: CGPoint(x: p.x - 0.35, y: p.y + 1.05)); t.addLine(to: CGPoint(x: p.x + 1.4, y: p.y - 1.05))
                c.stroke(t, with: .color(.white), style: StrokeStyle(lineWidth: 0.8, lineCap: .round, lineJoin: .round))
            } else if b.at <= minute { c.fill(disc(p, r), with: .color(Color(red: 0.9, green: 0.6, blue: 0.11))) }
        }
    }
}
