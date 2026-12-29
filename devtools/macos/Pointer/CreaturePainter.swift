import Metal
import QuartzCore

/// Draws a Creature with the graphics chip, on a layer or as a picture.
final class CreaturePainter {
    private struct Scene { var side: Float, bones: UInt32, spots: UInt32, pixel: Float }
    static let format = MTLPixelFormat.bgra8Unorm
    let device: MTLDevice
    private let queue: MTLCommandQueue, pipe: MTLRenderPipelineState, flat: MTLRenderPipelineState
    /// Room for the pieces, used by turns: a layer has three pictures under way at most, and there are two layers.
    private var rooms: [MTLBuffer?] = Array(repeating: nil, count: 8), turn = 0
    private func room(for pieces: [Creature.Piece]) -> MTLBuffer? {
        let size = MemoryLayout<Creature.Piece>.stride * pieces.count
        turn = (turn + 1) % rooms.count
        if (rooms[turn]?.length ?? 0) < size { rooms[turn] = device.makeBuffer(length: max(size, MemoryLayout<Creature.Piece>.stride * 256), options: .storageModeShared) }
        guard let r = rooms[turn] else { return nil }
        pieces.withUnsafeBytes { r.contents().copyMemory(from: $0.baseAddress!, byteCount: size) }
        return r
    }

    /// `source`: the text of Creature.metal, compiled when it runs.
    init?(source: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = try? device.makeLibrary(source: source, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "creatureCorner"); d.fragmentFunction = library.makeFunction(name: "creatureColour")
        d.colorAttachments[0].pixelFormat = Self.format
        guard let pipe = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        d.fragmentFunction = library.makeFunction(name: "pieceColour")
        guard let flat = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        self.flat = flat; self.device = device; self.queue = queue; self.pipe = pipe
    }

    private func encode(_ c: Creature.Shape, _ texture: MTLTexture) -> MTLCommandBuffer? {
        var scene = Scene(side: Float(Creature.side), bones: UInt32(c.pieces.isEmpty ? c.bones.count : c.pieces.count), spots: UInt32(c.spots.count), pixel: Float(Creature.side) / Float(texture.width))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture; pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        guard let work = queue.makeCommandBuffer(), let e = work.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        if !c.pieces.isEmpty {
            guard let all = room(for: c.pieces) else { e.endEncoding(); return nil }
            e.setRenderPipelineState(flat)
            e.setVertexBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0); e.setFragmentBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0)
            e.setFragmentBuffer(all, offset: 0, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
            return work
        }
        let spots = c.spots.isEmpty ? [Creature.Spot(place: .zero, way: .zero, look: .zero)] : c.spots
        e.setRenderPipelineState(pipe)
        e.setVertexBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0); e.setFragmentBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0)
        e.setFragmentBytes(c.bones, length: MemoryLayout<Creature.Bone>.stride * c.bones.count, index: 1)
        e.setFragmentBytes(spots, length: MemoryLayout<Creature.Spot>.stride * spots.count, index: 2)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        return work
    }

    /// `place` moves the layer; picture and place reach the screen together. False: there was no picture to draw on.
    @discardableResult func draw(_ c: Creature.Shape, on layer: CAMetalLayer, place: () -> Void) -> Bool {
        guard let drawable = layer.nextDrawable(), let work = encode(c, drawable.texture) else { return false }
        work.commit(); work.waitUntilScheduled()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        place(); drawable.present()
        CATransaction.commit()
        return true
    }

    func picture(_ c: Creature.Shape, scale: CGFloat) -> CGImage? {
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
