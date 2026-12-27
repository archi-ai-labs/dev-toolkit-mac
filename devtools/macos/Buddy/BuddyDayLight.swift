import Foundation
import simd

/// The light of a minute, for the painter of the view (BuddyDayPainter.swift, DayView.metal). Only sums; tested in Tests/Buddy.
struct DaySky: Equatable {
    /// As DayView.metal reads it: the sun and its height; where the disc stands in the picture and 1 for the moon; where the
    /// land is lit from and how bright the windows are; then night, cover of clouds, fog, and the number of the sample.
    var sun, glow, lamp, set: SIMD4<Float>
    /// How bright the finished picture is on average: less at night, so that night looks like night.
    var key: Float

    init(minute m: Int, code: Int?) {
        let t = Double(m), up = sin((t - 360) / 720 * .pi)
        let high: Double = t < 360 ? -(360 - t) * 0.11 : t > 1080 ? -(t - 1080) * 0.11 : 58 * pow(max(up, 0), 1.3)
        let p = DayPath.point(m), moon = m < DayPath.first || m >= 1100
        let g = simd_normalize(SIMD3(Float((p.x - 110) / 183), Float((86 - p.y) / 183), 1))
        let r = Float(max(high, -18) * .pi / 180), way = simd_normalize(SIMD3(moon && t > 1080 ? 0.18 : g.x, 0, 1))
        let night = Float(min(max((-high - 3.5) / 7, 0), 1)), side: Float = p.x < 110 ? -1 : 1
        let from = moon ? SIMD3<Float>(0.75, 0.55, -0.5) : SIMD3(side * (0.55 + 0.45 * Float(1 - up)), max(0.16, Float(up) * 0.8), -0.42)
        let (cover, fog) = Self.weather(code)
        let windows = min(max((0.5 - high) / 5, cover > 0.9 && high < 14 ? 0.5 : 0), 1)
        sun = SIMD4(way.x * cos(r), sin(r), way.z * cos(r), Float(high)); glow = SIMD4(g, moon ? 1 : 0)
        lamp = SIMD4(simd_normalize(from), Float(windows) * (0.25 + 0.3 * (1 - night))); set = SIMD4(night, cover, fog, 0)
        let h = Float(high)
        key = h > 0 ? 0.18 + 0.15 * min(h / 25, 1) : 0.18 - 0.115 * min(-h / 11, 1)
    }
    /// How much of the sky is closed and how thick the air is, by the code of the weather service.
    static func weather(_ code: Int?) -> (cover: Float, fog: Float) {
        switch code ?? 1 {
        case ...0: (0.03, 0)
        case 1: (0.1, 0)
        case 2: (0.17, 0)
        case 45, 48: (1, 0.4)
        case 3: (1, 0)
        case 71...77, 85, 86: (1, 0.16)
        default: (1, 0.1)
        }
    }
    /// The minute that is painted: every four, every two while the sun comes and goes, when the light changes fast.
    static func step(_ m: Int) -> Int { (330..<450).contains(m) || (1000..<1170).contains(m) ? m / 2 * 2 : m / 4 * 4 }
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
