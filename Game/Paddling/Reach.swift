import EngineCore
import Foundation
import simd

/// Keeps the paddle where a seated person can hold it with both hands, whatever plan or change of plan moves it.
/// Rough on purpose: the body itself settles the last centimetres with shoulder blades and trunk.
enum Reach {
    static let waist = V3(0, 0.20, 0.17)
    /// Shoulder joint from the waist, right side, sitting upright.
    private static let shoulder = V3(0.188, 0.373, -0.06)
    /// From shoulder joint to the middle of the fist with the arm nearly straight and the shoulder blade forward.
    private static let far: Float = 0.625
    /// Fists closer to the shoulder than this fold the arm past comfort.
    private static let near: Float = 0.27

    /// Angles in degrees as the paddler holds them: turn to the left, lean to the right, back from upright.
    static func within(_ pose: PaddlePose, turn: Float, lean: Float, layback: Float) -> PaddlePose {
        let trunk = trunk(turn: turn, lean: lean, layback: layback)
        var pose = pose
        for _ in 0..<6 {
            var change = V3.zero
            for side in Side.allCases {
                let joint = waist + trunk.act(shoulder * V3(side.sign, 1, 1))
                let way = pose.grip(side) - joint
                let length = max(0.01, length(way))
                change -= way / length * (soft(length - far) - soft(near - length))
            }
            guard length_squared(change) > 1e-7 else { break }
            pose = pose.moved(change * 0.6)
        }
        return pose
    }

    private static func trunk(turn: Float, lean: Float, layback: Float) -> simd_quatf {
        tilt(lean: lean, layback: layback) * simd_quatf(angle: turn * .pi / 180, axis: [0, 1, 0])
    }

    /// Bend of the trunk without its turn. Pitch and lean are one rotation vector, as in `Body`.
    static func tilt(lean: Float, layback: Float) -> simd_quatf {
        let bend = V3((layback + 5) * .pi / 180, 0, -lean * .pi / 180)
        let angle = simd_length(bend)
        return angle > 1e-5 ? simd_quatf(angle: angle, axis: bend / angle) : simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    }

    /// Past zero with a start eased over 2 cm.
    private static func soft(_ x: Float) -> Float {
        x < -0.02 ? 0 : x < 0.02 ? (x + 0.02) * (x + 0.02) / 0.08 : x
    }
}
