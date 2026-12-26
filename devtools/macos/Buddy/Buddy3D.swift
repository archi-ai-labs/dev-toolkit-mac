import AppKit
import Metal
import SceneKit
import simd

/// The solid cat. Its shapes are made here, in the canvas units of BuddyPen: x to the right and y up from the middle of the
/// canvas (100, 100), z towards you. The face is the flat cat's own, painted on the front of the head, so every mood works.
/// A picture is made only when something changed; standing still it costs nothing.
final class Buddy3D {
    private static var kept: Buddy3D?
    private static var used = 0.0
    /// nil without a graphics processor. Let go after a minute without a new picture (another character, or asleep).
    static var shared: Buddy3D? {
        used = ProcessInfo.processInfo.systemUptime
        if kept == nil { kept = Buddy3D(); if kept != nil { rest(after: 60) } }
        return kept
    }
    private static func rest(after s: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + s) {
            let left = 60 - (ProcessInfo.processInfo.systemUptime - used)
            if left <= 0 { kept = nil } else { rest(after: left + 1) }
        }
    }

    private typealias V = SIMD3<Float>
    private let device: MTLDevice, queue: MTLCommandQueue, renderer: SCNRenderer
    private let scene = SCNScene(), camera = SCNNode()
    /// Everything; the part above the hips; the head on its neck; the legs at their hips; the arms at their shoulders, and what they hold.
    private let figure = SCNNode(), torso = SCNNode(), head = SCNNode(), legs = [SCNNode(), SCNNode()], arms = [SCNNode(), SCNNode()], paws = [SCNNode(), SCNNode()], tail = SCNNode()
    private var trunk: [SCNNode] = []
    private let book = SCNNode(), leaf = SCNNode(), glass = SCNNode()
    private let face = SCNMaterial(), back = SCNMaterial(), fur = SCNMaterial(), ear = SCNMaterial(), belly = SCNMaterial(), rump = SCNMaterial(), feet = SCNMaterial(), nose = SCNMaterial(), hair = SCNMaterial(), ringed = SCNMaterial(), cover = SCNMaterial(), sleeve = SCNMaterial()
    private var turn: CGFloat?, armShown: [[V]] = [[], []], tailShown: Float?
    private var target: (color: MTLTexture, smooth: MTLTexture, depth: MTLTexture)?
    private var skin: (texture: MTLTexture, context: CGContext, density: CGFloat, turn: CGFloat, coat: Data)?

    /// The piece of the canvas that is painted on the head, and on the body.
    private static let mask = CGRect(x: 28, y: 32, width: 144, height: 112), coat = CGRect(x: 60, y: 110, width: 80, height: 76), lobe = CGRect(x: 30, y: 12, width: 64, height: 72)
    private static let far: CGFloat = 620, eyeHeight: CGFloat = 14
    private static let neck = V(0, -20, 0), hips = V(0, -66, 0)

    private init?() {
        guard let d = MTLCreateSystemDefaultDevice(), let q = d.makeCommandQueue() else { return nil }
        device = d; queue = q; renderer = SCNRenderer(device: d, options: nil)
        build()
    }

    // MARK: Shapes

    /// A grid of points over `u` and `v` (0...1). Normals point away from `centre(u)`.
    private static func surface(_ nu: Int, _ nv: Int, _ material: SCNMaterial, canvas: CGRect? = nil, centre: (Float) -> V, _ at: (Float, Float) -> V) -> SCNNode {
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

    private static func ball(_ c: V, _ r: V, _ material: SCNMaterial, _ n: Int = 14) -> SCNNode {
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
    private static func limb(_ q: [V], _ widths: (Float, Float, Float), _ material: SCNMaterial, _ n: Int = 20) -> SCNGeometry {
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
    private static func tube(_ q: [V], _ widths: (Float, Float, Float), _ material: SCNMaterial, _ n: Int = 20) -> SCNNode { SCNNode(geometry: limb(q, widths, material, n)) }

    /// From the canvas (y down) to the model.
    private static func on(_ p: CGPoint, _ z: Float) -> V { V(Float(p.x) - 100, 100 - Float(p.y), z) }

    /// The front of the head at this place, as far as it sticks out.
    private static func skull(_ a: Float, _ b: Float) -> V {
        // a: from the top down, b: around. A little squarer than a ball, fuller at the cheeks.
        func soft(_ x: Float, _ e: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), e) }
        let y = soft(cos(a), 0.94), ring = pow(max(0, sin(a)), 0.86)
        var p = V(66 * ring * soft(cos(b), 0.94), 49 * y + 11, 50 * ring * soft(sin(b), 0.94))
        p.x *= 1 - 0.05 * y
        if p.z > 0 { let dx = p.x / 25, dy = (p.y + 15) / 14; p.z += 8 * exp(-(dx * dx + dy * dy)) }   // the muzzle
        return p
    }

    private func build() {
        scene.rootNode.addChildNode(figure)
        figure.position = SCNVector3(Self.hips); figure.pivot = SCNMatrix4MakeTranslation(0, CGFloat(Self.hips.y), 0)
        head.position = SCNVector3(Self.neck); head.pivot = SCNMatrix4MakeTranslation(0, CGFloat(Self.neck.y), 0)
        figure.addChildNode(torso); torso.addChildNode(head)
        for m in [face, back, fur, ear, belly, rump, feet, nose, hair, ringed, cover, sleeve] {
            m.lightingModel = .blinn; m.specular.contents = NSColor(white: 0.17, alpha: 1); m.shininess = 0.3; m.isDoubleSided = false
            m.diffuse.wrapS = .clamp; m.diffuse.wrapT = .clamp; m.diffuse.mipFilter = .none
        }
        nose.specular.contents = NSColor(white: 0.6, alpha: 1); nose.shininess = 0.6
        hair.lightingModel = .constant

        // Head: the front half wears the face, the back half only the coat. They meet at the sides, in one colour.
        head.addChildNode(Self.surface(32, 32, face, canvas: Self.mask, centre: { _ in V(0, 11, 0) }) { u, v in Self.skull(u * .pi, v * .pi) })
        head.addChildNode(Self.surface(24, 24, back, canvas: Self.mask, centre: { _ in V(0, 11, 0) }) { u, v in Self.skull(u * .pi, .pi + v * .pi) })
        head.addChildNode(Self.ball(V(0, -5.5, 57.5), V(5, 3.4, 3), nose, 12))
        for side: Float in [-1, 1] {
            // Ears: a wide foot, a soft tip leaning out, hollow in front.
            let foot = V(side * 36, 38, -4), tip = V(side * 48, 80, -4)
            let e = Self.surface(16, 20, ear, canvas: Self.lobe, centre: { u in foot + (tip - foot) * (u * 0.9) }) { u, v in
                let a = v * 2 * .pi, r = pow(max(0, 1 - pow(u, 1.45)), 0.62), c = foot + (tip - foot) * u
                let z = sin(a) * 11 * r
                return c + V(cos(a) * 24 * r, 0, z > 0 ? z * (0.35 + 0.65 * abs(cos(a))) : z)
            }
            if side > 0 {   // the paint is drawn for the left ear
                let g = e.geometry!.copy() as! SCNGeometry, m = ear.copy() as! SCNMaterial
                m.diffuse.contentsTransform = SCNMatrix4MakeScale(1, 1, 1); g.materials = [m]; e.geometry = g; rightEar = m
            }
            head.addChildNode(e)
            for dy: Float in [-1, 1] {
                let y: Float = -11 - dy * 4
                let w = Self.tube([V(side * 32, y, 47), V(side * 46, y + 1 - dy * 1.5, 48), V(side * 58, y + 2 - dy * 3, 44), V(side * 72, y + 2 - dy * 6, 36)], (1.7, 1.3, 0.7), hair, 16)
                w.castsShadow = false; head.addChildNode(w)
            }
        }
        // Body: an egg, wider at the bottom, with a cream belly.
        for (m, half) in [(belly, Float(0)), (rump, .pi)] {
            trunk.append(Self.surface(20, 20, m, canvas: Self.coat, centre: { _ in V(0, -50, 0) }) { u, v in
                let a = u * .pi, b = half + v * .pi, y = cos(a), w = 1 - 0.13 * y
                return V(33 * sin(a) * cos(b) * w, -48 + 31 * y, 27 * sin(a) * sin(b) * w)
            })
        }
        trunk.forEach(torso.addChildNode)
        torso.addChildNode(tail)
        for (i, side) in [Float(-1), 1].enumerated() {
            let hip = V(side * 19, -66, 2), n = legs[i]
            n.position = SCNVector3(hip); n.pivot = SCNMatrix4MakeTranslation(CGFloat(hip.x), CGFloat(hip.y), CGFloat(hip.z))
            n.addChildNode(Self.tube([hip, hip + V(0, -4, 1), hip + V(side, -7, 2), hip + V(side, -10, 3)], (22, 20, 18), fur, 14))
            n.addChildNode(Self.ball(V(side * 21, -80, 10), V(14.5, 8.5, 17), feet))
            figure.addChildNode(n)
            torso.addChildNode(arms[i]); torso.addChildNode(paws[i])
            // A paw: a soft ball and three toes. Its fingers point down (-y), their tops to the front (z).
            paws[i].addChildNode(Self.ball(V(0, 0, 0), V(8.4, 8.6, 8), feet, 10))
            for x: Float in [-1, 0, 1] { paws[i].addChildNode(Self.ball(V(x * 4.7, -5.6 + abs(x) * 1.3, 2.6), V(3.5, 3.9, 3.7), feet, 6)) }
        }
        things()
        // Only the main light casts a shadow: it is what lifts a paw off the cheek behind it.
        func light(_ type: SCNLight.LightType, _ power: CGFloat, _ color: NSColor, from: V = V(0, 0, 1), shadow: Bool = false) {
            let n = SCNNode(); n.light = SCNLight(); n.light!.type = type; n.light!.intensity = power; n.light!.color = color
            if shadow, let l = n.light {
                l.castsShadow = true; l.shadowMode = .forward; l.shadowMapSize = CGSize(width: 512, height: 512); l.shadowSampleCount = 4; l.shadowRadius = 3
                l.shadowColor = NSColor(srgbRed: 0.35, green: 0.12, blue: 0, alpha: 0.6); l.automaticallyAdjustsShadowProjection = false
                l.orthographicScale = 125; l.zNear = 20; l.zFar = 500; l.shadowBias = 3
            }
            n.position = SCNVector3(simd_normalize(from) * 220); n.look(at: SCNVector3Zero); scene.rootNode.addChildNode(n)
        }
        light(.ambient, 660, NSColor(srgbRed: 1, green: 0.94, blue: 0.93, alpha: 1))
        light(.directional, 470, .white, from: V(-0.5, 0.8, 1.05), shadow: true)
        light(.directional, 150, NSColor(srgbRed: 1, green: 0.9, blue: 0.82, alpha: 1), from: V(0.7, -0.6, 0.8))
        camera.camera = SCNCamera(); camera.position = SCNVector3(0, Self.eyeHeight, Self.far)
        scene.rootNode.addChildNode(camera)
        renderer.scene = scene; renderer.pointOfView = camera
    }
    private var rightEar = SCNMaterial()

    /// The book, open towards the cat, and the glass of water.
    private func things() {
        func plain(_ hex: Int, _ a: CGFloat = 1) -> SCNMaterial {
            let m = SCNMaterial(); m.lightingModel = .blinn; m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(hex)); m.specular.contents = NSColor(white: 0.2, alpha: 1); m.shininess = 0.4
            m.transparency = a; if a < 1 { m.writesToDepthBuffer = false; m.specular.contents = NSColor.white; m.shininess = 0.9 }
            return m
        }
        cover.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 40, height: 44), 5, turn: 0) { p in
            p.fill(CGPath(rect: CGRect(x: 0, y: 0, width: 40, height: 44), transform: nil), BuddyPen.rgb(0x4B74D9))
            p.c.setStrokeColor(BuddyPen.rgb(0xF7D27A)); p.c.setLineWidth(1.5); p.c.addPath(BuddyPen.box(4, 4, 32, 36, 3)); p.c.strokePath()
            // A fish: what else would a cat read about.
            p.fill("M9 22Q18 12 27 22L33 16L33 28L27 22Q18 32 9 22Z", BuddyPen.rgb(0xF7D27A)); p.fill(BuddyPen.oval(14.5, 20.6, 1.4, 1.4), BuddyPen.rgb(0x2B4AA3))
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
        // The page that turns goes round behind the covers, on the cat's side, and shows above them.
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
    private func paint(_ r: CGRect, _ density: CGFloat, turn: CGFloat, mirror: Bool = false, _ draw: (BuddyPen) -> Void) -> MTLTexture? {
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
    private static let top = 0xFFCB8C, low = 0xF7A556, stripe = 0xD9712A

    /// The coat of the head, without the face.
    private static func coat(_ pen: BuddyPen, front: Bool) {
        pen.fade(CGPath(rect: mask.insetBy(dx: -4, dy: -4), transform: nil), pen.t(top), pen.t(low), lean: 0)
        for (x, h) in [(86.0, 15.0), (100, 20), (114, 15)] { let y = 38.0, h = front ? h + 5 : 40; pen.line(CGPoint(x: x, y: y), CGPoint(x: x, y: y + h * 0.6), CGPoint(x: x, y: y + h), 4.6, pen.t(stripe, 0.75), ends: 0.8) }
        for side: CGFloat in [-1, 1] { for y: CGFloat in [96, 108] where !front { pen.line(CGPoint(x: 100 + side * 62, y: y), CGPoint(x: 100 + side * 48, y: y + 3), CGPoint(x: 100 + side * 34, y: y + 2), 4, pen.t(stripe, 0.55)) } }
        if front { pen.fill(BuddyPen.oval(100, 115, 27, 16.5), pen.t(0xFFF3E2, 0.96)) }
    }

    /// Everything that depends only on the chosen colour.
    private func dye(_ turn: CGFloat) {
        guard turn != self.turn else { return }
        self.turn = turn
        let pen = { (hex: Int) in NSColor(cgColor: BuddyPen.rgb(BuddyPen.turned(hex, by: turn)))! }
        fur.diffuse.contents = pen(0xFBB469); feet.diffuse.contents = pen(0xFFD2A0); nose.diffuse.contents = pen(0xF27A8A)
        hair.diffuse.contents = pen(0x9A6238)
        back.diffuse.contents = paint(Self.mask, 2, turn: turn) { Self.coat($0, front: false) }
        for m in [belly, rump] {
            m.diffuse.contents = paint(Self.coat, 3, turn: turn) { p in
                // Darker under the chin, where the head keeps the light away.
                p.fill(CGPath(rect: Self.coat.insetBy(dx: -2, dy: -2), transform: nil), p.t(0xFBB469))
                p.fade(CGPath(rect: CGRect(x: 56, y: 106, width: 88, height: 40), transform: nil), p.t(0xD98138), p.t(0xFBB469), lean: 0)
                if m === belly { p.fill(BuddyPen.oval(100, 158, 19, 16.5), p.t(0xFFF1DC, 0.95)) }
            }
        }
        for (m, mirror) in [(ear, false), (rightEar, true)] {
            let r = mirror ? CGRect(x: 200 - Self.lobe.maxX, y: Self.lobe.minY, width: Self.lobe.width, height: Self.lobe.height) : Self.lobe
            m.diffuse.contents = paint(r, 3, turn: turn, mirror: mirror) { p in
                p.fade(CGPath(rect: Self.lobe, transform: nil), p.t(0xFFC27F), p.t(0xFBB469), lean: 0)
                p.fill("M47 66Q43 42 53 30Q68 38 80 56Q64 66 47 66Z", p.t(0xFFA3A8))
            }
            if mirror { m.diffuse.contentsTransform = SCNMatrix4MakeTranslation((Self.lobe.minX - r.minX) / r.width, 0, 0) }
        }
        // Stripes on the forearm: they keep it apart from the face behind it.
        sleeve.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 8, height: 100), 3, turn: turn) { p in
            p.fade(CGPath(rect: CGRect(x: -1, y: -1, width: 10, height: 102), transform: nil), p.t(0xFBB469), p.t(0xF29D4B), lean: 0)
            for y: CGFloat in [50, 63] { p.fill(CGPath(rect: CGRect(x: -1, y: y, width: 10, height: 6), transform: nil), p.t(Self.stripe, 0.8)) }
        }
        ringed.diffuse.contents = paint(CGRect(x: 0, y: 0, width: 8, height: 100), 3, turn: turn) { p in
            p.fill(CGPath(rect: CGRect(x: -1, y: -1, width: 10, height: 102), transform: nil), p.t(0xFBAE60))
            for y: CGFloat in [44, 58, 72] { p.fill(CGPath(rect: CGRect(x: -1, y: y, width: 10, height: 6), transform: nil), p.t(Self.stripe, 0.75)) }
            p.fill(CGPath(rect: CGRect(x: -1, y: 87, width: 10, height: 14), transform: nil), p.t(0xFFE3BD))
        }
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
        let unseen = [tail, book, glass, legs[0], legs[1], arms[1 - i], paws[1 - i]] + head.childNodes.filter { $0.geometry?.firstMaterial !== face && $0.geometry?.firstMaterial !== back }
        let solid = trunk + head.childNodes.filter { $0.geometry?.firstMaterial === face || $0.geometry?.firstMaterial === back }
        let were = unseen.map(\.isHidden), covers = [face, back] + trunk.compactMap { $0.geometry?.firstMaterial }
        defer { zip(unseen, were).forEach { $0.isHidden = $1 }; covers.forEach { $0.colorBufferWriteMask = .all }; solid.forEach { $0.renderingOrder = 0 } }
        return picture(pen) { _ in
            unseen.forEach { $0.isHidden = true }; covers.forEach { $0.colorBufferWriteMask = [] }; solid.forEach { $0.renderingOrder = -1 }
            arms[i].isHidden = false; paws[i].isHidden = false   // the body was drawn without it
            let rest = Self.shoulder(one, 0) + V(one * 17.5, -30.3, 7)
            bend(i, Self.mix(rest, Self.on(target, 34), k), elbow: simd_normalize(Self.mix(V(one * 0.5, -0.1, -0.85), V(one * 0.55, -0.85, 0.1), k)), up: k)
            return true
        }
    }

    private func picture(_ pen: BuddyPen, _ set: (CGFloat) -> Bool) -> Bool {
        let c = pen.c, w = c.width, h = c.height, m = c.ctm
        guard w > 0, h > 0, let to = targets(w, h) else { return false }
        SCNTransaction.begin(); SCNTransaction.disableActions = true
        dye(pen.turn)
        // What the bitmap shows of the canvas.
        let seen = CGRect(x: 0, y: 0, width: w, height: h).applying(m.inverted())
        look(at: seen)
        guard set(max(1, min(6, m.a * 1.4))) else { SCNTransaction.commit(); return false }
        SCNTransaction.commit()

        let pass = MTLRenderPassDescriptor(), color = pass.colorAttachments[0]!
        color.texture = to.smooth; color.resolveTexture = to.color; color.loadAction = .clear; color.storeAction = .multisampleResolve; color.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = to.depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.storeAction = .dontCare; pass.depthAttachment.clearDepth = 1
        guard let buffer = queue.makeCommandBuffer() else { return false }
        renderer.render(atTime: 0, viewport: CGRect(x: 0, y: 0, width: w, height: h), commandBuffer: buffer, passDescriptor: pass)
        buffer.commit(); buffer.waitUntilCompleted()
        guard buffer.status == .completed else { return false }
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
            d.usage = .renderTarget; d.storageMode = many ? .private : .shared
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
            guard let c = Self.sheet(Self.mask, density) else { return false }
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: c.width, height: c.height, mipmapped: false)
            d.usage = .shaderRead; d.storageMode = .shared
            guard let t = device.makeTexture(descriptor: d) else { return false }
            Self.coat(BuddyPen(c: c, turn: turn), front: true)
            guard let made = c.data else { return false }
            skin = (t, c, density, turn, Data(bytes: made, count: c.bytesPerRow * c.height)); face.diffuse.contents = t
        }
        guard let s = skin, let bytes = s.context.data else { return false }
        let pen = BuddyPen(c: s.context, turn: turn)
        s.coat.copyBytes(to: bytes.assumingMemoryBound(to: UInt8.self), count: s.coat.count)   // a clean coat, already painted
        var q = p; q.rest = 0   // the Zs are not on its face
        who.drawFace(pen, mood, q, gaze, blink)
        s.texture.replace(region: MTLRegionMake2D(0, 0, s.context.width, s.context.height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: s.context.bytesPerRow)
        return true
    }

    private func pose(_ who: BuddyCharacter, _ mood: Mood, _ p: FaceParams, _ g: CGVector, _ beat: Double) {
        let gx = CGFloat(g.dx) / BuddyArt.reach.width, gy = CGFloat(g.dy) / BuddyArt.reach.height
        let rest = CGFloat(p.rest), away = CGFloat(min(1, max(0, p.away))), walk = CGFloat(min(1, p.walk)), held = CGFloat(min(1, p.held))
        // A book, a glass or a borrowed hand are flat and in front: it faces you squarely then.
        let square = 1 - CGFloat(min(1, max(p.book, p.scratch, p.glass, p.bar, abs(p.taken))))
        // Stands a little to one side, goes the way it looks, and turns its back when it sulks.
        figure.eulerAngles = SCNVector3(0.05, (-0.14 + 0.1 * gx) * square * (1 - walk) + 0.75 * walk * (gx < 0 ? -1 : 1) + away * .pi, 0)
        let nod = 0.24 * rest + 0.1 * CGFloat(p.book) - 0.16 * CGFloat(p.glass * p.sip), roll = CGFloat(p.whirl) * 0.13 * sin(CGFloat(p.roll) * 0.6) + (mood == .curious ? -0.07 : 0) + CGFloat(p.flail) * 0.08 - 0.13 * CGFloat(p.scratch)
        head.eulerAngles = SCNVector3(-0.2 * gy + nod, (0.34 * gx) * (0.45 + 0.55 * square) - 0.3 * walk * (gx < 0 ? -1 : 1), roll)
        head.position = SCNVector3(0, CGFloat(Self.neck.y) - 7 * rest, 3 * rest)
        for (i, side) in [CGFloat(-1), 1].enumerated() {
            legs[i].eulerAngles = SCNVector3(-side * CGFloat(p.stride) * 0.62 * walk - (0.2 + side * CGFloat(p.kick) * 0.5) * held, 0, 0)
        }
        for i in 0...1 { reach(i, who, mood, p, beat) }
        hold(p, beat)
        // The tail swings the other way, and hangs when it is carried.
        let swing = Float((-gx * 9) * 2).rounded() / 2 + Float(rest) * 0.5 + Float(held) * 100
        if swing != tailShown {
            tailShown = swing
            let s = Float(-gx * 9), q = held > 0.5 ? [V(16, -64, -16), V(38, -70, -26), V(50, -84, -24), V(62, -74, -18)]
                : [V(16, -62, -16), V(62 + s * 0.3, -66, -28), V(86 + s, -34, -24), V(68 + s * 1.3, -2 - 16 * Float(rest), -18)]
            tail.geometry = Self.limb(q, (15, 14, 12), ringed, 26)
        }
    }

    // MARK: Arms

    /// Upper arm and forearm together. Reaching further, it stretches a little, as cartoons do.
    private static let armLength: Float = 44
    private static func shoulder(_ side: Float, _ up: Float) -> V { V(side * 26, -34 + 4 * up, 5) }
    private static func mix(_ a: V, _ b: V, _ k: Float) -> V { a + (b - a) * k }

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
        let s = Self.shoulder(side, k), angle = (-60 + 98 * k + 13 * wave) * .pi / 180, far = 35 + 13 * k
        var h = V(side * cos(angle) * far, sin(angle) * far, 7 + 15 * k), pole = simd_normalize(Self.mix(V(side * 0.5, -0.1, -0.85), V(side * 0.55, -0.85, 0.1), k))
        // Forward and back: with each step, against the leg on the same side; kicking about while it is carried.
        let swing = sweep - walk * side * Float(p.stride) * 0.75 + held * side * Float(p.kick) * 0.35, c = cos(swing), n = sin(swing)
        if walk > 0 || held > 0 || sweep != 0 { h = V(h.x, h.y * c, h.z + abs(h.y) * n) }
        if mood == .eating { h.x *= 0.55; h.z += 22 }
        h += s
        // Something in the hands.
        let book = Float(min(1, p.book)), scratch = side > 0 ? Float(min(1, p.scratch)) : 0, sip = side > 0 ? Float(min(1, p.glass)) : 0
        if book > 0.02 { h = Self.mix(h, V(side * 40, -58, 41), book); pole = simd_normalize(Self.mix(pole, V(side * 0.8, -0.5, 0), book)) }
        if scratch > 0.02 {
            // The head leans into the paw, which rubs: across at the temple, up and down at the ear.
            let rub = sin(t * 2 * .pi * 2.5), ear = Float(p.ear)
            let spot = Self.mix(V(52 + rub * 4, 10 + rub * 1.5, 36), V(63, 3 + rub * 5, 24), ear)
            h = Self.mix(h, spot, scratch); pole = simd_normalize(Self.mix(pole, V(0.9, -0.5, 0.1), scratch))
        }
        if sip > 0.02 { h = Self.mix(h, Self.cup(Float(p.sip)) + V(10, -5, -2), sip); pole = simd_normalize(Self.mix(pole, V(0.8, -0.7, 0), sip)) }
        bend(i, h, elbow: pole, up: k)
    }

    /// Bends the arm at the elbow so that the paw is at `hand`.
    private func bend(_ i: Int, _ hand: V, elbow pole: V, up: Float = 0) {
        let side: Float = i == 0 ? -1 : 1, s = Self.shoulder(side, up), d = simd_length(hand - s), way = (hand - s) / max(d, 0.01)
        let half = max(Self.armLength, d * 1.03) / 2, out = simd_normalize(pole - way * simd_dot(pole, way))
        let e = s + way * (d / 2) + out * sqrt(max(0, half * half - d * d / 4))
        let shown = [s, e, hand]
        if armShown[i] == shown { return }
        armShown[i] = shown
        // A curve through shoulder, elbow and wrist, with the bend close to the elbow.
        let knee = (e - (s + hand) * 0.125) / 0.75
        arms[i].geometry = Self.limb([s, Self.mix(knee, s, 0.12), Self.mix(knee, hand, 0.12), hand], (17, 13.5, 11.5), sleeve, 22)
        let y = -simd_normalize(hand - e), ahead = V(0, 0.35, 1), z = simd_normalize(ahead - y * simd_dot(ahead, y)), x = simd_cross(y, z)
        paws[i].simdPosition = hand; paws[i].simdOrientation = simd_quatf(simd_float3x3(x, y, z))
    }

    /// The middle of the glass: beside the mouth, and up to it with each sip.
    private static func cup(_ sip: Float) -> V { V(25 - 8 * sip, -19 + 7 * sip, 60) }

    private func hold(_ p: FaceParams, _ beat: Double) {
        let b = CGFloat(min(1, max(0, p.book))), g = CGFloat(min(1, max(0, p.glass)))
        book.isHidden = b < 0.02; glass.isHidden = g < 0.02
        if b >= 0.02 {
            book.position = SCNVector3(0, -57 - 14 * (1 - b), 47); book.eulerAngles.x = -0.2
            book.scale = SCNVector3(b, b, b)
            let turn = CGFloat(beat.truncatingRemainder(dividingBy: 1))
            leaf.isHidden = turn < 0.01
            leaf.eulerAngles.y = 0.3 + turn * (.pi - 0.6)
        }
        if g >= 0.02 {
            glass.simdPosition = Self.cup(Float(p.sip)); glass.eulerAngles = SCNVector3(0, 0, 0.16 + 0.95 * CGFloat(p.sip))
            glass.scale = SCNVector3(g, g, g)
        }
    }
}

extension SCNVector3 { fileprivate init(_ v: SIMD3<Float>) { self.init(CGFloat(v.x), CGFloat(v.y), CGFloat(v.z)) } }
