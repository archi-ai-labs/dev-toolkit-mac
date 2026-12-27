import SwiftUI

/// The light of an hour for the picture on the card of today (BuddyDayScene.swift): the colours from the sky down to the
/// grass, and how much of night there is. Only sums; tested in Tests/Buddy.
struct DayLight {
    struct Tint: Equatable {
        var r: Double, g: Double, b: Double
        init(_ hex: Int) { r = Double(hex >> 16 & 255) / 255; g = Double(hex >> 8 & 255) / 255; b = Double(hex & 255) / 255 }
        init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }
        func to(_ o: Tint, _ t: Double) -> Tint { Tint(r: r + (o.r - r) * t, g: g + (o.g - g) * t, b: b + (o.b - b) * t) }
        var light: Double { func l(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }; return 0.2126 * l(r) + 0.7152 * l(g) + 0.0722 * l(b) }
        /// The same light without its colour: what clouds do to a view.
        func grey(_ t: Double) -> Tint { let v = 0.3 * r + 0.59 * g + 0.11 * b; return to(Tint(r: v * 0.93, g: v * 0.97, b: v * 1.03), t) }
        func color(_ a: Double = 1) -> Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    }
    var top, mid, low, lit, shade, far, near, hill, ground: Tint
    /// 0 by day, 1 at night.
    var night: Double

    private static let hours: [(at: Double, tints: [Int], night: Double)] = [
        (270, [0x0A1030, 0x1A2558, 0x3B4687, 0x56629C, 0x2B3569, 0x34407A, 0x202B58, 0x141D40, 0x0B1229], 1),
        (345, [0x2F3F7E, 0xA184B4, 0xF9B494, 0xFFD6C2, 0xA981AC, 0x8C82B4, 0x5A5F96, 0x3B476F, 0x232D4C], 0.35),
        (440, [0x4E97D6, 0xA3CFEE, 0xFFE8CB, 0xFFFFFF, 0xCBD7EA, 0xA6BDDE, 0x6C91BE, 0x4A8474, 0x2C6049], 0),
        (690, [0x2F84D3, 0x7DBCEE, 0xDCF1FA, 0xFFFFFF, 0xC3D7EA, 0x97B9DC, 0x5784B3, 0x468F62, 0x2C6C43], 0),
        (930, [0x4289CE, 0x9CC8E6, 0xFBEBCB, 0xFFFBF0, 0xD5D3DC, 0xA5B4D2, 0x6B82AC, 0x5A8A5C, 0x37663F], 0),
        (1010, [0x5B87BE, 0xEDBD8E, 0xFFDE9C, 0xFFF0CF, 0xDDA488, 0xBE9CA8, 0x857196, 0x66735B, 0x3F4F38], 0),
        (1075, [0x45478C, 0xCB6A8A, 0xFFA95F, 0xFFC497, 0x8D5587, 0x91608F, 0x5B4478, 0x3D3258, 0x251F3B], 0.15),
        (1130, [0x1F275F, 0x5A4A8E, 0xD98689, 0xA77CA2, 0x483F7C, 0x504B88, 0x32336A, 0x212550, 0x131733], 0.7),
        (1200, [0x0A1030, 0x1A2558, 0x3B4687, 0x56629C, 0x2B3569, 0x34407A, 0x202B58, 0x141D40, 0x0B1229], 1)]

    init(minute: Int, cloudy: Double = 0) {
        let m = Double(min(max(minute, 0), 1440)), h = Self.hours
        let i = min(max(h.firstIndex { $0.at > m } ?? h.count, 1), h.count - 1), a = h[i - 1], b = h[i]
        let t = min(max((m - a.at) / (b.at - a.at), 0), 1)
        let c = zip(a.tints, b.tints).map { Tint($0).to(Tint($1), t).grey(cloudy * 0.7) }
        (top, mid, low, lit, shade, far, near, hill, ground) = (c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8])
        night = a.night + (b.night - a.night) * t
    }

    static let ink = Tint(0x081222)
    /// White or ink over the sky, whichever reads better.
    var words: Tint { let l = top.to(mid, 0.3).light; return 1.05 / (l + 0.05) >= (l + 0.05) / (Self.ink.light + 0.05) ? Tint(0xFFFFFF) : Self.ink }
    var contrast: Double { let l = top.to(mid, 0.3).light + 0.05, w = words.light + 0.05; return max(l, w) / min(l, w) }
}

/// Where a time of the day stands in the picture: up and down with the sun until 18:00, then up with the moon.
enum DayPath {
    static let size = CGSize(width: 220, height: 128), shore: CGFloat = 80
    static let first = 345
    static func point(_ minute: Int) -> CGPoint {
        let m = CGFloat(min(max(minute, first), 1440)), x = 13 + (m - CGFloat(first)) / CGFloat(1440 - first) * 194
        let up = m <= 1080 ? sin((m - 360) / 720 * .pi) * 52 : sin((m - 1080) / 420 * .pi / 2) * 44
        // Rounded where the sun hands over to the moon.
        return CGPoint(x: x, y: shore - 2 - hypot(up, 7))
    }
    /// Beads that would lie on each other show as one, the one still to do first.
    static func beads(_ all: [(at: Int, done: Bool)]) -> [(at: Int, done: Bool)] {
        var out: [(at: Int, done: Bool)] = []
        for b in all.sorted(by: { $0.at < $1.at }) {
            if let l = out.last, point(b.at).x - point(l.at).x < 8 { if l.done && !b.done { out[out.count - 1] = b } } else { out.append(b) }
        }
        return out
    }
}
