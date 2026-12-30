import AppKit
import SceneKit

/// The throne Archi sleeps on beside the pointer, solid round its own model. Canvas units of Buddy3D: x right, y up, z to the viewer; the
/// ground is at y = -96. Its fires are worked out while it burns (Fire.metal).
final class ArchiThrone {
    let node = SCNNode(), lap = SCNNode(), model: Buddy3D
    private var glow: [SCNMaterial] = []
    typealias V = SIMD3<Float>
    static let ground: Float = -96

    init(_ model: Buddy3D) {
        self.model = model
        // The legs turn about the hips, on top of whatever the pose does with them.
        lap.position = SCNVector3(0, -42, 0); lap.pivot = SCNMatrix4MakeTranslation(0, -42, 0); model.figure.addChildNode(lap)
        for l in model.legs { l.removeFromParentNode(); lap.addChildNode(l) }
        build(); node.eulerAngles.y = -0.14; node.pivot = SCNMatrix4MakeTranslation(0, -56, 0); node.scale = SCNVector3(0.8, 0.88, 0.84); model.scene.rootNode.addChildNode(node)
    }

    func matte(_ hex: Int, light: Bool = false) -> SCNMaterial {
        let m = SCNMaterial(); Buddy3D.soft(m); m.diffuse.contents = NSColor(cgColor: BuddyPen.rgb(hex)); if light { m.lightingModel = .constant }; return m
    }
    /// From the flat throne's own numbers (sideways, up) to the canvas.
    private func at(_ s: Float, _ z: Float, _ depth: Float) -> V { V(s * 4.7, z * 3.9 + Self.ground, depth) }
    private func slab(_ p: [(Float, Float)], _ depth: Float, _ thick: CGFloat, _ m: SCNMaterial) {
        let b = NSBezierPath(); for (i, q) in p.enumerated() { let v = at(q.0, q.1, 0), c = CGPoint(x: CGFloat(v.x), y: CGFloat(v.y)); i == 0 ? b.move(to: c) : b.line(to: c) }; b.close()
        let g = SCNShape(path: b, extrusionDepth: thick); g.chamferRadius = 3.5; g.chamferMode = .front; g.materials = [m]
        let n = SCNNode(geometry: g); n.position.z = CGFloat(depth); node.addChildNode(n)
    }
    private func block(_ x: Float, _ w: CGFloat, _ top: Float, _ z: (Float, Float), _ m: SCNMaterial) {
        let h = CGFloat(top - Self.ground), g = SCNBox(width: w, height: h, length: CGFloat(z.1 - z.0), chamferRadius: 4); g.chamferSegmentCount = 1; g.materials = [m]
        let n = SCNNode(geometry: g); n.position = SCNVector3(CGFloat(x), CGFloat(Self.ground) + h / 2, CGFloat(z.0 + z.1) / 2); node.addChildNode(n)
    }
    private func bend(_ p: [V], _ w: (Float, Float, Float), _ m: SCNMaterial) { node.addChildNode(Buddy3D.tube(p, w, m)) }
    private func crack(_ p: [V], _ r: Float) {
        for (w, m, up) in [(r, glow[0], Float(0)), (r * 0.5, glow[1], r * 0.4)] { for (a, b) in zip(p, p.dropFirst()) { let d = V(0, 0, up); bend([a + d, Buddy3D.mix(a, b, 0.33) + d, Buddy3D.mix(a, b, 0.67) + d, b + d], (w, w, w), m) } }
    }
    private func skull(_ c: V, _ r: Float) {
        let bone = matte(0xD9CDB4), dark = matte(0x241A20)
        node.addChildNode(Buddy3D.ball(c, V(r, r * 0.95, r * 0.9), bone)); node.addChildNode(Buddy3D.ball(c + V(0, -r * 0.8, r * 0.2), V(r * 0.6, r * 0.55, r * 0.6), bone))
        for s: Float in [-1, 1] { let e = c + V(s * r * 0.4, -r * 0.12, r * 0.78); node.addChildNode(Buddy3D.ball(e, V(r * 0.3, r * 0.32, r * 0.2), dark, 8)); node.addChildNode(Buddy3D.ball(e + V(0, 0, r * 0.18), V(1, 1, 1) * r * 0.13, glow[1], 6)) }
        for t: Float in [-0.25, 0, 0.25] { bend([c + V(t * r, -r * 0.85, r * 0.78), c + V(t * r, -r * 0.95, r * 0.8), c + V(t * r, -r * 1.05, r * 0.8), c + V(t * r, -r * 1.2, r * 0.76)], (r * 0.1, r * 0.1, r * 0.1), dark) }
    }

    private func build() {
        glow = [matte(0x25B83F, light: true), matte(0xC8FF8A, light: true)]
        let rock = matte(0x3A323E), pale = matte(0x554A58), bone = matte(0xD9CDB4), shade = matte(0xAA9A82)
        slab([(-13, 0), (13, 0), (14.5, 27), (17, 42), (11.5, 37), (10, 53), (5, 45), (0, 49), (-5, 44), (-9, 55), (-12, 38), (-16.5, 45), (-14.5, 28)], -44, 20, rock)
        slab([(-12, 8), (-8, 8), (-7, 40), (-9, 49), (-10.8, 36), (-13.4, 39)], -33, 5, pale); slab([(8, 8), (10.5, 8), (12.6, 28), (14.6, 37), (10.8, 34), (9.4, 47), (6.4, 41)], -33, 5, pale)
        for (p, r) in [([(-9, 50), (-8, 43), (-10.6, 36), (-9.4, 30), (-12.4, 23)], 4), ([(9.6, 47), (10.8, 40), (9, 34), (12, 27), (10.8, 18)], 4), ([(10.6, 38), (14.4, 38.5)], 2.6), ([(-10.4, 37), (-14.2, 40)], 2.6)] as [([(Float, Float)], Float)] { crack(p.map { at($0.0, $0.1, -29) }, r) }
        for s: Float in [-1, 1] {   // two pairs of horns
            bend([at(s * 11, 29, -48), at(s * 19, 30, -46), at(s * 24, 41, -40), at(s * 19.5, 54, -36)], (22, 15, 1), bone)
            bend([at(s * 11, 16, -46), at(s * 18, 15, -42), at(s * 22, 20, -36), at(s * 21, 28, -32)], (17, 11, 1), shade)
            bend([at(s * 1.5, 57.5, -40), at(s * 5, 58, -38), at(s * 8, 60, -36), at(s * 7.4, 65.5, -34)], (8, 6, 0.6), shade)
            block(s * 61, 24, -45, (-46, 26), rock); skull(V(s * 61, -40, 27), 12)
            crack([V(s * 66, -58, 27), V(s * 58, -68, 27), V(s * 64, -80, 27), V(s * 59, -92, 27)], 3)
            bend([V(s * 70, -78, 6), V(s * 80, -76, 8), V(s * 87, -70, 9), V(s * 92, -60, 9)], (11, 7, 0.6), shade)
        }
        skull(at(0, 56, -34), 17)
        block(0, 104, -56, (-46, 14), rock); block(0, 92, -84, (0, 34), pale)
        crack([V(-40, -64, 15), V(-22, -74, 15), V(-8, -66, 15), V(10, -76, 15), V(26, -66, 15), V(42, -72, 15)], 3)
    }

    /// `up` 0...1: how far it has risen from the ground; `t` seconds, for the glow of the cracks.
    func set(_ up: Float, _ t: Float) {
        node.position.y = CGFloat(-56 - 250 * (1 - up)); node.isHidden = up <= 0; lap.eulerAngles.x = CGFloat(-1.02 * up)
        glow[0].diffuse.contents = NSColor(srgbRed: 0.14, green: CGFloat(0.70 + 0.09 * sin(t * .pi)), blue: 0.25, alpha: 1)
    }
}
