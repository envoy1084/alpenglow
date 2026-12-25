import EngineCore
import Foundation
import simd

/// The arm poses that Art/Paddler/correctives.py learned folds and muscle shapes for, and how near each arm is to them.
struct PoseKeys: Decodable {
    /// Keys after the built pose, `poseKeys` in Shaders/People/Person.metal.
    static let count = 24
    /// Where upper arm and forearm point in each key, right side, in the chest's axes. The built pose comes first.
    private let keys: [[Float]]
    private let width: Float

    /// Share of each key after the first. The built pose takes the rest and needs no offsets.
    func shares(_ side: Side, _ body: Body) -> [Float] {
        let chest = body.turns[Skeleton.Trunk.chest.rawValue].inverse
        let mirror = V3(side == .left ? -1 : 1, 1, 1)
        func points(_ bone: Skeleton.Arm, _ from: Skeleton.Arm, _ to: Skeleton.Arm) -> V3 {
            let built = normalize(body.skeleton[side, to] - body.skeleton[side, from])
            return (chest * body.turns[Skeleton.index(side, bone)]).act(built) * mirror
        }
        let upper = points(.upper, .shoulder, .elbow)
        let lower = points(.forearm, .elbow, .hand)
        let near = keys.map { key in
            let apart =
                distance_squared(upper, V3(key[0], key[1], key[2]))
                + distance_squared(lower, V3(key[3], key[4], key[5]))
            return exp(-apart / (2 * width * width))
        }
        let sum = max(near.reduce(0, +), 1e-6)
        return near.dropFirst().map { $0 / sum }
    }
}
