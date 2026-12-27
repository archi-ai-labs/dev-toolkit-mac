import Metal
import QuartzCore

/// Draws a Creature with the graphics chip, on a layer or as a picture.
final class CreaturePainter {
    private struct Scene { var side: Float, strength: Float, count: UInt32, pixel: Float }
    static let format = MTLPixelFormat.bgra8Unorm
    let device: MTLDevice
    private let queue: MTLCommandQueue, pipe: MTLRenderPipelineState

    /// `source`: the text of Creature.metal, compiled when it runs.
    init?(source: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: source, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "creatureCorner"); d.fragmentFunction = library.makeFunction(name: "creatureColour")
        d.colorAttachments[0].pixelFormat = Self.format
        guard let pipe = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        self.device = device; self.queue = queue; self.pipe = pipe
    }

    private func encode(_ c: Creature, _ texture: MTLTexture) -> MTLCommandBuffer? {
        let bones = c.bones()
        var scene = Scene(side: Float(Creature.side), strength: c.strength, count: UInt32(bones.count), pixel: Float(Creature.side) / Float(texture.width))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard !bones.isEmpty, let data = device.makeBuffer(bytes: bones, length: MemoryLayout<Creature.Bone>.stride * bones.count),
              let work = queue.makeCommandBuffer(), let e = work.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        e.setRenderPipelineState(pipe)
        e.setVertexBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0); e.setFragmentBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0)
        e.setFragmentBuffer(data, offset: 0, index: 1)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        return work
    }

    /// `place` moves the layer; picture and place reach the screen together.
    func draw(_ c: Creature, on layer: CAMetalLayer, place: () -> Void) {
        guard let drawable = layer.nextDrawable(), let work = encode(c, drawable.texture) else { return }
        work.commit(); work.waitUntilScheduled()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        place(); drawable.present()
        CATransaction.commit()
    }

    func picture(_ c: Creature, scale: CGFloat) -> CGImage? {
        let n = Int(Creature.side * scale), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: n, height: n, mipmapped: false)
        d.usage = [.renderTarget]; d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d), let work = encode(c, t) else { return nil }
        work.commit(); work.waitUntilCompleted()
        var raw = [UInt8](repeating: 0, count: n * n * 4)
        t.getBytes(&raw, bytesPerRow: n * 4, from: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0)
        guard let data = CGDataProvider(data: Data(raw) as CFData) else { return nil }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
