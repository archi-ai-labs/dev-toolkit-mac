import AppKit
import SceneKit

/// The 3D robot: parts that turn by themselves, three soft lights, a long lens.
final class Robot {
    let scene = SCNScene(), camera = SCNNode()
    private let figure = SCNNode(), arm = SCNNode(), eyes = [SCNNode(), SCNNode()]
    private static let hip = SCNVector3(0, 0, 14), shoulder = SCNVector3(35, -4, 39), eyeLine: CGFloat = 55

    init(file: String) {
        let data = try! Data(contentsOf: URL(fileURLWithPath: file))
        let headSize = Int(data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
        struct Part: Decodable { var id: String, color: String, matrix: [Double], points: Int, corners: Int }
        let parts = try! JSONDecoder().decode([Part].self, from: data.subdata(in: 4..<4 + headSize))
        let model = SCNNode(); model.eulerAngles.x = -.pi / 2   // the design has z up
        scene.rootNode.addChildNode(model)
        // Turns around the hips; the legs stay.
        figure.position = Self.hip; figure.pivot = SCNMatrix4MakeTranslation(Self.hip.x, Self.hip.y, Self.hip.z)
        model.addChildNode(figure)
        arm.position = Self.shoulder; figure.addChildNode(arm)
        for e in eyes { e.position = SCNVector3(0, 0, Self.eyeLine); e.pivot = SCNMatrix4MakeTranslation(0, 0, Self.eyeLine); figure.addChildNode(e) }
        var at = 4 + headSize
        func take(_ n: Int) -> Data { defer { at += n }; return data.subdata(in: at..<at + n) }
        for p in parts {
            func source(_ s: SCNGeometrySource.Semantic) -> SCNGeometrySource {
                SCNGeometrySource(data: take(p.points * 12), semantic: s, vectorCount: p.points, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
            }
            let v = source(.vertex), n = source(.normal)
            let g = SCNGeometry(sources: [v, n], elements: [SCNGeometryElement(data: take(p.corners * 4), primitiveType: .triangles, primitiveCount: p.corners / 3, bytesPerIndex: 4)])
            let m = SCNMaterial(), hex = Int(p.color.dropFirst(), radix: 16)!
            let color = NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
            m.lightingModel = .blinn; m.diffuse.contents = color; m.specular.contents = NSColor(white: p.id == "glass" ? 0.5 : 0.16, alpha: 1); m.shininess = p.id == "glass" ? 0.7 : 0.25
            if p.id.hasPrefix("eye") || p.id == "mouth" { m.lightingModel = .constant }   // dots of light
            g.materials = [m]
            let node = SCNNode(geometry: g), k = p.matrix.map { CGFloat($0) }
            switch p.id {
            case "arm_right": arm.addChildNode(node)
            case "eye_left": eyes[0].addChildNode(node)
            case "eye_right": eyes[1].addChildNode(node)
            default:
                node.transform = SCNMatrix4(m11: k[0], m12: k[1], m13: k[2], m14: k[3], m21: k[4], m22: k[5], m23: k[6], m24: k[7],
                                            m31: k[8], m32: k[9], m33: k[10], m34: k[11], m41: k[12], m42: k[13], m43: k[14], m44: k[15])
                (p.id.hasPrefix("leg") ? model : figure).addChildNode(node)
            }
        }
        func light(_ type: SCNLight.LightType, _ power: CGFloat, _ turn: SCNVector3 = SCNVector3Zero) {
            let n = SCNNode(); n.light = SCNLight(); n.light!.type = type; n.light!.intensity = power; n.eulerAngles = turn; scene.rootNode.addChildNode(n)
        }
        light(.ambient, 430)
        light(.directional, 660, SCNVector3(-0.75, -0.55, 0))   // from the upper left, as the 2D characters are lit
        light(.directional, 130, SCNVector3(-0.1, 0.9, 0))
        // As large and as high in the window as the 2D robot: 100 mm of design are 154 points.
        let lens: CGFloat = 16, half = BuddyArt.size.height / 2 / 1.54
        camera.camera = SCNCamera(); camera.camera!.fieldOfView = lens; camera.camera!.zNear = 50; camera.camera!.zFar = 1000
        let far = half / tan(lens / 2 * .pi / 180), tip: CGFloat = 0.17
        let middle = half - 17.8 / 1.54
        camera.position = SCNVector3(0, middle + far * sin(tip), far * cos(tip)); camera.eulerAngles.x = -tip
        scene.rootNode.addChildNode(camera)
        pose(.rest)
    }

    func pose(_ p: Pose) {
        SCNTransaction.begin(); SCNTransaction.disableActions = true
        figure.eulerAngles.z = -0.36 + 0.14 * p.sway   // stands a little turned, so that its depth shows
        // Up is half a turn about the shoulder; the wave tips it from side to side.
        arm.eulerAngles = p.up ? SCNVector3(-Double.pi, 0.22 * p.wave, 0) : SCNVector3Zero
        for e in eyes { e.scale = SCNVector3(1, 1, p.blink > 0.45 ? 0.22 : 1) }
        SCNTransaction.commit()
    }
}

/// Drawn live, one picture for each pose and none while nothing moves: SCNRenderer into a Metal layer. SCNView draws by its own
/// clock, which gave 20 or 60 pictures a second here for 30 poses, never 30.
final class Live: Actor {
    let view = NSView(); private(set) var drawn = 0
    private let robot: Robot, layer = CAMetalLayer(), device = MTLCreateSystemDefaultDevice()!, queue: MTLCommandQueue, renderer: SCNRenderer
    private let smooth: MTLTexture, depth: MTLTexture
    init(dir: String, scale: CGFloat) {
        robot = Robot(file: dir + "/robot.mesh"); queue = device.makeCommandQueue()!
        renderer = SCNRenderer(device: device, options: nil); renderer.scene = robot.scene; renderer.pointOfView = robot.camera
        let w = Int(BuddyArt.size.width * scale), h = Int(BuddyArt.size.height * scale)
        view.wantsLayer = true
        layer.device = device; layer.pixelFormat = .bgra8Unorm_srgb; layer.isOpaque = false; layer.framebufferOnly = true
        layer.maximumDrawableCount = 2; layer.contentsScale = scale; layer.drawableSize = CGSize(width: w, height: h)
        layer.frame = CGRect(origin: .zero, size: BuddyArt.size); view.layer!.addSublayer(layer)
        func texture(_ f: MTLPixelFormat, _ device: MTLDevice) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.textureType = .type2DMultisample; d.sampleCount = 4; d.usage = .renderTarget; d.storageMode = .memoryless   // lives only inside the GPU
            return device.makeTexture(descriptor: d)!
        }
        smooth = texture(.bgra8Unorm_srgb, device); depth = texture(.depth32Float, device)
    }
    func show(_ p: Pose, _ i: Int) {
        robot.pose(p)
        guard let to = layer.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = smooth; pass.colorAttachments[0].resolveTexture = to.texture
        pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .multisampleResolve; pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .dontCare; pass.depthAttachment.clearDepth = 1
        renderer.render(atTime: 0, viewport: CGRect(origin: .zero, size: layer.drawableSize), commandBuffer: buffer, passDescriptor: pass)
        buffer.present(to); buffer.commit(); drawn += 1
    }
    func breathe() { startBreath(layer, feet: 14 - BuddyArt.size.height / 2) }
}

func bake(into dir: String) {
    let robot = Robot(file: dir + "/robot.mesh"), r = SCNRenderer(device: nil, options: nil)
    r.scene = robot.scene; r.pointOfView = robot.camera
    let size = CGSize(width: BuddyArt.size.width * 2, height: BuddyArt.size.height * 2)
    for i in 0...Pose.count {
        robot.pose(i == Pose.count ? .rest : .at(i))
        let img = r.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
        let rep = NSBitmapImageRep(cgImage: img.cgImage(forProposedRect: nil, context: nil, hints: nil)!)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: String(format: "%@/frame-%02d.png", dir, i)))
    }
}

/// Today's robot beside the 3D one, at rest and waving, on a light and a dark ground: DIR/compare.png, 2 pixels a point.
func compare(in dir: String) {
    let w = Int(BuddyArt.size.width) * 2, h = Int(BuddyArt.size.height) * 2
    let c = CGContext(data: nil, width: w * 4, height: h * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
    let look = BuddyLook()
    func flat(_ p: Pose) -> CGImage {
        let (f, g) = Flat.params(p)
        return BuddyArt.picture(scale: 2, look, shadow: true) { pen in look.character.drawBody(pen, f); look.character.drawFace(pen, .bored, f, g, p.blink) }!
    }
    func solid(_ i: Int) -> CGImage { NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: String(format: "%@/frame-%02d.png", dir, i))))!.cgImage! }
    let row = [flat(.rest), solid(Pose.count), flat(.at(4)), solid(4)]
    for (y, ground) in [(1, 0.93), (0, 0.16)] {
        c.setFillColor(CGColor(gray: ground, alpha: 1)); c.fill(CGRect(x: 0, y: y * h, width: w * 4, height: h))
        for (x, img) in row.enumerated() { c.draw(img, in: CGRect(x: x * w, y: y * h, width: w, height: h)) }
    }
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + "/compare.png"))
}
