import AppKit
import IOSurface
import Metal
import SceneKit
import simd

/// A solid character: a puppet with joints, made of shapes that are built in code, in the canvas units of BuddyPen: x to the right
/// and y up from the middle of the canvas (100, 100), z towards you. Its face is the one BuddyCast draws, painted on the front of the
/// head, so every mood works. A picture is made only when something changed; standing still it costs nothing.
///
/// Here is what all of them share: the scene, the lights, the lens, the picture, the arms, the book and the glass. Who it is comes
/// from a subclass: SolidCat (BuddyCat3D.swift), SolidArchi (BuddyArchi.swift).
class Buddy3D {
    private static var kept: [BuddyCharacter: (model: Buddy3D, used: Double)] = [:]
    /// As on a Mac without a graphics processor, for the tests.
    static var off = false
    /// nil without a graphics processor, and for a flat character. Let go after a minute without a new picture (another
    /// character, or asleep).
    static func model(_ who: BuddyCharacter) -> Buddy3D? {
        if off { return nil }
        let now = ProcessInfo.processInfo.systemUptime
        if let k = kept[who] { kept[who] = (k.model, now); return k.model }
        let made: Buddy3D? = switch who { case .cat3d: SolidCat(); case .archi: SolidArchi(); default: nil }
        if let made { kept[who] = (made, now); rest(who, after: 60) }
        return made
    }
    private static func rest(_ who: BuddyCharacter, after s: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + s) {
            let left = 60 - (ProcessInfo.processInfo.systemUptime - (kept[who]?.used ?? 0))
            if left <= 0 { kept[who] = nil } else { rest(who, after: left + 1) }
        }
    }

    typealias V = SIMD3<Float>
    /// The measures of a character: where it bends, and where its hands go.
    struct Form {
        var neck: V, hips: V
        /// The piece of the canvas that is painted on the head.
        var mask: CGRect
        /// The right shoulder; the left one mirrors it. Upper arm and forearm together: reaching further, it stretches a little, as cartoons do.
        var shoulder: V, arm: Float, sleeve: (Float, Float, Float)
        /// The right hand on a page, at the temple and at the ear; the middle of the book, and of the glass before a sip.
        var page: V, temple: V, ear: V, book: V, cup: V
        /// How far down an idle arm points, in degrees.
        var hang: Float = -60
        /// How much shorter than its length the arm hangs: the bend of the elbow.
        var slack: Float = 9
        /// Its hand from there, when a holiday scene borrows the arm.
        var idle = V(17.5, -30.3, 7)
    }
    let form: Form
    private let device: MTLDevice, queue: MTLCommandQueue, renderer: SCNRenderer
    let scene = SCNScene()
    private let camera = SCNNode()
    /// Everything; the part above the hips; the head on its neck; the legs at their hips; the arms at their shoulders, and what they hold.
    let figure = SCNNode(), torso = SCNNode(), head = SCNNode(), legs = [SCNNode(), SCNNode()], arms = [SCNNode(), SCNNode()], paws = [SCNNode(), SCNNode()]
    /// The round of the head, and the body: what covers the shoulder of an arm.
    var skull: [SCNNode] = [], trunk: [SCNNode] = []
    private let book = SCNNode(), leaf = SCNNode(), glass = SCNNode()
    /// The front of the head, and the arms.
    let face = SCNMaterial(), sleeve = SCNMaterial()
    private let cover = SCNMaterial()
    private var turn: CGFloat?, armShown: [[V]] = [[], []]
    private var target: (color: MTLTexture, smooth: MTLTexture, depth: MTLTexture)?
    private var skin: (texture: MTLTexture, context: CGContext, density: CGFloat, turn: CGFloat, coat: Data)?
    /// The face that is painted on the head now.
    private var worn: (who: BuddyCharacter, mood: Mood, params: FaceParams, gaze: [CGVector], blink: Double)?
    private static let far: CGFloat = 620, eyeHeight: CGFloat = 14

    init?(_ form: Form) {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        self.form = form; device = d; queue = q; renderer = SCNRenderer(device: d, options: nil)
        scene.rootNode.addChildNode(figure)
        figure.position = SCNVector3(form.hips); figure.pivot = SCNMatrix4MakeTranslation(0, CGFloat(form.hips.y), 0)
        head.position = SCNVector3(form.neck); head.pivot = SCNMatrix4MakeTranslation(0, CGFloat(form.neck.y), 0)
        figure.addChildNode(torso); torso.addChildNode(head)
        for m in [face, sleeve, cover] { Self.soft(m) }
        build()
        for i in 0...1 { figure.addChildNode(legs[i]); torso.addChildNode(arms[i]); torso.addChildNode(paws[i]) }
        things(); lights()
        camera.camera = SCNCamera(); camera.position = SCNVector3(0, Self.eyeHeight, Self.far)
        scene.rootNode.addChildNode(camera)
        renderer.scene = scene; renderer.pointOfView = camera
    }

    // MARK: What a character says for itself

    /// Its shapes: into `head`, `torso`, `legs`, `paws`, and `skull` and `trunk`.
    func build() {}
    /// Everything that depends only on the chosen colour.
    func dye(_ turn: CGFloat) {}
    /// The front of the head, without the face.
    func coat(_ pen: BuddyPen) {}
    /// How far a hand turns about its own arm where it is (from the shoulder), and how much it droops (0...1).
    func wrist(_ i: Int, _ hand: V) -> (turn: Float, droop: Float) { (0, 0) }
    /// The picture on its book, on a cover of 40 × 44.
    func emblem(_ pen: BuddyPen) {}

    /// Soft, like felt.
    static func soft(_ m: SCNMaterial) {
        m.lightingModel = .blinn; m.specular.contents = NSColor(white: 0.17, alpha: 1); m.shininess = 0.3; m.isDoubleSided = false
        m.diffuse.wrapS = .clamp; m.diffuse.wrapT = .clamp; m.diffuse.mipFilter = .none
    }
    /// A leg turns about its hip.
    func hip(_ i: Int, _ at: V) { legs[i].position = SCNVector3(at); legs[i].pivot = SCNMatrix4MakeTranslation(CGFloat(at.x), CGFloat(at.y), CGFloat(at.z)) }

    // MARK: Shapes

    /// A grid of points over `u` and `v` (0...1). Normals point away from `centre(u)`.
    static func surface(_ nu: Int, _ nv: Int, _ material: SCNMaterial, canvas: CGRect? = nil, centre: (Float) -> V, _ at: (Float, Float) -> V) -> SCNNode {
        var points: [V] = [], normals: [V] = [], uv: [SIMD2<Float>] = [], index: [UInt16] = []
        for i in 0...nu { for j in 0...nv {
            let u = Float(i) / Float(nu), v = Float(j) / Float(nv), p = at(u, v), e: Float = 0.004
            // Just off the poles, where all of v is one point.
            let uu = min(max(u, 0.012), 0.988)
            var n = simd_cross(at(min(1, uu + e), v) - at(uu - e, v), at(uu, v + e) - at(uu, v - e))
            n = simd_length(n) > 1e-9 ? simd_normalize(n) : V(0, 1, 0)
            if simd_dot(n, at(uu, v) - centre(uu)) < 0 { n = -n }
            points.append(p); normals.append(n)
            uv.append(canvas.map { SIMD2((p.x + 100 - Float($0.minX)) / Float($0.width), (100 - p.y - Float($0.minY)) / Float($0.height)) } ?? SIMD2(v, u))
        } }
        func add(_ a: Int, _ b: Int, _ c: Int) {
            let n = simd_cross(points[b] - points[a], points[c] - points[a])
            guard simd_length(n) > 1e-7 else { return }
            index += (simd_dot(n, normals[a]) > 0 ? [a, b, c] : [a, c, b]).map(UInt16.init)
        }
        for i in 0..<nu { for j in 0..<nv { let a = i * (nv + 1) + j, b = a + nv + 1; add(a, b, a + 1); add(a + 1, b, b + 1) } }
        let g = SCNGeometry(sources: [source(points, .vertex), source(normals, .normal), source(uv, .texcoord)],
                            elements: [SCNGeometryElement(indices: index, primitiveType: .triangles)])
        g.materials = [material]
        return SCNNode(geometry: g)
    }

    private static func source(_ p: [V], _ s: SCNGeometrySource.Semantic) -> SCNGeometrySource {
        SCNGeometrySource(data: p.withUnsafeBytes { Data($0) }, semantic: s, vectorCount: p.count, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<V>.stride)
    }
    private static func source(_ p: [SIMD2<Float>], _ s: SCNGeometrySource.Semantic) -> SCNGeometrySource {
        SCNGeometrySource(data: p.withUnsafeBytes { Data($0) }, semantic: s, vectorCount: p.count, usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8)
    }

    static func ball(_ c: V, _ r: V, _ material: SCNMaterial, _ n: Int = 14) -> SCNNode {
        surface(n, n * 2, material, centre: { _ in c }) { u, v in
            let a = u * .pi, b = v * 2 * .pi
            return c + r * V(sin(a) * cos(b), cos(a), sin(a) * sin(b))
        }
    }

    /// The corners and the paint of a limb never change, only its points do: made once for each number of rings.
    private static var skeins: [Int: (uv: SCNGeometrySource, corners: SCNGeometryElement)] = [:]
    private static let around = 12
    private static let circle: [SIMD2<Float>] = (0...around).map { let a = Float($0) / Float(around) * 2 * .pi; return SIMD2(cos(a), sin(a)) }
    private static func skein(_ n: Int) -> (uv: SCNGeometrySource, corners: SCNGeometryElement) {
        if let s = skeins[n] { return s }
        var uv: [SIMD2<Float>] = [], index: [UInt16] = []
        for i in 0...n { for j in 0...around { uv.append(SIMD2(Float(j) / Float(around), Float(i) / Float(n))) } }
        for i in 0..<n { for j in 0..<around { let a = i * (around + 1) + j, b = a + around + 1; index += [a, b, a + 1, a + 1, b, b + 1].map(UInt16.init) } }
        let s = (source(uv, .texcoord), SCNGeometryElement(indices: index, primitiveType: .triangles))
        skeins[n] = s
        return s
    }

    /// A round, bending limb through four points, as BuddyPen.stroke: `widths` at the start, the middle and the end. The arms
    /// and the tail are made anew for every picture of a movement, so this counts.
    static func limb(_ q: [V], _ widths: (Float, Float, Float), _ material: SCNMaterial, _ n: Int = 20) -> SCNGeometry {
        let cap: Float = 0.14, c1 = (q[1] - q[0]) * 3, c2 = (q[2] - q[1]) * 3 - c1, c3 = q[3] - q[0] - c1 - c2
        var points: [V] = [], normals: [V] = []
        points.reserveCapacity((n + 1) * (around + 1)); normals.reserveCapacity((n + 1) * (around + 1))
        for i in 0...n {
            // The first and the last seventh are the round ends.
            let u = Float(i) / Float(n), end: Float = u < cap ? -1 : u > 1 - cap ? 1 : 0
            let t = min(1, max(0, (u - cap) / (1 - 2 * cap))), w = 1 - t, a = end == 0 ? 0 : (end < 0 ? 1 - u / cap : (u - 1 + cap) / cap) * .pi / 2
            let r = (2 * w * (w - 0.5) * widths.0 + 4 * w * t * widths.1 + 2 * t * (t - 0.5) * widths.2) / 2, k = min(max(t, 0.03), 0.97)
            let way = simd_normalize(c1 + c2 * (2 * k) + c3 * (3 * k * k)), side = simd_normalize(simd_cross(way, V(0, 0.02, 1))), up = simd_cross(side, way)
            let middle = q[0] + (c1 + (c2 + c3 * t) * t) * t, tip = way * (end * sin(a)), slim = cos(a)
            for c in circle { let out = (side * c.x + up * c.y) * slim + tip; points.append(middle + out * r); normals.append(simd_length_squared(out) > 0 ? out : tip) }
        }
        let s = skein(n), g = SCNGeometry(sources: [source(points, .vertex), source(normals, .normal), s.uv], elements: [s.corners])
        g.materials = [material]
        return g
    }
    static func tube(_ q: [V], _ widths: (Float, Float, Float), _ material: SCNMaterial, _ n: Int = 20) -> SCNNode { SCNNode(geometry: limb(q, widths, material, n)) }

    /// From the canvas (y down) to the model.
    static func on(_ p: CGPoint, _ z: Float) -> V { V(Float(p.x) - 100, 100 - Float(p.y), z) }

    // MARK: The stage

    /// Only the main light casts a shadow: it is what lifts a hand off the cheek behind it.
    func light(_ type: SCNLight.LightType, _ power: CGFloat, _ color: NSColor, from: V = V(0, 0, 1), shadow: Bool = false) {
        let n = SCNNode(); n.light = SCNLight(); n.light!.type = type; n.light!.intensity = power; n.light!.color = color
        if shadow, let l = n.light {
            l.castsShadow = true; l.shadowMode = .forward; l.shadowMapSize = CGSize(width: 512, height: 512); l.shadowSampleCount = 4; l.shadowRadius = 3
            l.shadowColor = NSColor(srgbRed: 0.35, green: 0.12, blue: 0, alpha: 0.6); l.automaticallyAdjustsShadowProjection = false
            l.orthographicScale = 125; l.zNear = 20; l.zFar = 500; l.shadowBias = 3
        }
        n.position = SCNVector3(simd_normalize(from) * 220); n.look(at: SCNVector3Zero); scene.rootNode.addChildNode(n)
    }
    func lights() {
        light(.ambient, 660, NSColor(srgbRed: 1, green: 0.94, blue: 0.93, alpha: 1))
        light(.directional, 470, .white, from: V(-0.5, 0.8, 1.05), shadow: true)
        light(.directional, 150, NSColor(srgbRed: 1, green: 0.9, blue: 0.82, alpha: 1), from: V(0.7, -0.6, 0.8))
    }

    /// The book, open towards the reader, and the glass of water.
    private func things() {
        func plain(_ hex: Int, _ a: CGFloat = 1) -> SCNMaterial {
            let m = SCNMaterial(); m.lightingModel = .blinn; m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(hex)); m.specular.contents = NSColor(white: 0.2, alpha: 1); m.shininess = 0.4
            m.transparency = a; if a < 1 { m.writesToDepthBuffer = false; m.specular.contents = NSColor.white; m.shininess = 0.9 }
            return m
        }
        cover.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 40, height: 44), 5, turn: 0) { p in
            p.fill(CGPath(rect: CGRect(x: 0, y: 0, width: 40, height: 44), transform: nil), BuddyPen.rgb(0x4B74D9))
            p.c.setStrokeColor(BuddyPen.rgb(0xF7D27A)); p.c.setLineWidth(1.5); p.c.addPath(BuddyPen.box(4, 4, 32, 36, 3)); p.c.strokePath()
            emblem(p)
        }
        let blue = plain(0x3D62C4), paper = plain(0xFFF8E8)
        for side: CGFloat in [-1, 1] {
            let hinge = SCNNode(); hinge.eulerAngles.y = side * 0.3
            let board = SCNBox(width: 40, height: 44, length: 2.6, chamferRadius: 1.2); board.materials = [cover, blue, blue, blue, blue, blue]
            let b = SCNNode(geometry: board); b.position = SCNVector3(side * 20.5, 0, 0); hinge.addChildNode(b)
            let pages = SCNBox(width: 37, height: 40, length: 5, chamferRadius: 1); pages.materials = [paper]
            let g = SCNNode(geometry: pages); g.position = SCNVector3(side * 19.5, 0.6, -3.6); hinge.addChildNode(g)
            book.addChildNode(hinge)
        }
        let back = SCNNode(geometry: SCNCylinder(radius: 2.4, height: 44)); back.geometry!.materials = [blue]; book.addChildNode(back)
        // The page that turns goes round behind the covers, on the reader's side, and shows above them.
        let page = SCNBox(width: 34, height: 42, length: 0.7, chamferRadius: 0); page.materials = [paper]
        let q = SCNNode(geometry: page); q.position = SCNVector3(18, 6, 0); leaf.addChildNode(q); leaf.position.z = -5; book.addChildNode(leaf)

        let water = SCNNode(geometry: SCNCone(topRadius: 8.2, bottomRadius: 7, height: 15)); water.geometry!.materials = [plain(0x4FA9E8, 0.85)]; water.position.y = -4
        let cup = SCNNode(geometry: SCNCone(topRadius: 9.6, bottomRadius: 7.8, height: 26)); cup.geometry!.materials = [plain(0xDDF1FF, 0.42), plain(0xFFFFFF, 0), plain(0xDDF1FF, 0.5)]
        let rim = SCNNode(geometry: SCNTorus(ringRadius: 9.6, pipeRadius: 0.8)); rim.geometry!.materials = [plain(0xF4FBFF)]; rim.position.y = 13
        let foot = SCNNode(geometry: SCNCylinder(radius: 7.8, height: 1.6)); foot.geometry!.materials = [plain(0xB9DDF2)]; foot.position.y = -13
        water.renderingOrder = 1; cup.renderingOrder = 2
        for n in [water, cup, rim, foot] { n.castsShadow = false; glass.addChildNode(n) }
        torso.addChildNode(book); torso.addChildNode(glass)
    }

    // MARK: Paint

    /// A picture of one piece of the canvas, `density` pixels a unit.
    func paint(_ r: CGRect, _ density: CGFloat, turn: CGFloat, mirror: Bool = false, _ draw: (BuddyPen) -> Void) -> MTLTexture? {
        guard let c = Self.sheet(r, density) else { return nil }
        if mirror { c.translateBy(x: 200, y: 0); c.scaleBy(x: -1, y: 1) }
        draw(BuddyPen(c: c, turn: turn))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: c.width, height: c.height, mipmapped: false)
        d.usage = .shaderRead; d.storageMode = .shared
        guard let t = device.makeTexture(descriptor: d), let bytes = c.data else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, c.width, c.height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: c.bytesPerRow)
        return t
    }
    private static func sheet(_ r: CGRect, _ density: CGFloat) -> CGContext? {
        let w = Int(r.width * density), h = Int(r.height * density)
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        c?.translateBy(x: 0, y: CGFloat(h)); c?.scaleBy(x: density, y: -density); c?.translateBy(x: -r.minX, y: -r.minY)
        return c
    }

    // MARK: A picture

    /// From an sRGB number to light (0...1023), and back.
    private static let light: [Int] = (0...255).map { let v = Double($0) / 255; return Int(((v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)) * 1023).rounded()) }
    private static let number: [UInt8] = (0...1023).map { let l = Double($0) / 1023; return UInt8(((l <= 0.0031308 ? 12.92 * l : 1.055 * pow(l, 1 / 2.4) - 0.055) * 255).rounded()) }

    /// Draws the character over the whole bitmap behind `pen`, pixel for pixel. False when the picture could not be made.
    func draw(_ pen: BuddyPen, _ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ gaze: [CGVector], _ blink: Double, _ beat: Double) -> Bool {
        picture(pen) { density in
            guard wear(density, pen.turn, who, mood, p, gaze, blink) else { return false }
            pose(who, mood, p, gaze.first ?? .zero, beat)
            return true
        }
    }

    /// Only one arm, on its way (`k`, 0...1) from hanging to `target` on the canvas: the one a holiday scene has borrowed. The head
    /// and the body are there but leave no colour, so they still cover its shoulder.
    func drawArm(_ pen: BuddyPen, _ side: CGFloat, to target: CGPoint, _ k: CGFloat) -> Bool {
        let i = side < 0 ? 0 : 1, one = Float(side < 0 ? -1 : 1), k = Float(k)
        let solid = skull + trunk, kept = solid + [torso, head, arms[i], paws[i]]
        let unseen = (figure.childNodes + torso.childNodes + head.childNodes).filter { !kept.contains($0) }
        let were = unseen.map(\.isHidden), covers = solid.flatMap { $0.geometry?.materials ?? [] }
        defer { zip(unseen, were).forEach { $0.isHidden = $1 }; covers.forEach { $0.colorBufferWriteMask = .all }; solid.forEach { $0.renderingOrder = 0 } }
        return picture(pen) { _ in
            unseen.forEach { $0.isHidden = true }; covers.forEach { $0.colorBufferWriteMask = [] }; solid.forEach { $0.renderingOrder = -1 }
            arms[i].isHidden = false; paws[i].isHidden = false   // the body was drawn without it
            let rest = shoulder(one, 0) + form.idle * V(one, 1, 1)
            bend(i, Self.mix(rest, Self.on(target, 34), k), elbow: simd_normalize(Self.mix(V(one * 0.5, -0.1, -0.85), V(one * 0.55, -0.85, 0.1), k)), up: k)
            return true
        }
    }

    private func picture(_ pen: BuddyPen, _ set: (CGFloat) -> Bool) -> Bool {
        let c = pen.c, w = c.width, h = c.height, m = c.ctm
        guard let to = render(w, h, m, pen.turn, set, then: { _, _ in true }) else { return false }
        var data = Data(count: w * h * 4)
        data.withUnsafeMutableBytes { to.color.getBytes($0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0) }
        // The edges are mixed as light, not as sRGB numbers: put them the way a CGImage expects, or they shine.
        data.withUnsafeMutableBytes { raw in
            let q = raw.bindMemory(to: UInt8.self)
            for i in stride(from: 3, to: q.count, by: 4) where q[i] != 0 && q[i] != 255 {
                let a = Int(q[i]), light = Self.light, number = Self.number
                for k in i - 3..<i { q[k] = UInt8(Int(number[min(1023, light[Int(q[k])] * 255 / a)]) * a / 255) }
            }
        }
        guard let provider = CGDataProvider(data: data as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return false }
        c.saveGState(); c.concatenate(m.inverted()); c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); c.restoreGState()
        return true
    }

    /// Has the graphics processor draw `w` x `h` pixels of the canvas as `m` places it, and `then` whatever comes after in the same go.
    private func render(_ w: Int, _ h: Int, _ m: CGAffineTransform, _ hue: CGFloat, _ set: (CGFloat) -> Bool, then: (MTLCommandBuffer, MTLTexture) -> Bool) -> (color: MTLTexture, smooth: MTLTexture, depth: MTLTexture)? {
        guard w > 0, h > 0, let to = targets(w, h) else { return nil }
        SCNTransaction.begin(); SCNTransaction.disableActions = true
        if hue != turn { turn = hue; dye(hue) }
        // What the bitmap shows of the canvas.
        let seen = CGRect(x: 0, y: 0, width: w, height: h).applying(m.inverted())
        look(at: seen)
        guard set(max(1, min(6, m.a * 1.4))) else { SCNTransaction.commit(); return nil }
        SCNTransaction.commit()

        let pass = MTLRenderPassDescriptor(), color = pass.colorAttachments[0]!
        color.texture = to.smooth; color.resolveTexture = to.color; color.loadAction = .clear; color.storeAction = .multisampleResolve; color.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = to.depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .dontCare; pass.depthAttachment.clearDepth = 1
        guard let buffer = queue.makeCommandBuffer() else { return nil }
        renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: buffer, passDescriptor: pass)
        guard then(buffer, to.color) else { return nil }
        buffer.commit(); buffer.waitUntilCompleted()
        guard buffer.status == .completed else { return nil }
        return to
    }

    // MARK: A picture for the screen

    /// The pictures of one character on the screen, by turns: the window server may still be reading the last one.
    final class Film {
        fileprivate var frames: [(surface: IOSurface, texture: MTLTexture)] = [], next = 0, soft: MTLTexture?
    }
    /// The same picture as `BuddyArt.picture` with a shadow, but it never leaves the graphics processor. There it was copied four times,
    /// its shadow blurred and its colours matched to the display by the processor, which took more than drawing the character.
    /// `at`: from the canvas to the pixels. nil when it cannot be made: draw it the other way then.
    func film(_ film: Film, _ w: Int, _ h: Int, at m: CGAffineTransform, scale: CGFloat, turn: CGFloat, _ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ gaze: [CGVector], _ blink: Double, _ beat: Double) -> IOSurface? {
        guard w > 0, h > 0, let finish = finishing(), let frame = blank(film, w, h), let soft = film.soft else { return nil }
        // As CGContext.setShadow(offset: 1.5 down, blur: 5, black 0.28), in points.
        var shade = SIMD4<Float>(Float(2.5 * scale), Float(1.5 * scale), 0.28, 0)
        let done = render(w, h, m, turn, { density in
            guard wear(density, turn, who, mood, p, gaze, blink) else { return false }
            pose(who, mood, p, gaze.first ?? .zero, beat)
            return true
        }, then: { buffer, color in
            guard let e = buffer.makeComputeCommandEncoder() else { return false }
            let size = MTLSize(width: w, height: h, depth: 1), group = MTLSize(width: 16, height: 16, depth: 1)
            e.setBytes(&shade, length: MemoryLayout.size(ofValue: shade), index: 0)
            e.setTexture(color, index: 0); e.setTexture(soft, index: 1)
            e.setComputePipelineState(finish.blur); e.dispatchThreads(size, threadsPerThreadgroup: group)
            e.setTexture(frame.texture, index: 2)
            e.setComputePipelineState(finish.lay); e.dispatchThreads(size, threadsPerThreadgroup: group)
            e.endEncoding()
            return true
        })
        return done == nil ? nil : frame.surface
    }

    private func blank(_ film: Film, _ w: Int, _ h: Int) -> (surface: IOSurface, texture: MTLTexture)? {
        if film.frames.first.map({ $0.texture.width != w || $0.texture.height != h }) ?? true {
            film.frames = []; film.next = 0
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: w, height: h, mipmapped: false)
            d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
            film.soft = device.makeTexture(descriptor: d)
            for _ in 0..<3 {
                guard let s = IOSurface(properties: [.width: w, .height: h, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]) else { film.frames = []; return nil }
                if let sRGB = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(s, kIOSurfaceColorSpace, sRGB) }
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
                d.usage = .shaderWrite; d.storageMode = .shared
                guard let t = device.makeTexture(descriptor: d, iosurface: s, plane: 0) else { film.frames = []; return nil }
                film.frames.append((s, t))
            }
        }
        // The oldest one, or another when the window server still holds it.
        let order = (0..<film.frames.count).map { (film.next + $0) % film.frames.count }
        let last = (film.next + film.frames.count - 1) % film.frames.count
        let i = order.first { $0 != last && !film.frames[$0].surface.isInUse } ?? film.next
        film.next = (i + 1) % film.frames.count
        return film.frames[i]
    }

    private var finisher: (blur: MTLComputePipelineState, lay: MTLComputePipelineState)?, unfinished = false
    private func finishing() -> (blur: MTLComputePipelineState, lay: MTLComputePipelineState)? {
        if finisher != nil || unfinished { return finisher }
        if let l = try? device.makeLibrary(source: Self.finish, options: nil), let a = l.makeFunction(name: "blur"), let b = l.makeFunction(name: "lay"),
           let blur = try? device.makeComputePipelineState(function: a), let lay = try? device.makeComputePipelineState(function: b) { finisher = (blur, lay) }
        unfinished = finisher == nil
        return finisher
    }
    /// The shadow, blurred sideways and then down, under the character. Its edges are mixed as light, not as sRGB numbers: they are put
    /// the way the screen expects them, or they shine.
    private static let finish = """
    #include <metal_stdlib>
    using namespace metal;
    constexpr sampler s(coord::pixel, address::clamp_to_zero, filter::linear);
    static float bell(int i, float r) { return exp(-0.5 * i * i / (r * r)); }
    kernel void blur(texture2d<float> from [[texture(0)]], texture2d<float, access::write> to [[texture(1)]], constant float4 &k [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
        int n = ceil(k.x * 3); float sum = 0, all = 0;
        for (int i = -n; i <= n; i++) { float b = bell(i, k.x); all += b; sum += b * from.sample(s, float2(at) + float2(i + 0.5, 0.5)).a; }
        to.write(float4(sum / all), at);
    }
    kernel void lay(texture2d<float> from [[texture(0)]], texture2d<float> soft [[texture(1)]], texture2d<float, access::write> to [[texture(2)]], constant float4 &k [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
        int n = ceil(k.x * 3); float sum = 0, all = 0;
        for (int i = -n; i <= n; i++) { float b = bell(i, k.x); all += b; sum += b * soft.sample(s, float2(at) + float2(0.5, i + 0.5 - k.y)).r; }
        float4 c = from.read(at);
        float3 l = c.a > 0 ? min(c.rgb / c.a, 1.0) : 0, g = select(1.055 * pow(l, 1 / 2.4) - 0.055, 12.92 * l, l <= 0.0031308);
        to.write(float4(g * c.a, c.a + (1 - c.a) * k.z * sum / all), at);
    }
    """

    /// A long lens in front of the canvas: `r` of it fills the picture.
    private func look(at r: CGRect) {
        let l = r.minX - 100, rr = r.maxX - 100, t = 100 - r.minY - Self.eyeHeight, b = 100 - r.maxY - Self.eyeHeight, d = Self.far, n: CGFloat = 300, f: CGFloat = 1000
        var m = SCNMatrix4()
        m.m11 = 2 * d / (rr - l); m.m22 = 2 * d / (t - b); m.m31 = (rr + l) / (rr - l); m.m32 = (t + b) / (t - b)
        m.m33 = -(f + n) / (f - n); m.m34 = -1; m.m43 = -2 * f * n / (f - n)
        camera.camera!.projectionTransform = m
    }

    private func targets(_ w: Int, _ h: Int) -> (color: MTLTexture, smooth: MTLTexture, depth: MTLTexture)? {
        if let t = target, t.color.width == w, t.color.height == h { return t }
        func make(_ f: MTLPixelFormat, many: Bool) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.usage = many ? .renderTarget : [.renderTarget, .shaderRead]; d.storageMode = many ? .private : .shared
            if many { d.textureType = .type2DMultisample; d.sampleCount = 4; if device.supportsFamily(.apple1) { d.storageMode = .memoryless } }
            return device.makeTexture(descriptor: d)
        }
        guard let c = make(.bgra8Unorm_srgb, many: false), let s = make(.bgra8Unorm_srgb, many: true), let z = make(.depth32Float, many: true) else { return nil }
        target = (c, s, z)
        return target
    }

    /// Paints this moment's face on the head.
    private func wear(_ density: CGFloat, _ turn: CGFloat, _ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ gaze: [CGVector], _ blink: Double) -> Bool {
        if skin?.density != density || skin?.turn != turn {
            guard let c = Self.sheet(form.mask, density) else { return false }
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: c.width, height: c.height, mipmapped: false)
            d.usage = .shaderRead; d.storageMode = .shared
            guard let t = device.makeTexture(descriptor: d) else { return false }
            coat(BuddyPen(c: c, turn: turn))
            guard let made = c.data else { return false }
            skin = (t, c, density, turn, Data(bytes: made, count: c.bytesPerRow * c.height)); face.diffuse.contents = t; worn = nil
        }
        guard let s = skin, let bytes = s.context.data else { return false }
        var q = p; q.rest = 0   // the Zs are not on its face
        // Only its body moved.
        if let w = worn, w == (who, mood, q, gaze, blink) { return true }
        worn = (who, mood, q, gaze, blink)
        let pen = BuddyPen(c: s.context, turn: turn)
        s.coat.copyBytes(to: bytes.assumingMemoryBound(to: UInt8.self), count: s.coat.count)   // a clean coat, already painted
        who.drawFace(pen, mood, q, gaze, blink)
        s.texture.replace(region: MTLRegionMake2D(0, 0, s.context.width, s.context.height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: s.context.bytesPerRow)
        return true
    }

    /// Everything that all of them do alike. A character adds its own parts after this.
    func pose(_ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ g: CGVector, _ beat: Double) {
        let gx = CGFloat(g.dx) / BuddyArt.reach.width, gy = CGFloat(g.dy) / BuddyArt.reach.height
        let rest = CGFloat(p.rest), away = CGFloat(min(1, max(0, p.away))), walk = CGFloat(min(1, p.walk)), held = CGFloat(min(1, p.held))
        // A book, a glass or a borrowed hand are flat and in front: it faces you squarely then.
        let square = 1 - CGFloat(min(1, max(p.book, p.scratch, p.glass, p.bar, abs(p.taken))))
        // Stands a little to one side, goes the way it looks, and turns its back when it sulks.
        figure.eulerAngles = SCNVector3(0.05, (-0.14 + 0.1 * gx) * square * (1 - walk) + 0.75 * walk * (gx < 0 ? -1 : 1) + away * .pi, 0)
        let nod = 0.24 * rest + 0.1 * CGFloat(p.book) - 0.16 * CGFloat(p.glass * p.sip), roll = CGFloat(p.whirl) * 0.13 * sin(CGFloat(p.roll) * 0.6) + (mood == .curious ? -0.07 : 0) + CGFloat(p.flail) * 0.08 - 0.13 * CGFloat(p.scratch)
        head.eulerAngles = SCNVector3(-0.2 * gy + nod, (0.34 * gx) * (0.45 + 0.55 * square) - 0.3 * walk * (gx < 0 ? -1 : 1), roll)
        head.position = SCNVector3(0, CGFloat(form.neck.y) - 7 * rest, 3 * rest)
        for (i, side) in [CGFloat(-1), 1].enumerated() {
            legs[i].eulerAngles = SCNVector3(-side * CGFloat(p.stride) * 0.62 * walk - (0.2 + side * CGFloat(p.kick) * 0.5) * held, 0, 0)
        }
        for i in 0...1 { reach(i, who, mood, p, beat) }
        hold(p, beat)
    }

    // MARK: Arms

    private func shoulder(_ side: Float, _ up: Float) -> V { form.shoulder * V(side, 1, 1) + V(0, 4 * up, 0) }
    static func mix(_ a: V, _ b: V, _ k: Float) -> V { a + (b - a) * k }

    /// Where a hand goes and which way its elbow points, for this moment of the mood.
    private func reach(_ i: Int, _ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ beat: Double) {
        let side: Float = i == 0 ? -1 : 1, t = Float(beat)
        let gone = p.taken == Double(side)
        arms[i].isHidden = gone; paws[i].isHidden = gone
        if gone { return }
        if p.bar > 0.02 {
            let h = who.barHand(p), to = Self.on(CGPoint(x: 100 + CGFloat(side) * (h.x - 100), y: h.y), -4)
            return bend(i, to, elbow: V(side, 0, -0.3), up: 1)
        }
        let walk = Float(min(1, p.walk)), held = Float(min(1, p.held))
        // Up and down is a turn about the shoulder, so the hand goes round in an arc.
        var k = Float(p.arms) + side * Float(p.flail) * (1 - walk), sweep: Float = 0, wave: Float = 0
        if mood == .talking, beat > 0 { k += 0.17 * sin(t * 3.1 + side * 0.9) + 0.07 * sin(t * 5.3 + side); sweep = 0.35 + 0.3 * sin(t * 2.3 - side) }   // talks with its hands
        if mood == .happy, beat > 0, side > 0 { wave = sin(t * 2 * .pi * 2.1) * min(1, t * 5) * min(1, max(0, (Float(Beat.wave) - t) * 2.5)) }
        if mood == .giggling, beat > 0 { k += 0.09 * sin(t * 19 + side) }
        if mood == .eating { k = 0.35; sweep = 1.0 }   // both hands before its mouth
        k = min(1, max(0, k))
        let s = shoulder(side, k), angle = (form.hang + (38 - form.hang) * k + 13 * wave) * .pi / 180, far = form.arm - form.slack + (4 + form.slack) * k
        var h = V(side * cos(angle) * far, sin(angle) * far, 7 + 15 * k), pole = simd_normalize(Self.mix(V(side * 0.5, -0.1, -0.85), V(side * 0.55, -0.85, 0.1), k))
        // Forward and back: with each step, against the leg on the same side; kicking about while it is carried.
        let swing = sweep - walk * side * Float(p.stride) * 0.75 + held * side * Float(p.kick) * 0.35, c = cos(swing), n = sin(swing)
        if walk > 0 || held > 0 || sweep != 0 { h = V(h.x, h.y * c, h.z + abs(h.y) * n) }
        if mood == .eating { h.x *= 0.55; h.z += 22 }
        h += s
        // Something in the hands.
        let book = Float(min(1, p.book)), scratch = side > 0 ? Float(min(1, p.scratch)) : 0, sip = side > 0 ? Float(min(1, p.glass)) : 0
        if book > 0.02 { h = Self.mix(h, form.page * V(side, 1, 1), book); pole = simd_normalize(Self.mix(pole, V(side * 0.8, -0.5, 0), book)) }
        if scratch > 0.02 {
            // The head leans into the paw, which rubs: across at the temple, up and down at the ear.
            let rub = sin(t * 2 * .pi * 2.5), ear = Float(p.ear)
            let spot = Self.mix(form.temple + V(rub * 4, rub * 1.5, 0), form.ear + V(0, rub * 5, 0), ear)
            h = Self.mix(h, spot, scratch); pole = simd_normalize(Self.mix(pole, V(0.9, -0.5, 0.1), scratch))
        }
        if sip > 0.02 { h = Self.mix(h, cup(Float(p.sip)) + V(10, -5, -2), sip); pole = simd_normalize(Self.mix(pole, V(0.8, -0.7, 0), sip)) }
        bend(i, h, elbow: pole, up: k)
    }

    /// Bends the arm at the elbow so that the paw is at `hand`.
    func bend(_ i: Int, _ hand: V, elbow pole: V, up: Float = 0) {
        let side: Float = i == 0 ? -1 : 1, s = shoulder(side, up), d = simd_length(hand - s), way = (hand - s) / max(d, 0.01)
        let half = max(form.arm, d * 1.03) / 2, out = simd_normalize(pole - way * simd_dot(pole, way))
        let e = s + way * (d / 2) + out * sqrt(max(0, half * half - d * d / 4))
        let shown = [s, e, hand]
        if armShown[i] == shown { return }
        armShown[i] = shown
        // A curve through shoulder, elbow and wrist, with the bend close to the elbow.
        let knee = (e - (s + hand) * 0.125) / 0.75
        arms[i].geometry = Self.limb([s, Self.mix(knee, s, 0.12), Self.mix(knee, hand, 0.12), hand], form.sleeve, sleeve, 22)
        let w = wrist(i, hand - s)
        var y = -simd_normalize(hand - e)
        if w.droop > 0 { y = simd_normalize(Self.mix(y, V(0, 1, 0), w.droop)) }
        let ahead = V(0, 0.35, 1), z = simd_normalize(ahead - y * simd_dot(ahead, y)), x = simd_cross(y, z)
        paws[i].simdPosition = hand; paws[i].simdOrientation = simd_quatf(simd_float3x3(x, y, z))
        if w.turn != 0 { paws[i].simdOrientation *= simd_quatf(angle: w.turn, axis: V(0, 1, 0)) }
    }

    /// The middle of the glass: beside the mouth, and up to it with each sip.
    private func cup(_ sip: Float) -> V { form.cup + V(-8, 7, 0) * sip }

    private func hold(_ p: FaceParams, _ beat: Double) {
        let b = CGFloat(min(1, max(0, p.book))), g = CGFloat(min(1, max(0, p.glass)))
        book.isHidden = b < 0.02; glass.isHidden = g < 0.02
        if b >= 0.02 {
            book.position = SCNVector3(0, CGFloat(form.book.y) - 14 * (1 - b), CGFloat(form.book.z)); book.eulerAngles.x = -0.2
            book.scale = SCNVector3(b, b, b)
            let turn = CGFloat(beat.truncatingRemainder(dividingBy: 1))
            leaf.isHidden = turn < 0.01
            leaf.eulerAngles.y = 0.3 + turn * (.pi - 0.6)
        }
        if g >= 0.02 {
            glass.simdPosition = cup(Float(p.sip)); glass.eulerAngles = SCNVector3(0, 0, 0.16 + 0.95 * CGFloat(p.sip))
            glass.scale = SCNVector3(g, g, g)
        }
    }
}

extension SCNVector3 { init(_ v: SIMD3<Float>) { self.init(CGFloat(v.x), CGFloat(v.y), CGFloat(v.z)) } }
