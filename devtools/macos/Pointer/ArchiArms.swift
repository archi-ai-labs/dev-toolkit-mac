import AppKit
import SceneKit

/// Arms with a real shoulder, elbow and wrist in place of the soft ones of the solid Archi (Buddy/BuddyArchi.swift), for what its own
/// poses do not have. Only for making pictures (ArchiStudio.swift).
final class ArchiArms {
    typealias V = SIMD3<Float>
    private let model: Buddy3D, open: [SCNNode], fist: [SCNNode], holder = SCNNode(), away = SCNNode(), skin: SCNMaterial
    private var limbs = SCNNode()

    /// `shot` draws one picture in a mood, so that the hands can be copied open and closed.
    init(_ model: Buddy3D, _ shot: (Mood) -> Void) {
        self.model = model
        shot(.bored); open = model.paws.map { $0.clone() }; skin = model.arms[0].geometry!.materials[0]
        for n in open { for c in n.childNodes where abs(c.eulerAngles.x) > 0.05 { c.eulerAngles.x *= 0.45 } }   // a loose hand, not a claw
        shot(.pullUp); fist = model.paws.map { $0.clone() }
        for n in model.arms + model.paws { n.removeFromParentNode(); away.addChildNode(n) }
        model.torso.addChildNode(holder); for n in open + fist { holder.addChildNode(n) }; holder.addChildNode(limbs)
    }
    func clear() { limbs.removeFromParentNode(); limbs = SCNNode(); holder.addChildNode(limbs) }
    func shoulder(_ i: Int) -> V { V(i == 0 ? -30 : 30, -6, 1) }

    /// Where the elbow is when the hand is there: both halves as long, the bend towards `pole`.
    static func elbow(_ s: V, _ hand: V, _ long: Float, _ pole: V) -> V {
        let d = simd_length(hand - s), way = (hand - s) / max(d, 0.01), half = max(long, d * 1.03) / 2
        return s + way * (d / 2) + simd_normalize(pole - way * simd_dot(pole, way)) * sqrt(max(0, half * half - d * d / 4))
    }
    /// In the torso's own space.
    func put(_ i: Int, from s: V, elbow e: V, hand: V, closed: Bool, back: V = V(0, 0.35, 1)) {
        func part(_ a: V, _ b: V, _ w: (Float, Float, Float)) { limbs.addChildNode(Buddy3D.tube([a, Buddy3D.mix(a, b, 0.33), Buddy3D.mix(a, b, 0.67), b], w, skin)) }
        part(s, e, (17, 17.5, 13.5)); limbs.addChildNode(Buddy3D.ball(e, V(7, 7, 7), skin, 14)); part(e, hand, (14, 15.5, 11.5))
        let y = -simd_normalize(hand - e), z = simd_normalize(back - y * simd_dot(back, y)), n = (closed ? fist : open)[i]
        for (j, h) in [open[i], fist[i]].enumerated() { h.isHidden = (j == 1) != closed }
        n.simdPosition = hand; n.simdOrientation = simd_quatf(simd_float3x3(simd_cross(y, z), y, z))
    }
}
