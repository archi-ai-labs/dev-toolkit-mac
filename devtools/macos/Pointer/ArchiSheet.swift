import CoreGraphics
import Foundation
import simd

/// What Archi and its golem do beside the pointer, each a strip of pictures made beforehand from the solid Archi (ArchiStudio.swift).
enum ArchiAct: String, CaseIterable {
    case run, stand, cross, watch, strike, carry, hold, call, play, rage, rise, throne, chain
    case golemrise, golemrest, golemlean, golempush
    var count: Int {
        switch self {
        case .run, .carry: 15
        case .stand, .watch: 40
        case .cross, .golemrise: 10
        case .strike: 12
        case .hold: 1
        case .play: 80
        case .rage: 66
        case .rise: 14
        case .throne: 48
        case .chain, .golemrest, .golempush: 24
        case .golemlean, .call: 8
        }
    }
    /// What is loaded and let go together. The first is kept as long as Archi is on, the others only while they are needed.
    enum Group: CaseIterable { case always, play, rage, throne, chain, golem }
    var group: Group {
        switch self {
        case .run, .stand, .cross, .watch, .strike, .carry, .hold, .call: .always
        case .play: .play
        case .rage: .rage
        case .rise, .throne: .throne
        case .chain: .chain
        case .golemrise, .golemrest, .golemlean, .golempush: .golem
        }
    }
    var isGolem: Bool { group == .golem }
}

/// One strip: how its pictures lie on the sheet and where the ground spot is, all in points.
struct ArchiSheet: Codable {
    var columns: Int, count: Int
    /// The size of one picture, and the spot between the feet from its upper left corner.
    var width: Double, height: Double, footX: Double, footY: Double
    /// For every picture: the stones of the golem that burn, and the small fires before it, the throne and the chain (x, y, size, strength; units of the model,
    /// y up, the ground at `ArchiSheet.ground`).
    var stones: [[SIMD4<Float>]] = [], vents: [[SIMD4<Float>]] = []

    /// Points a unit of the model, and the ground under the figure in those units.
    static let unit = 0.3105, ground: Float = -96
    var rows: Int { (count + columns - 1) / columns }
    /// The part of the sheet that is picture `i`, 0...1, from the upper left corner.
    func part(_ i: Int) -> CGRect {
        let i = min(max(i, 0), count - 1)
        return CGRect(x: Double(i % columns) / Double(columns), y: Double(i / columns) / Double(rows), width: 1 / Double(columns), height: 1 / Double(rows))
    }
}

/// A picture on its way from the 3D model to the sheet: colours not yet multiplied by how much is seen, 0...1, upper row first.
struct ArchiCell {
    var width: Int, height: Int, rgb: [SIMD3<Float>], seen: [Float]

    init(width: Int, height: Int) { self.width = width; self.height = height; rgb = Array(repeating: .zero, count: width * height); seen = Array(repeating: 0, count: width * height) }
    /// 32 bits a pixel, blue first, multiplied: as CGContext and Metal give it.
    init(bgra: [UInt8], width: Int, height: Int) {
        self.init(width: width, height: height)
        for i in 0..<width * height where bgra[i * 4 + 3] > 0 {
            let a = Float(bgra[i * 4 + 3]); seen[i] = a / 255; rgb[i] = simd_min(SIMD3(Float(bgra[i * 4 + 2]), Float(bgra[i * 4 + 1]), Float(bgra[i * 4])) / a, SIMD3(1, 1, 1))
        }
    }
    /// The lowest row with something of the figure in it, and all that is seen (nil: nothing).
    var lowest: Int? { (0..<height).last { y in (0..<width).contains { seen[y * width + $0] > 0.5 } } }

    /// How far each pixel is from the figure, in pixels: exact, one way and then the other (Felzenszwalb).
    func away() -> [Float] {
        let far: Float = 1e12; var d = seen.map { $0 > 0.5 ? 0 : far }
        func pass(_ n: Int, _ from: Int, _ step: Int) {
            var f = [Float](repeating: 0, count: n), at = [Int](repeating: 0, count: n), edge = [Float](repeating: 0, count: n + 1), k = 0
            for i in 0..<n { f[i] = d[from + i * step] }
            edge[0] = -.infinity; edge[1] = .infinity
            for q in 1..<n {
                func cross() -> Float { let v = at[k]; return ((f[q] + Float(q * q)) - (f[v] + Float(v * v))) / Float(2 * (q - v)) }
                var s = cross(); while s <= edge[k] { k -= 1; s = cross() }
                k += 1; at[k] = q; edge[k] = s; edge[k + 1] = .infinity
            }
            k = 0
            for q in 0..<n { while edge[k + 1] < Float(q) { k += 1 }; let v = q - at[k]; d[from + q * step] = Float(v * v) + f[at[k]] }
        }
        for x in 0..<width { pass(height, x, width) }
        for y in 0..<height { pass(width, y * width, 1) }
        return d.map { $0.squareRoot() }
    }

    /// Draws a dark line round the figure, `line` points wide, a white edge of `edge` points round that and a thin shade, so it shows on
    /// any page. `k`: pixels a point. Nothing is drawn from row `ground` on, where there is one.
    mutating func rim(line: Float, edge: Float, ink: SIMD3<Float>, k: Float, ground: Int? = nil) {
        let d = away()
        for i in 0..<width * height {
            let a = seen[i], far = d[i] / k
            if far > line + edge + 1.5 { continue }
            func cover(_ w: Float) -> Float { min(max(0.5 - (far - w) * k, 0), 1) }
            let below = ground.map { i / width >= $0 } ?? false
            let l = below ? 0 : cover(line), w = edge > 0 && !below ? cover(line + edge) : 0, shade = edge > 0 && !below ? 0.30 * min(max(1 - (far - line - edge) / 1.3, 0), 1) : 0
            let out = rgb[i] * a + ink * (1 - a) * l + SIMD3(repeating: (1 - a) * (1 - l) * w), all = a + (1 - a) * max(l, w, shade)
            seen[i] = all; rgb[i] = all > 0 ? out / all : .zero
        }
    }
    /// A little more colour and contrast: small pictures look paler than large ones.
    mutating func freshen(colour: Float, contrast: Float) {
        for i in rgb.indices where seen[i] > 0 {
            let g = simd_dot(rgb[i], SIMD3(0.299, 0.587, 0.114)), c = SIMD3(repeating: g) + (rgb[i] - g) * colour
            rgb[i] = simd_clamp((c - 0.45) * contrast + 0.45, .zero, SIMD3(1, 1, 1))
        }
    }
    /// Smaller by a whole number, multiplied again, as 32 bits a pixel.
    func reduced(_ n: Int) -> (pixels: [UInt8], width: Int, height: Int) {
        let w = width / n, h = height / n; var out = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            var c = SIMD3<Float>.zero, a: Float = 0
            for j in 0..<n { let row = (y * n + j) * width + x * n; for i in row..<row + n { c += rgb[i] * seen[i]; a += seen[i] } }
            let q = 255 / Float(n * n), o = (y * w + x) * 4
            out[o] = UInt8(min(c.z * q + 0.5, 255)); out[o + 1] = UInt8(min(c.y * q + 0.5, 255)); out[o + 2] = UInt8(min(c.x * q + 0.5, 255)); out[o + 3] = UInt8(min(a * q + 0.5, 255))
        } }
        return (out, w, h)
    }
}
