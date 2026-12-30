import Metal
import QuartzCore

/// Draws a Creature with the graphics chip, on a layer or as a picture.
final class CreaturePainter {
    private struct Scene { var side: Float, bones: UInt32, spots: UInt32, pixel: Float }
    static let format = MTLPixelFormat.bgra8Unorm
    let device: MTLDevice
    private let queue: MTLCommandQueue, pipe: MTLRenderPipelineState, flat: MTLRenderPipelineState, burning: MTLRenderPipelineState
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
        d.fragmentFunction = library.makeFunction(name: "pictureColour")
        guard let burning = try? device.makeRenderPipelineState(descriptor: d) else { return nil }
        self.burning = burning; self.flat = flat; self.device = device; self.queue = queue; self.pipe = pipe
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

    /// A picture from the album with its fire. `wind`: how far the flames lean back.
    struct Take { var page: ArchiAlbum.Page, picture: ArchiActor.Picture, time: Float, wind: Float = 0 }
    private struct Burning { var frame: SIMD4<Float>, part: SIMD4<Float>, spot: SIMD4<Float>, t: Float, wind: Float, left: Float, stones: UInt32, vents: UInt32 }
    private func encode(_ c: Take, _ target: MTLTexture) -> MTLCommandBuffer? {
        let s = c.page.sheet, i = c.picture.index, u = Float(ArchiSheet.unit), side = Float(Creature.side), foot = Creature.foot, part = s.part(i)
        func four(_ r: CGRect) -> SIMD4<Float> { SIMD4(Float(r.minX), Float(r.minY), Float(r.width), Float(r.height)) }
        let stones = s.stones.indices.contains(i) ? s.stones[i] : [], vents = s.vents.indices.contains(i) ? s.vents[i] : [], none = [SIMD4<Float>.zero]
        var scene = Scene(side: side, bones: 0, spots: 0, pixel: side / Float(target.width))
        var b = Burning(frame: SIMD4(-foot.x / u, ArchiSheet.ground + foot.y / u, side / u, side / u), part: four(part), spot: SIMD4((foot.x - Float(s.footX)) / side, (foot.y - Float(s.footY)) / side, Float(s.width) / side, Float(s.height) / side),
                        t: c.time, wind: c.wind, left: c.picture.left ? 1 : 0, stones: UInt32(stones.count), vents: UInt32(vents.count))
        let pass = MTLRenderPassDescriptor(); pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .dontCare; pass.colorAttachments[0].storeAction = .store
        guard let sheet = c.page.texture, let work = queue.makeCommandBuffer(), let e = work.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        e.setRenderPipelineState(burning); e.setVertexBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0); e.setFragmentBytes(&scene, length: MemoryLayout<Scene>.stride, index: 0)
        e.setFragmentBytes(&b, length: MemoryLayout<Burning>.stride, index: 1); e.setFragmentTexture(sheet, index: 0)
        for (n, l) in [stones, vents].enumerated() { let l = l.isEmpty ? none : l; e.setFragmentBytes(l, length: MemoryLayout<SIMD4<Float>>.stride * l.count, index: 2 + n) }
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        return work
    }
    @discardableResult func draw(_ c: Take, on layer: CAMetalLayer, place: () -> Void) -> Bool { present({ self.encode(c, $0) }, layer, place) }
    func picture(_ c: Take, scale: CGFloat) -> CGImage? { image({ self.encode(c, $0) }, scale) }

    /// `place` moves the layer; picture and place reach the screen together. False: there was no picture to draw on.
    @discardableResult func draw(_ c: Creature.Shape, on layer: CAMetalLayer, place: () -> Void) -> Bool { present({ self.encode(c, $0) }, layer, place) }
    private func present(_ encode: (MTLTexture) -> MTLCommandBuffer?, _ layer: CAMetalLayer, _ place: () -> Void) -> Bool {
        guard let drawable = layer.nextDrawable(), let work = encode(drawable.texture) else { return false }
        work.commit(); work.waitUntilScheduled()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        place(); drawable.present()
        CATransaction.commit()
        return true
    }

    func picture(_ c: Creature.Shape, scale: CGFloat) -> CGImage? { image({ self.encode(c, $0) }, scale) }
    private func image(_ encode: (MTLTexture) -> MTLCommandBuffer?, _ scale: CGFloat) -> CGImage? {
        let n = Int(Creature.side * scale), d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: n, height: n, mipmapped: false)
        d.usage = [.renderTarget]; d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d), let work = encode(t) else { return nil }
        work.commit(); work.waitUntilCompleted()
        var raw = [UInt8](repeating: 0, count: n * n * 4)
        t.getBytes(&raw, bytesPerRow: n * 4, from: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0)
        guard let data = CGDataProvider(data: Data(raw) as CFData) else { return nil }
        return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
