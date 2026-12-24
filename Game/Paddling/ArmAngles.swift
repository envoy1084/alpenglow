import EngineCore
import Foundation
import simd

/// What each joint of one arm does, in radians, as a physiotherapist would measure it.
struct ArmAngles {
    /// Upper arm away from hanging at the side.
    var lift: Float
    /// Upper arm behind the chest, seen from the side.
    var behind: Float
    /// Upper arm about its own length. Positive turns outward, zero points a bent forearm ahead.
    var spin: Float
    /// Elbow from straight.
    var bend: Float
    /// Forearm from thumb up. Positive turns the palm down.
    var twist: Float
    /// Fist from square to the forearm. Positive points the thumb ahead.
    var tilt: Float

    /// `upper` and `lower` run along the bones away from the body, `thumb` along the shaft where the thumb closes on it.
    init(_ side: Side, chest: simd_quatf, upper: V3, lower: V3, thumb: V3) {
        let u = normalize(chest.inverse.act(upper))
        let f = normalize(chest.inverse.act(lower))
        let t = normalize(chest.inverse.act(thumb))
        let hanging = V3(0, -1, 0)
        lift = acos(min(1, max(-1, dot(u, hanging))))
        behind = atan2(u.z, length(SIMD2(u.x, u.y)))
        let swing = simd_quatf(from: hanging, to: dot(u, hanging) < -0.999 ? normalize(u + V3(0.05, 0, 0)) : u)
        let ahead = swing.act([0, 0, -1])
        let outward = swing.act([side.sign, 0, 0])
        spin = atan2(dot(f, outward), dot(f, ahead))
        bend = acos(min(1, max(-1, dot(u, f))))
        let hinge = cross(u, f)
        let inward = length_squared(hinge) > 1e-6 ? normalize(hinge) * -side.sign : -outward
        let up = normalize(cross(f, inward)) * side.sign
        twist = atan2(dot(t, inward), dot(t, up))
        tilt = asin(min(1, max(-1, dot(t, f))))
    }
}
