import AppKit
import Metal

/// Paints the view on the card of today (DayView.metal) on the graphics chip: about a sixth of a second for one picture, away
/// from the main thread, in short pieces so that nothing on screen waits. One picture is kept, nothing else.
@MainActor final class DayPainter: ObservableObject {
    static let shared = DayPainter()
    struct Wish: Equatable { var minute: Int, code: Int? }
    @Published private(set) var picture: CGImage?
    /// What the picture shows.
    private(set) var shown: Wish?
    private var doing: Wish?, next: Wish?

    /// The card asks while it is on screen; the newest wish wins.
    func want(minute: Int, code: Int?) {
        let w = Wish(minute: DaySky.step(minute), code: code)
        if w == doing { next = nil; return }
        if doing != nil { next = w; return }
        if w == shown { return }
        doing = w
        Task.detached(priority: .utility) {
            let i = Self.paint(DaySky(minute: w.minute, code: w.code))
            await self.done(w, i)
        }
    }
    private func done(_ w: Wish, _ i: CGImage?) {
        doing = nil; shown = w
        if let i { picture = i }
        if let n = next { next = nil; want(minute: n.minute, code: n.code) }
    }
    /// For pictures of the card made in one go.
    func now(minute: Int, code: Int?) { let w = Wish(minute: DaySky.step(minute), code: code); if w != shown { done(w, Self.paint(DaySky(minute: w.minute, code: w.code))) } }

    /// Twice the size of the scene on the card, for sharp screens; `samples` rays for each dot.
    nonisolated static func paint(_ sky: DaySky, width W: Int = 440, samples: Int = 10) -> CGImage? {
        let H = W * 128 / 220, group = MTLSize(width: 8, height: 8, depth: 1), all = MTLSize(width: W, height: H, depth: 1)
        guard let url = Bundle.main.url(forResource: "DayView", withExtension: "metal"), let code = try? String(contentsOf: url, encoding: .utf8),
              let chip = MTLCreateSystemDefaultDevice(), let queue = chip.makeCommandQueue(), let lib = try? chip.makeLibrary(source: code, options: nil),
              let viewing = lib.makeFunction(name: "view"), let developing = lib.makeFunction(name: "develop"),
              let view = try? chip.makeComputePipelineState(function: viewing), let develop = try? chip.makeComputePipelineState(function: developing) else { return nil }
        func sheet(_ f: MTLPixelFormat) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: W, height: H, mipmapped: false); d.usage = [.shaderRead, .shaderWrite]; d.storageMode = chip.hasUnifiedMemory ? .shared : .managed
            return chip.makeTexture(descriptor: d)
        }
        guard let light = sheet(.rgba32Float), let film = sheet(.rgba8Unorm) else { return nil }
        /// One piece of work on the chip; true when it went well.
        func run(_ p: MTLComputePipelineState, _ out: MTLTexture, _ set: (MTLComputeCommandEncoder) -> Void) -> Bool {
            guard let b = queue.makeCommandBuffer(), let c = b.makeComputeCommandEncoder() else { return false }
            c.setComputePipelineState(p); set(c); c.dispatchThreads(all, threadsPerThreadgroup: group); c.endEncoding()
            if !chip.hasUnifiedMemory, let copy = b.makeBlitCommandEncoder() { copy.synchronize(resource: out); copy.endEncoding() }
            b.commit(); b.waitUntilCompleted()
            return b.status == .completed
        }
        for i in 0..<samples {
            var four = (sky.sun, sky.glow, sky.lamp, SIMD4<Float>(sky.set.x, sky.set.y, sky.set.z, Float(i)))
            guard run(view, light, { $0.setTexture(light, index: 0); $0.setBytes(&four, length: 64, index: 0) }) else { return nil }
        }
        // As a camera does: measure the light, then choose how long to expose.
        var raw = [SIMD4<Float>](repeating: .zero, count: W * H)
        light.getBytes(&raw, bytesPerRow: W * 16, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
        let sum = raw.reduce(Float(0)) { $0 + log(max((0.3 * $1.x + 0.59 * $1.y + 0.11 * $1.z) / $1.w, 0.00001)) }
        var look = SIMD4<Float>(sky.key / exp(sum / Float(W * H)), 1.12, 0, 0)
        guard run(develop, film, { $0.setTexture(light, index: 0); $0.setTexture(film, index: 1); $0.setBytes(&look, length: 16, index: 0) }) else { return nil }
        var dots = [UInt8](repeating: 0, count: W * H * 4)
        film.getBytes(&dots, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(dots) as CFData) else { return nil }
        return CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
