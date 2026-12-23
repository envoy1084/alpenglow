import EngineCore
import Foundation
import simd

/// Where the paddle is in kayak axes: +X right, +Y up, -Z towards the bow, metres from the
/// middle of the cockpit at the waterline.
struct PaddlePose {
    /// Middle of the shaft.
    var centre: V3
    /// Unit vector along the shaft towards the right blade.
    var axis: V3
    /// Direction the power faces look, square to the shaft.
    var face: V3
    /// How far both hands have slid towards the right blade, in metres.
    var gripShift: Float = 0

    static let bladeReach: Float = 0.89
    static let gripReach: Float = 0.34

    init(centre: V3, axis: V3, face: V3, gripShift: Float = 0) {
        self.centre = centre
        self.gripShift = gripShift
        self.axis = normalize(axis)
        let flat = face - self.axis * dot(face, self.axis)
        self.face = length_squared(flat) > 1e-6 ? normalize(flat) : normalize(cross(self.axis, [0, 1, 0.01]))
    }

    /// Built from the working blade: its centre, the way up the shaft from it, and the way its power face looks.
    init(blade: V3, up: V3, face: V3, side: Side, extended: Float = 0) {
        let up = normalize(up)
        self.init(
            centre: blade + up * Self.bladeReach, axis: up * -side.sign, face: face,
            gripShift: -extended * side.sign)
    }

    func blade(_ side: Side) -> V3 { centre + axis * side.sign * Self.bladeReach }
    func grip(_ side: Side) -> V3 { centre + axis * (side.sign * Self.gripReach + gripShift) }

    /// Paddle model axes: +X right blade, +Z the power face, +Y up.
    var rotation: simd_quatf {
        simd_quatf(simd_float3x3(axis, cross(face, axis), face))
    }

    /// Turned about the kayak's long axis, positive lifts the right side.
    func rolled(_ angle: Float) -> PaddlePose {
        let turn = simd_quatf(angle: angle, axis: [0, 0, 1])
        return PaddlePose(
            centre: turn.act(centre), axis: turn.act(axis), face: turn.act(face), gripShift: gripShift)
    }

    func moved(_ change: V3) -> PaddlePose {
        PaddlePose(centre: centre + change, axis: axis, face: face, gripShift: gripShift)
    }

    var mirrored: PaddlePose {
        PaddlePose(
            centre: centre * V3(-1, 1, 1), axis: V3(axis.x, -axis.y, -axis.z), face: face * V3(-1, 1, 1),
            gripShift: -gripShift)
    }

    func mixed(_ other: PaddlePose, _ share: Float) -> PaddlePose {
        PaddlePose(
            centre: mix(centre, other.centre, t: share), axis: mix(axis, other.axis, t: share),
            face: mix(face, other.face, t: share), gripShift: mix(gripShift, other.gripShift, t: share))
    }
}

enum Side: Int, CaseIterable {
    case left = 0
    case right
    var sign: Float { self == .right ? 1 : -1 }
    var other: Side { self == .right ? .left : .right }
}
