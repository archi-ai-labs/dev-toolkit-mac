import AppKit
import ImageIO
import SceneKit
import UniformTypeIdentifiers

/// Makes the pictures of the Archi beside the pointer from the solid Archi itself (Buddy/BuddyArchi.swift), so they follow every change of
/// it. Runs in a process of its own, `DevTools --pointer-pictures FOLDER SCALE`, which ends when it is done: the app never holds the 3D
/// model for this, and its own Archi is not disturbed. One sheet (PNG) and one list (JSON) for each act.
final class ArchiStudio {
    typealias V = SIMD3<Float>
    static func main(_ args: [String]) -> Int32 {
        guard args.count >= 2, let scale = Int(args[1]), (1...3).contains(scale), let studio = ArchiStudio(URL(fileURLWithPath: args[0], isDirectory: true), scale) else { return 2 }
        let only = args.count > 2 ? Set(args[2].split(separator: ",").compactMap { ArchiAct(rawValue: String($0)) }) : Set(ArchiAct.allCases)
        do { try studio.run(only); return 0 } catch { FileHandle.standardError.write(Data("\(error)\n".utf8)); return 1 }
    }
    private enum Trouble: Error { case noPicture, notWritten }

    private let folder: URL, scale: Int, device: MTLDevice, model: Buddy3D
    /// Pixels a point while a picture is made, and the canvas: units of the model, the ground 268 from the top.
    private let fine: Int
    private static let box = CGRect(x: -30, y: -72, width: 260, height: 296)
    private var density: CGFloat { CGFloat(fine) * CGFloat(ArchiSheet.unit) }

    private init?(_ folder: URL, _ scale: Int) {
        guard let d = MTLCreateSystemDefaultDevice(), let m = SolidArchi() else { return nil }
        self.folder = folder; self.scale = scale; device = d; model = m; fine = scale * (scale == 1 ? 6 : 3)
    }

    // MARK: One picture

    private func shot(_ mood: Mood, _ f: FaceParams, _ gaze: [CGVector], blink: Double = 0, beat: Double = 0) throws -> ArchiCell {
        let w = Int(Self.box.width * density), h = Int(Self.box.height * density); var raw = [UInt8](repeating: 0, count: w * h * 4)
        let ok = raw.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
            c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: density, y: -density); c.translateBy(x: -Self.box.minX, y: -Self.box.minY)
            let (p, g) = SolidArchi.manner(mood, f, gaze, beat)
            return autoreleasepool { model.draw(BuddyPen(c: c), .archi, mood, p, g, blink, beat) }
        }
        guard ok else { throw Trouble.noPicture }
        return ArchiCell(bgra: raw, width: w, height: h)
    }

    /// One picture, with where it burns (golem: stones and vents; throne and chain: vents only).
    private struct Take { var cell: ArchiCell, stones: [SIMD4<Float>] = [], vents: [SIMD4<Float>] = [] }

    /// Makes the pictures of one act one after the other, finishes them, cuts them all to the same size and writes the sheet. `feet`: the
    /// lowest point of every picture stands on the ground, `hop` points above it; else the ground of the model is the ground. `floor`:
    /// nothing shows below the ground.
    private func write(_ act: ArchiAct, middle: Float = 130, feet: ((Int) -> Float)? = nil, floor: Bool = false, low: Float = 0, _ one: (Int) throws -> Take) throws {
        let k = Float(fine), ground = 268 * Float(density), room = fine * 4, small = fine / scale
        /// Finished, in the size of the screen: only what is not empty, in whole points from the spot between the feet.
        struct Done { var pixels: [UInt8], left: Int, top: Int, wide: Int, high: Int }
        var done: [Done] = [], stones: [[SIMD4<Float>]] = [], vents: [[SIMD4<Float>]] = []
        let footX = room + Int((middle * Float(density)).rounded()), footY = room + Int(ground.rounded())
        for i in 0..<act.count {
            let take = try one(i), c = take.cell; stones.append(take.stones); vents.append(take.vents)
            // A border first, for what is drawn round the figure.
            var b = ArchiCell(width: c.width + room * 2, height: c.height + room * 2)
            for y in 0..<c.height { for x in 0..<c.width { let j = (y + room) * b.width + x + room; b.seen[j] = c.seen[y * c.width + x]; b.rgb[j] = c.rgb[y * c.width + x] } }
            let base = room + Int((ground + low * k).rounded())
            if floor { for j in min(base, b.height) * b.width..<b.width * b.height { b.seen[j] = 0 } }
            let up = feet.map { hop in (b.lowest ?? base) + 1 - base + Int((hop(i) * k).rounded()) } ?? 0   // pixels it goes up
            if act.isGolem { b.freshen(colour: 1, contrast: 1.06); b.rim(line: 0.6, edge: 0, ink: V(0.05, 0.09, 0.07), k: k, ground: floor ? base + fine / 2 : nil) }
            else { b.freshen(colour: 1.12, contrast: 1.08); b.rim(line: 0.75, edge: 1.8, ink: V(0.137, 0.153, 0.282), k: k, ground: floor ? base + fine / 2 : nil) }
            var x0 = Int.max, x1 = -1, y0 = Int.max, y1 = -1
            for y in 0..<b.height { for x in 0..<b.width where b.seen[y * b.width + x] > 0.004 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
            guard x1 >= 0 else { done.append(Done(pixels: [], left: 0, top: 0, wide: 0, high: 0)); continue }
            func points(_ v: Int) -> Int { Int((Double(v) / Double(fine)).rounded(.down)) }
            let left = points(x0 - footX), top = points(y0 - up - footY), wide = points(x1 - footX) + 1 - left, high = points(y1 - up - footY) + 1 - top
            var cut = ArchiCell(width: wide * fine, height: high * fine)
            for y in 0..<cut.height { let from = y + footY + top * fine + up; guard from >= 0, from < b.height else { continue }
                for x in 0..<cut.width { let q = x + footX + left * fine; if q >= 0, q < b.width { cut.seen[y * cut.width + x] = b.seen[from * b.width + q]; cut.rgb[y * cut.width + x] = b.rgb[from * b.width + q] } } }
            done.append(Done(pixels: cut.reduced(small).pixels, left: left, top: top, wide: wide, high: high))
        }
        let shown = done.filter { $0.wide > 0 }; guard !shown.isEmpty else { throw Trouble.noPicture }
        // Whole points everywhere, so that every pixel falls on a pixel of the screen, and one empty point round each picture.
        let left = shown.map(\.left).min()! - 1, top = shown.map(\.top).min()! - 1, wide = shown.map { $0.left + $0.wide }.max()! + 1 - left, high = shown.map { $0.top + $0.high }.max()! + 1 - top
        let columns = max(1, min(act.count, Int((Double(act.count * high) / Double(wide)).squareRoot().rounded(.up)))), rows = (act.count + columns - 1) / columns
        let W = wide * scale * columns, H = high * scale * rows; var sheet = [UInt8](repeating: 0, count: W * H * 4)
        for (i, d) in done.enumerated() where d.wide > 0 {
            let row = d.wide * scale * 4, x = (i % columns * wide + d.left - left) * scale, y = (i / columns * high + d.top - top) * scale
            for j in 0..<d.high * scale { let to = ((y + j) * W + x) * 4; sheet.replaceSubrange(to..<to + row, with: d.pixels[j * row..<(j + 1) * row]) }
        }
        let image = CGImage(width: W, height: H, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                            provider: CGDataProvider(data: Data(sheet) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        guard let to = CGImageDestinationCreateWithURL(folder.appendingPathComponent(act.rawValue + ".png") as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw Trouble.notWritten }
        CGImageDestinationAddImage(to, image, nil); guard CGImageDestinationFinalize(to) else { throw Trouble.notWritten }
        let list = ArchiSheet(columns: columns, count: act.count, width: Double(wide), height: Double(high), footX: Double(-left), footY: Double(-top), stones: stones, vents: vents)
        try JSONEncoder().encode(list).write(to: folder.appendingPathComponent(act.rawValue + ".json"))
    }

    // MARK: All of them

    private static func smooth(_ x: Float) -> Float { let u = min(max(x, 0), 1); return u * u * (3 - 2 * u) }
    private static func round_(_ i: Int, _ n: Int) -> Double { 2 * .pi * Double(i) / Double(n) }

    private func run(_ only: Set<ArchiAct>) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let right = [CGVector](repeating: CGVector(dx: 0.6, dy: 0.5), count: 2)
        func make(_ act: ArchiAct, feet: ((Int) -> Float)? = nil, floor: Bool = false, low: Float = 0, fires: (Int) -> [SIMD4<Float>] = { _ in [] }, _ one: (Int) throws -> ArchiCell) throws {
            if only.contains(act) { try write(act, feet: feet, floor: floor, low: low) { Take(cell: try one($0), vents: fires($0)) } }
        }

        // The walk of the app with longer steps and its stern face; up while the legs pass each other.
        func walk(_ i: Int) -> FaceParams { var f = FaceParams.of(.working); f.walk = 1; f.stride = 1.25 * sin(Self.round_(i, 15)); f.flail = 0.22 * f.stride; return f }
        let hop = { (i: Int) in 1.8 * Float(abs(cos(Self.round_(i, 15)))) }
        try make(.run, feet: hop) { try shot(.walking, walk($0), right) }
        try make(.strike) { i in
            let k = min(1, Double(i) / 3) * min(1, Double(11 - i) / 3)
            return try shot(.annoyed, FaceParams.of(.annoyed), [CGVector(dx: 7, dy: -1), CGVector(dx: 7, dy: -1)], beat: Bolt.after + 0.3 * k)
        }
        // Works itself up, then points and lets the lightning go.
        try make(.rage) { i in try shot(.annoyed, FaceParams.of(.annoyed), [CGVector(dx: 7, dy: -1), CGVector(dx: 7, dy: -1)], beat: max(0.001, Double(i) / Double(ArchiAct.rage.count - 1) * Bolt.over)) }
        // The whole act of the app: turns up its palm, lights a flame there, rolls it about and closes the hand on it.
        let start = stride(from: 0.0, to: 400, by: 0.05).first { b in Beat.act(b).map { $0.0 == 0 } ?? false } ?? 0
        try make(.play) { i in
            var f = FaceParams.of(.bored); f.walk = 0.62; f.stride = 0.12; f.arms = 0.02
            return try shot(.bored, f, right, beat: start + Double(i) / Double(ArchiAct.play.count) * (Beat.idleFor - 0.05))
        }

        // From here on it has arms with elbows.
        let throne = ArchiThrone(model); throne.set(0, 0)
        let arms = ArchiArms(model) { m in var f = FaceParams.of(m); f.arms = 0.02; _ = try? self.shot(m, f, [.zero, .zero]) }
        /// `k` 0: hang at its sides, elbows a little loose, the palms to the back; 1: crossed on the chest, the right one before the left.
        func crossed(_ k: Float, _ b: Float, only one: Int? = nil) {
            for (i, s) in [Float(-1), 1].enumerated() where one == nil || one == i {
                let e = i == 0 ? V(-39, -29, 10) : V(39, -30, 13), h = i == 0 ? V(17, -19, 21) : V(-21, -23, 29), out = sin(k * .pi) * 9   // round the front, not through the chest
                arms.put(i, from: arms.shoulder(i), elbow: Buddy3D.mix(V(s * 40, -23, -3), e, k) + V(0, b, 0), hand: Buddy3D.mix(V(s * 41, -42, 3), h, k) + V(0, b, out), closed: false,
                         back: Buddy3D.mix(V(-s * 0.3, 0, -1), V(0, 0.35, 1), k))
            }
        }
        func standing(_ k: Float, _ i: Int, _ n: Int) throws -> ArchiCell {
            let b = sin(Self.round_(i, n)); var f = FaceParams.of(.bored); f.walk = 0.62; f.stride = 0.12; f.arms = 0.02 + 0.02 * b; f.browTilt -= 0.12 * Double(k); f.lid += 0.08 * Double(k)
            arms.clear(); crossed(k, 0.7 * Float(b)); return try shot(.walking, f, right, blink: (28..<31).contains(i) && n > 10 ? 1 : 0)
        }
        try make(.stand) { try standing(0, $0, ArchiAct.stand.count) }
        try make(.cross) { try standing(Self.smooth(Float($0) / 9), 0, 1) }
        try make(.watch) { try standing(1, $0, ArchiAct.watch.count) }
        // Its short growl: the mouth opens, the brow comes down.
        try make(.call) { i in
            let k = Double(i) / Double(ArchiAct.call.count - 1); var f = FaceParams.of(.bored); f.walk = 0.62; f.stride = 0.12; f.arms = 0.02
            f.browTilt -= 0.2 * k; f.lid += 0.1 * k; f.mouthOpen = 1 + 5 * k; f.mouthWidth += 3 * k; arms.clear(); crossed(0, 0); return try shot(.walking, f, right)
        }
        // One arm out before it, the hand closed on what it carries.
        func carrying(_ f: FaceParams, _ lift: Float) throws -> ArchiCell {
            let hand = V(57, -8 + lift, 24); arms.clear(); crossed(0, 0, only: 0)
            arms.put(1, from: arms.shoulder(1), elbow: ArchiArms.elbow(arms.shoulder(1), hand, 38, V(0.4, -1, -0.2)), hand: hand, closed: true); return try shot(.walking, f, right)
        }
        try make(.carry, feet: hop) { i in try carrying(walk(i), 1.5 * Float(cos(2 * Self.round_(i, 15)))) }
        try make(.hold) { _ in var f = FaceParams.of(.working); f.walk = 0.62; f.stride = 0.12; return try carrying(f, 0) }

        if !only.isDisjoint(with: [.rise, .throne]) {
            /// Sits down as the throne comes up, out of its watch: the arms stay crossed, the eyes close.
            func seated(_ up: Float, _ t: Float) throws -> ArchiCell {
                let b = Double(sin(t * .pi)), k = Double(up), from = FaceParams.of(.bored), to = FaceParams.of(.sleepy); var f = from
                func go(_ v: WritableKeyPath<FaceParams, Double>, _ a: Double, _ z: Double) { f[keyPath: v] = a + (z - a) * k }
                go(\.walk, 0.62, to.walk); go(\.stride, 0.12, to.stride); go(\.lid, from.lid + 0.08, 1); go(\.browTilt, from.browTilt - 0.12, to.browTilt)
                f.rest = k * (0.9 + 0.1 * b); f.arms = 0.02 + 0.015 * b * k
                let g = right.map { CGVector(dx: $0.dx * (1 - k), dy: $0.dy * (1 - k)) }
                throne.set(up, t); arms.clear(); crossed(1, 0.6 * Float(b) * up); return try shot(k < 1 ? .walking : .sleepy, f, g)
            }
            /// A low fire on the ground on each side of the seat.
            func fires(_ up: Float) -> [SIMD4<Float>] { [Float(-66), 66].flatMap { x in [SIMD4(x - 5, -91, 7, up), SIMD4(x + 5, -90, 8, up)] } }
            try make(.rise, floor: true, low: 2, fires: { fires(Self.smooth(Float($0) / 13 * 2 - 1)) }) { i in let u = Float(i) / 13; return try seated(Self.smooth(u), u) }
            try make(.throne, floor: true, low: 2, fires: { _ in fires(1) }) { try seated(1, Float($0) / 24) }
            throne.set(0, 0)
        }
        if only.contains(.chain) { try chain(throne, arms, make: { one in try make(.chain, fires: { _ in [SIMD4(37, -93, 6, 1), SIMD4(50, -95, 8, 1), SIMD4(63, -93, 6, 1)] }, one) }) }
        if !only.isDisjoint(with: ArchiAct.allCases.filter(\.isGolem)) { try golem(only) }
    }

    /// Hand over hand on a chain out of the ground: one haul, a full turn.
    private func chain(_ throne: ArchiThrone, _ arms: ArchiArms, make: ((Int) throws -> ArchiCell) throws -> Void) throws {
        let root = model.scene.rootNode, ground = ArchiThrone.ground, lean = SCNNode(); root.addChildNode(lean); model.figure.removeFromParentNode(); lean.addChildNode(model.figure)
        var pivot = matrix_identity_float4x4; pivot.columns.3.y = ground; lean.simdPivot = pivot
        /// A point of the scene in the torso's own space. SceneKit's own conversion leaves the turning point of `lean` out.
        func inside(_ p: V) -> V {
            var m = matrix_identity_float4x4, n: SCNNode? = model.torso
            while let q = n { m = q.simdTransform * q.simdPivot.inverse * m; n = q.parent }
            let v = m.inverse * SIMD4(p, 1); return V(v.x, v.y, v.z)
        }
        let A: Float = 19, link: Float = 19, x: Float = 46, z: Float = 44, pit = SCNNode(); root.addChildNode(pit); defer { pit.removeFromParentNode() }
        for (j, (rad, hex)) in [(Float(30), 0x1C2420), (23, 0x25B83F), (15, 0xA8F56A)].enumerated() {
            let c = SCNCylinder(radius: CGFloat(rad), height: CGFloat(1 + j)); c.radialSegmentCount = 9; c.materials = [throne.matte(hex, light: true)]
            let n = SCNNode(geometry: c); n.simdPosition = V(x, ground, z); n.simdScale = V(1, 1, 0.8); n.castsShadow = false; pit.addChildNode(n)
        }
        let drop = throne.matte(0x7FD4FF, light: true)
        func blend(_ a: Int, _ b: Int, _ k: Float) -> Int { [16, 8, 0].reduce(0) { $0 | Int(Float(a >> $1 & 255) * (1 - k) + Float(b >> $1 & 255) * k) << $1 } }
        try make { i in
            let a = Float(i) / 24 * 2 * .pi, haul = a - 0.35 * sin(2 * a), half = floor(haul / .pi), frac = haul - half * .pi, heave = abs(sin(haul)), down = 2 * A * (half + (1 - cos(frac)) / 2)
            var f = FaceParams.of(.annoyed); f.walk = 0.2; f.stride = 0.8; f.lid = 0.3 + 0.2 * Double(heave); f.mouthWidth = 17; f.mouthOpen = 2.6
            let g = [CGVector(dx: -3, dy: 2), CGVector(dx: -3, dy: 2)]
            lean.eulerAngles = SCNVector3(0, 0.95, CGFloat(0.11 + 0.07 * heave)); lean.simdPosition = V(-4, ground, 0)
            arms.clear(); _ = try shot(.annoyed, f, g)   // sets the body; then the arms go to the chain
            for (n, s) in [Float(-1), 1].enumerated() {   // one hand pulls while the other lets go, reaches up and takes hold again
                let turn = haul + (s > 0 ? 0 : .pi), free = max(0, -sin(turn)), to = inside(V(x - 7 * free, -22 + A * cos(turn), z + 4 * free)), from = arms.shoulder(n) + V(-s * 2, 0, 5), pole = V(s * 0.8, -1, -0.3)
                var h = to; for _ in 0..<2 { let e = ArchiArms.elbow(from, h, 38, pole); h = to - simd_normalize(h - e) * 6 }
                arms.put(n, from: from, elbow: ArchiArms.elbow(from, h, 38, pole), hand: h, closed: true)
            }
            let chain = SCNNode(); root.addChildNode(chain); defer { chain.removeFromParentNode() }
            for j in 0..<15 {
                let y = ground - 10 + Float(j) * link - down.truncatingRemainder(dividingBy: 4 * link), top: Float = 86
                guard y > ground - 6, y < top else { continue }
                let hot = min(max(1 - (y - ground) / 105, 0), 1), t = SCNTorus(ringRadius: 7.4, pipeRadius: 2.7); t.ringSegmentCount = 20; t.pipeSegmentCount = 10
                let m = throne.matte(blend(0x4A3E46, 0x2E8F3E, hot)); m.emission.contents = NSColor(cgColor: BuddyPen.rgb(blend(0x060C08, 0x2FA83C, hot * hot))); t.materials = [m]
                let n = SCNNode(geometry: t); n.eulerAngles.x = .pi / 2; n.scale = SCNVector3(1, 1, 1.6)
                let l = SCNNode(); l.addChildNode(n); l.simdPosition = V(x, y, z); l.eulerAngles.y = j % 2 == 0 ? 0.25 : 1.75; l.simdScale = V(1, 1, 1) * min(1, (top - y) / 16 + 0.25); chain.addChildNode(l)
                if j % 2 == 0 { for s: Float in [-1, 1] { l.addChildNode(Buddy3D.tube([V(s * 8, 0, 0), V(s * 11, 1, 0), V(s * 14, 2.5, 0), V(s * 17, 5, 0)], (5, 3.4, 0.4), m)) } }
            }
            for j in 0..<6 {   // sweat flies off its head
                let v = Float(i) / 12 + Float(j) / 6, u = v - floor(v), s: Float = j % 2 == 0 ? 1 : -1, size = 4 * min(1, u * 6) * min(1, (1 - u) * 4)
                if size > 0.5 { chain.addChildNode(Buddy3D.ball(V(-8 + s * (46 + Float(j) * 3 + 34 * u), 62 + Float(j % 3) * 9 + 42 * u - 90 * u * u, 20), V(0.75, 1.25, 0.75) * size, drop, 8)) }
            }
            return try shot(.annoyed, f, g)
        }
    }

    // MARK: The golem

    private func golem(_ only: Set<ArchiAct>) throws {
        let scene = SCNScene(), root = scene.rootNode, renderer = SCNRenderer(device: device, options: nil), cam = SCNNode(); scene.background.contents = NSColor.clear
        // The camera of Buddy3D: 620 units away, a unit at the figure is a unit of the canvas. 300 x 296 units, the ground 258 from the top.
        cam.camera = SCNCamera(); cam.camera!.projectionDirection = .vertical; cam.camera!.fieldOfView = CGFloat(2 * atan(148.0 / 620) * 180 / .pi); cam.camera!.zNear = 100; cam.camera!.zFar = 1200; cam.position = SCNVector3(0, 14, 620); root.addChildNode(cam)
        func light(_ type: SCNLight.LightType, _ power: CGFloat, _ c: (CGFloat, CGFloat, CGFloat), _ from: V = V(0, 0, 1), shadow: Bool = false) {
            let n = SCNNode(), l = SCNLight(); n.light = l; l.type = type; l.intensity = power; l.color = NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
            if shadow { l.castsShadow = true; l.shadowMode = .forward; l.shadowMapSize = CGSize(width: 1024, height: 1024); l.shadowSampleCount = 8; l.shadowRadius = 3; l.shadowColor = NSColor(srgbRed: 0.2, green: 0.1, blue: 0.1, alpha: 0.55); l.automaticallyAdjustsShadowProjection = false; l.orthographicScale = 150; l.zNear = 20; l.zFar = 600; l.shadowBias = 3 }
            n.position = SCNVector3(simd_normalize(from) * 260); n.look(at: SCNVector3Zero); root.addChildNode(n)
        }
        light(.ambient, 420, (1, 0.96, 0.97)); light(.directional, 800, (1, 0.98, 0.94), V(-0.55, 0.85, 1), shadow: true); light(.directional, 150, (1, 0.85, 0.95), V(0.7, -0.6, 0.8)); light(.directional, 420, (1, 0.75, 0.95), V(0.8, 0.4, -0.7))
        let g = SolidGolem(root); renderer.scene = scene; renderer.pointOfView = cam
        let size = CGSize(width: Int(300 * density), height: Int(296 * density)), w = Int(size.width), h = Int(size.height)
        func act(_ act: ArchiAct, _ set: (Int) -> (u: Float, toil: Float, up: Float)) throws {
            guard only.contains(act) else { return }
            try write(act, middle: 150, floor: true, low: 0.3) { i in
                let s = set(i); g.set(s.u, toil: s.toil, up: s.up); g.beat(s.u * 2 * .pi / 2.2)
                var raw = [UInt8](repeating: 0, count: w * h * 4), box = CGRect(origin: .zero, size: size)
                let ok = autoreleasepool { () -> Bool in
                    guard let image = renderer.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X).cgImage(forProposedRect: &box, context: nil, hints: nil) else { return false }
                    return raw.withUnsafeMutableBytes { b in
                        guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }
                        c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); return true
                    }
                }
                guard ok else { throw Trouble.noPicture }
                // Ten units of border on top: the ground then lies as far down as Archi's.
                let plain = ArchiCell(bgra: raw, width: w, height: h), more = Int((10 * density).rounded()); var cell = ArchiCell(width: w, height: h + more)
                cell.seen.replaceSubrange(more * w..<cell.seen.count, with: plain.seen); cell.rgb.replaceSubrange(more * w..<cell.rgb.count, with: plain.rgb)
                /// Where the stones are in the picture; what is under the ground does not burn.
                func seen(_ l: [(at: V, r: Float, w: Float)]) -> [SIMD4<Float>] { l.map { let z = 620 / (620 - $0.at.z), y = 14 + ($0.at.y - 14) * z; return SIMD4($0.at.x * z, y, $0.r * z, $0.w * Self.smooth((y - ArchiThrone.ground + 4) / 10)) } }
                return Take(cell: cell, stones: seen(g.burning), vents: seen(g.licks))
            }
        }
        try act(.golemrise) { let u = Float($0) / 9; return (0, 0, Self.smooth(u)) }
        try act(.golemrest) { (Float($0) / 24, 0, 1) }
        try act(.golemlean) { (0, Float($0) / 7, 1) }
        try act(.golempush) { (Float($0) / 24, 1, 1) }
    }
}
