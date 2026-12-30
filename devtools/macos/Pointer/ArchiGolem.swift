import AppKit
import SceneKit

/// Archi's little golem, solid: lumps of burning rock held together only by the fire they burn in. The stones are pictures
/// (ArchiStudio.swift); the fire round them is worked out from where they are (Fire.metal), so it clings to every one.
/// Its own numbers are those of Golem (CreatureGolem.swift): x towards the knob, z up from the ground, depth to the viewer.
final class SolidGolem {
    let node = SCNNode()
    typealias V = SIMD3<Float>
    static let k: Float = 2.4
    private let body = SCNNode(), head = SCNNode(), trunk = SCNNode(); private var limbs = SCNNode()
    private let bald: SCNMaterial, knuckle: SCNMaterial, rock: SCNMaterial, pale: SCNMaterial, dark: SCNMaterial, lit: [SCNMaterial]
    /// Every stone that burns: middle and size, in the scene, new for each picture.
    private(set) var burning: [(at: V, r: Float, w: Float)] = []
    private var fixedStones: [(SCNNode, V, Float)] = []
    private var kept: [Int: SCNGeometry] = [:]

    init(_ root: SCNNode) {
        let deep = 0x25B83F, mid = 0x86F25A, core = 0xF4FFD0
        func stone(_ hex: Int, _ heat: Float, _ cell: Float, skull: Float = 0) -> SCNMaterial {
            let m = SCNMaterial(); Buddy3D.soft(m); m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(hex)); m.shaderModifiers = [.surface: crust]
            m.setValue(Float(0), forKey: "beat"); m.setValue(heat, forKey: "heat"); m.setValue(cell, forKey: "cell"); m.setValue(skull, forKey: "skull")
            for (n, c) in [("deep", deep), ("mid", mid), ("core", core)] { func light(_ s: Int) -> CGFloat { pow(CGFloat(c >> s & 255) / 255, 2.2) }; m.setValue(SCNVector3(light(16), light(8), light(0)), forKey: n) }
            return m
        }
        func plain(_ hex: Int) -> SCNMaterial { let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(hex)); return m }
        knuckle = stone(0x665957, 0, 30)
        bald = stone(0x5E5250, 1, 25, skull: 1)
        rock = stone(0x5E5250, 1, 25); pale = stone(0x7C6E6A, 0.0, 30); dark = plain(0x140C0E); lit = [plain(deep), plain(mid), plain(core)]
        root.addChildNode(node); node.addChildNode(body); body.addChildNode(trunk); body.addChildNode(head); node.addChildNode(limbs)
        fixed()
    }
    func beat(_ t: Float) { for m in [rock, pale, bald] { m.setValue(t, forKey: "beat") } }
    private func p(_ x: Float, _ z: Float, _ d: Float = 0) -> V { V(x * Self.k, z * Self.k + ArchiThrone.ground, d * Self.k) }

    /// A lump: a ball of 320 flat faces, dented by a few craters, rough all over. Unit size, scaled by its points.
    private func lump(_ r: V, _ seed: Int, _ m: SCNMaterial) -> SCNNode {
        let t: Float = 1.618, s: [V] = [V(-1, t, 0), V(1, t, 0), V(-1, -t, 0), V(1, -t, 0), V(0, -1, t), V(0, 1, t), V(0, -1, -t), V(0, 1, -t), V(t, 0, -1), V(t, 0, 1), V(-t, 0, -1), V(-t, 0, 1)].map(simd_normalize)
        let f = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8), (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
        let sd = Float(seed)
        func rnd(_ a: Float) -> Float { let h = sin(a * 127.1 + sd * 31.7) * 43758.5; return h - floor(h) }
        let pits: [(V, Float)] = (0..<5).map { i in let a = Float(i) * 7.3; return (simd_normalize(V(rnd(a + 1) - 0.5, rnd(a + 2) - 0.45, rnd(a + 3) - 0.1)), 0.28 + 0.24 * rnd(a + 4)) }
        func rough(_ v: V) -> V {
            let n = simd_normalize(v); var h: Float = 1 + 0.085 * sin(n.x * 3.1 + sd * 1.7) * sin(n.y * 2.7 + sd * 2.3) + 0.06 * sin(n.z * 4.3 + n.x * 3.7 + sd) + 0.05 * (rnd(simd_dot(simd_float3((n * 1000).rounded(.toNearestOrEven)), V(0.13, 0.37, 0.71))) - 0.5)
            for (c, w) in pits { let d = simd_distance(n, c) / w; if d < 1.25 { h += d < 1 ? -0.13 * (1 - d * d) : 0.03 * (1.25 - d) / 0.25 } }
            return n * h * r
        }
        var tri = f.map { (s[$0.0], s[$0.1], s[$0.2]) }
        for _ in 0..<2 { tri = tri.flatMap { (a, b, c) in let x = simd_normalize(a + b), y = simd_normalize(b + c), z = simd_normalize(c + a); return [(a, x, z), (b, y, x), (c, z, y), (x, y, z)] } }
        var points: [SCNVector3] = [], normals: [SCNVector3] = []
        for (a, b, c) in tri { let q = [rough(a), rough(b), rough(c)]; var n = simd_normalize(simd_cross(q[1] - q[0], q[2] - q[0])); if simd_dot(n, q[0]) < 0 { n = -n }
            // Half flat, half round: planes that still read as one lump when it is small.
            points += q.map { SCNVector3($0) }; normals += q.map { SCNVector3(simd_normalize(n * 0.75 + simd_normalize($0 / (r * r)) * 0.25)) } }
        let g = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals)], elements: [SCNGeometryElement(indices: (0..<UInt16(points.count)).map { $0 }, primitiveType: .triangles)])
        g.materials = [m]; return SCNNode(geometry: g)
    }
    private func lay(_ on: SCNNode, _ c: V, _ r: V, _ seed: Int, _ m: SCNMaterial? = nil, turn: Float = 0, burns: Bool = true) {
        let n = lump(r * Self.k, seed, m ?? rock); n.simdPosition = c; n.eulerAngles.z = CGFloat(turn); on.addChildNode(n)
        if burns { fixedStones.append((on, c, (r.x + r.y) / 2 * Self.k)) }
    }
    private func fixed() {
        let k = Self.k
        // The chest is five lumps that do not touch: what is between them is fire.
        trunk.addChildNode(Buddy3D.ball(p(1.2, 18.5, -3), V(7, 8, 3) * k, lit[1])); trunk.addChildNode(Buddy3D.ball(p(1.2, 18.5, -1.6), V(4.5, 5.6, 2.4) * k, lit[2]))
        lay(trunk, p(-3.2, 21.6, 3), V(5.6, 4.9, 4.4), 1); lay(trunk, p(6.8, 21.2, 2), V(4.6, 4.7, 4.2), 2); lay(trunk, p(1.4, 12.6, 2.4), V(6.4, 3.9, 4.8), 4)
        lay(trunk, p(13.4, 25, -5), V(5.5, 5.2, 5.2), 7); lay(trunk, p(-10.4, 25, 5.4), V(6.7, 6.1, 6), 8)
        lay(head, p(0.6, 39.4), V(12.8, 11.6, 10.6), 9, bald)
        for s: Float in [-1, 1] {
            let x = 3 + s * 5.1, d = -s * 0.6
            head.addChildNode(Buddy3D.ball(p(x, 36.6, 8.9 + d), V(4.1, 3.8, 2.4) * k, dark)); head.addChildNode(Buddy3D.ball(p(x, 36.4, 9.9 + d), V(3.1, 2.8, 2.2) * k, lit[1])); head.addChildNode(Buddy3D.ball(p(x + 0.5, 36.3, 11.2 + d), V(1.9, 1.7, 1.4) * k, lit[2]))
            lay(head, p(x + s * 0.5, 40.6, 9.9 + d), V(5.3, 2.1, 2.8), 12 + Int(s), pale, turn: s * 0.32, burns: false)
        }
        // Its mouth and the break in its crown are cut into the rock itself (`crust`).
    }

    /// Where small flames come out before the rock: the crack on its crown which is all: from its mouth they looked bad. In the head's own points, how wide, how strong.
    private static let vents: [(x: Float, z: Float, d: Float, r: Float, w: Float)] = [(-4.2, 49.6, 8, 0.5, 0.95), (-3, 48.7, 9, 0.62, 0.95), (-1.4, 48.2, 9, 0.5, 0.9), (-3.6, 47.2, 9, 0.42, 0.85), (0.4, 47, 9, 0.38, 0.8)]
    private(set) var licks: [(at: V, r: Float, w: Float)] = []

    func set(_ u: Float, toil: Float, up: Float) {
        let k = Self.k, a = u * 2 * .pi, heave = abs(sin(a)), lean = toil * (6 + 4 * heave), reach = V(22 + 6 * toil, 13, 2) / 0.308
        let bob = sin(a) * 0.3 * (1 - toil) - (0.6 + 1.6 * heave) * toil, base = SIMD2<Float>(0, ArchiThrone.ground + 10 * k), tilt = -lean / 34
        func turned(_ q: V) -> V { let d = SIMD2(q.x, q.y) - base; return V(base.x + d.x * cos(tilt) - d.y * sin(tilt), base.y + d.x * sin(tilt) + d.y * cos(tilt) + bob * k, q.z) }
        var m = matrix_identity_float4x4; m.columns.3 = SIMD4(turned(V(0, 0, 0)), 1); m.columns.0 = SIMD4(cos(tilt), sin(tilt), 0, 0); m.columns.1 = SIMD4(-sin(tilt), cos(tilt), 0, 0); body.simdTransform = m
        let sink = V(0, -150 * (1 - up), 0); node.simdPosition = sink
        burning = fixedStones.map { s in let w = m * SIMD4(s.1, 1); return (V(w.x, w.y, w.z) + sink, s.2, s.0 === head ? 0.45 : 1) }
        licks = Self.vents.map { v in let w = m * SIMD4(p(v.x, v.z, v.d), 1); return (V(w.x, w.y, w.z) + sink, v.r * k, v.w) }
        limbs.removeFromParentNode(); limbs = SCNNode(); node.addChildNode(limbs)
        func put(_ c: V, _ r: V, _ seed: Int, _ m: SCNMaterial? = nil, along: V? = nil, stretch: Float = 1, burns: Bool = true) {
            let key = seed; let n: SCNNode
            if let g = kept[key] { n = SCNNode(geometry: g) } else { n = lump(r * k, seed, m ?? rock); kept[key] = n.geometry }
            n.simdPosition = c; if let along { n.simdOrientation = simd_quatf(from: V(1, 0, 0), to: along) }; n.simdScale = V(stretch, 1, 1); limbs.addChildNode(n)
            if burns { burning.append((c + sink, (r.x + r.y) / 2 * k, 1)) }
        }
        for s: Float in [-1, 1] {
            let i = s > 0 ? 1 : 0, ph = a + (s > 0 ? 0 : .pi), foot = p(s * 8.4 - toil * 4 + cos(ph) * 4 * toil, 3.6 + max(0, -sin(ph)) * 3 * toil, s < 0 ? 5 : -2), hip = turned(p(s * 4.8, 11, s < 0 ? 2 : -1))
            put(Buddy3D.mix(hip, foot, 0.24) + V(1, 0, 3), V(3.7, 3.5, 3.5), 20 + i); put(Buddy3D.mix(hip, foot, 0.6) + V(1, 0, 2), V(3.3, 3.2, 3.2), 24 + i); put(foot, V(5.2, 3.9, 4.8), 22 + i)
        }
        for near in [false, true] {
            // Shoulder, upper arm, elbow, a forearm that grows towards the wrist, and a fist: at rest it hangs straight and heavy.
            let i = near ? 1 : 0, side: Float = near ? -1 : 1, shoulder = turned(near ? p(-10.8, 24, 7) : p(13.6, 24.4, -4)), rest = turned(near ? p(-17, 7.2, 9) : p(19.8, 7.2, -1)), knob = V(reach.x, ArchiThrone.ground + reach.y, 4)
            let place = near ? V(-21, -8, 20) : V(-13, 16, -8), work = min(1, toil * 1.4), hand = Buddy3D.mix(rest, knob + place, work)
            let elbow = ArchiArms.elbow(shoulder, hand, (18.2 + (near ? 5 : 1) * work) * k, Buddy3D.mix(V(side, 0.1, -0.4), near ? V(-0.1, -1, 0.35) : V(-0.3, -0.8, 0), work)), way = simd_normalize(hand - elbow), upper = simd_normalize(elbow - shoulder)
            let one = simd_distance(shoulder, elbow) / k, two = simd_distance(elbow, hand) / k
            put(Buddy3D.mix(shoulder, elbow, 0.62), V(4.4, 3.7, 3.7), 50 + i, along: upper, stretch: max(1, one / 9.5))
            put(Buddy3D.mix(elbow, hand, 0.42), V(5.2, 4.5, 4.5), 52 + i, along: way, stretch: max(1, two / 9.5))
            let d = simd_normalize(Buddy3D.mix(way, V(1, -0.05, 0), work)), up = simd_normalize(simd_cross(V(0, 0, 1), d)), grip = 0.2 * heave * toil
            put(hand + d * 0.6 * k, V(4.3, 4.7, 4.4), 54 + i, along: d)
            // The knuckles: rolled in at rest, on the knob when it pushes.
            for t: Float in [-1, 0, 1] { put(hand + (d * (3 + 1.5 * work) + up * t * (2.9 - grip) + V(0, 0, 2.6 - 1.4 * work)) * k, V(2.3, 1.75, 2.1), 56 + i * 3 + Int(t) + 1, knuckle, along: d, burns: false) }
        }
    }
}

/// Charred rock with a few seams that have opened. On the head the crack in its crown and its mouth are cut into the rock itself.
private let crust = """
#pragma arguments
float beat;
float heat;
float cell;
float skull;
float3 deep;
float3 mid;
float3 core;
#pragma declaration
float3 rockHash(float3 p) { p = float3(dot(p, float3(127.1, 311.7, 74.7)), dot(p, float3(269.5, 183.3, 246.1)), dot(p, float3(113.5, 271.9, 124.6))); return fract(sin(p) * 43758.5453); }
// How far the two nearest seeds are apart: 0 on a crack.
float2 rockSeam(float3 p) { float3 i = floor(p), f = fract(p); float a = 9, b = 9;
    for (int x = -1; x <= 1; x++) for (int y = -1; y <= 1; y++) for (int z = -1; z <= 1; z++) { float3 g = float3(x, y, z), r = g + 0.1 + 0.8 * rockHash(i + g) - f; float d = length(r); if (d < a) { b = a; a = d; } else if (d < b) b = d; }
    return float2(b - a, a); }
// A piece of a crack from a to b, xy the place and z how wide: less than 0 inside it.
float cut(float2 p, float3 a, float3 b) { float2 d = b.xy - a.xy; float t = saturate(dot(p - a.xy, d) / dot(d, d)); return length(p - a.xy - d * t) - mix(a.z, b.z, t) * 0.5; }
#pragma body
float3 q = (scn_node.inverseModelViewTransform * float4(_surface.position, 1)).xyz + float3(5.3, 7.7, 3.1);
float2 s = rockSeam(q / cell + 0.22 * sin(q.yzx * 0.16)); float3 wn = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0)).xyz);
float under = saturate(-wn.y * 0.9 + 0.05), pulse = 0.88 + 0.12 * sin(beat * 2.2 + q.x * 0.1 + q.y * 0.15);
// Only some seams have opened: elsewhere the crust holds.
float open = saturate(0.24 + 0.55 * sin(q.x * 0.21 + 0.6) * sin(q.y * 0.19 + 0.9) + 0.3 * sin(q.z * 0.17 + q.y * 0.11) + 0.16 * under);
float wide = (0.03 + 0.085 * open) * heat * pulse;
float hotLine = (1 - smoothstep(wide * 0.35, wide, s.x)) * smoothstep(0.25, 0.6, open), glow = exp(-s.x * 6.0) * open * heat * pulse;
float3 hot = mix(deep, mid, smoothstep(0.25, 0.9, hotLine)); hot = mix(hot, core, smoothstep(0.8, 1.0, hotLine) * smoothstep(0.7, 1.0, open) * 0.7);
float rim = pow(1 - saturate(_surface.normal.z), 3.0);
_surface.diffuse.rgb *= (1 - 0.9 * hotLine) * (1 - 0.35 * (1 - smoothstep(0.0, 0.09, s.x)) * (1 - hotLine));
_surface.emission.rgb = hot * hotLine + deep * (glow * 0.42 + rim * (0.08 + 0.3 * under) * heat);
if (skull > 0.5) {
    // In points from the middle of the head, as the viewer sees it. The edge is broken a little, as stone breaks.
    float2 w = (q.xy - float2(5.3, 7.7)) / 2.4; w += 0.16 * float2(sin(w.y * 5.1 + 1.0) + 0.6 * sin(w.y * 11.3), sin(w.x * 4.7) + 0.6 * sin(w.x * 12.1 + 2.0));
    float top = min(min(min(cut(w, float3(-4.9, 11.4, 1.0), float3(-3.7, 9.5, 1.25)), cut(w, float3(-3.7, 9.5, 1.25), float3(-4.4, 8.0, 0.95))), min(cut(w, float3(-4.4, 8.0, 0.95), float3(-2.8, 6.6, 0.7)), cut(w, float3(-2.8, 6.6, 0.7), float3(-3.0, 5.3, 0.4)))), cut(w, float3(-3.0, 5.3, 0.4), float3(-1.7, 4.1, 0.0)));
    top = min(top, min(min(cut(w, float3(-3.7, 9.5, 0.8), float3(-1.6, 9.0, 0.6)), cut(w, float3(-1.6, 9.0, 0.6), float3(-0.7, 7.8, 0.45))), min(cut(w, float3(-0.7, 7.8, 0.45), float3(1.6, 7.4, 0.25)), cut(w, float3(1.6, 7.4, 0.25), float3(2.6, 6.2, 0.0)))));
    top = min(top, min(cut(w, float3(-4.4, 8.0, 0.55), float3(-6.3, 7.2, 0.3)), cut(w, float3(-6.3, 7.2, 0.3), float3(-7.1, 5.8, 0.0))));
    float lip = min(min(cut(w, float3(-3.9, -9.2, 0.0), float3(-2.5, -8.2, 0.7)), cut(w, float3(-2.5, -8.2, 0.7), float3(-0.3, -8.5, 1.0))), min(cut(w, float3(-0.3, -8.5, 1.0), float3(0.7, -7.7, 1.2)), cut(w, float3(0.7, -7.7, 1.2), float3(3.0, -8.1, 1.25))));
    lip = min(lip, min(min(cut(w, float3(3.0, -8.1, 1.25), float3(3.8, -8.8, 1.0)), cut(w, float3(3.8, -8.8, 1.0), float3(6.0, -8.3, 0.7))), cut(w, float3(6.0, -8.3, 0.7), float3(7.5, -9.3, 0.0))));
    lip = min(lip, min(cut(w, float3(0.7, -7.7, 0.5), float3(0.2, -6.5, 0.0)), cut(w, float3(3.8, -8.8, 0.5), float3(4.3, -10.1, 0.0))));
    float front = step(0.0, q.z - 3.1), soft = 0.10;
    float inTop = smoothstep(soft, -soft, top) * front, inLip = smoothstep(soft, -soft, lip) * front, burnt = max(smoothstep(0.55, 0.0, top), smoothstep(0.5, 0.0, lip)) * front;
    float3 fireIn = mix(deep * 0.8, mid, smoothstep(-0.08, -0.32, top)); fireIn = mix(fireIn, core, smoothstep(-0.36, -0.6, top) * 0.8);
    _surface.diffuse.rgb *= (1 - 0.6 * burnt) * (1 - max(inTop, inLip));
    _surface.emission.rgb = (deep * (glow * 0.2 + rim * (0.08 + 0.3 * under)) + deep * 0.22 * smoothstep(1.6, 0.0, top) * front) * (1 - inLip) * (1 - inTop) + fireIn * inTop * pulse + deep * 0.5 * smoothstep(-0.18, -0.5, lip) * inLip * pulse;
}
"""
