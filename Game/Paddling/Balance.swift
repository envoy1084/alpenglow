import EngineCore
import Foundation
import simd

/// Hips and side muscles. The paddler can only move the trunk against the boat, the water does the rest.
/// Leans are in radians, positive to the right, as in the hull's heel.
struct Balance {
    /// Torque of a fit adult bending sideways with knees locked under the deck, in newton metres.
    private static let strength: Float = 190
    /// The trunk about the hips: 50 kg at 0.31 m plus its own inertia.
    private static let inertia: Float = 7.2
    /// Its weight times that height, in newton metres.
    private static let weight: Float = 152
    /// Trunk lean answered per radian of heel, and per radian a second. With the two below: the least rocking on the
    /// linear model of boat and trunk, over reflexes of 0.08 to 0.17 s and righting stiffness from level to the
    /// peak of the curve.
    private static let reply = SIMD2<Float>(0.384, 0.166)
    private static let stiffness: Float = 3040
    private static let damping: Float = 235
    /// Heel held at full edge, about 17 degrees.
    static let fullEdge: Float = 0.30

    private var felt: Float = 0
    private var feltRate: Float = 0
    private var goal = Follow(0)
    private var trim: Float = 0
    private var burden: Float = 0

    enum Aim {
        /// Keep the boat at this heel.
        case heel(Float)
        /// Put the trunk at this lean against the hull, as fast as `hurry` radians a second allows.
        case lean(Float, hurry: Float)
        /// Hang from the seat.
        case limp
    }

    /// Torque on the trunk about the hips, positive towards the left. `load` is what water,
    /// wind and paddle put on it, without its weight.
    mutating func torque(
        _ dt: Float, _ aim: Aim, senses: Paddler.Senses, load: Float, steadiness: Float
    ) -> Float {
        // Balance reflexes take 0.1 to 0.2 s.
        let lag = 0.17 - 0.09 * steadiness
        felt += (senses.heel - felt) * min(1, dt / lag)
        feltRate += (senses.heelRate - feltRate) * min(1, dt / lag)
        burden += (load - burden) * min(1, dt / 0.05)
        var torque: Float
        switch aim {
        case .heel(let wanted):
            // The trunk moves out until its weight meets the righting curve at the wanted heel.
            goal.pull(to: wanted, speed: 3.5, dt)
            let wanted = goal.value
            trim = min(0.3, max(-0.3, trim + (wanted - felt) * dt * 0.5))
            let settled = wanted * 0.66 + trim
            // Against a tilt or a fall the trunk goes the other way, as far as the waist bends.
            let catching = Self.reply.x * (felt - wanted) + Self.reply.y * feltRate
            // Past the peak of the righting curve only a full throw of the trunk stops the fall.
            let far = felt - wanted
            let falling = far * feltRate > -0.02
            let throwing = falling ? (far > 0 ? max(0, far - 0.35) : min(0, far + 0.35)) : 0
            let lean = min(0.75, max(-0.75, settled - catching - 1.6 * throwing))
            torque =
                Self.stiffness * (senses.lean - lean) + Self.damping * senses.leanRate
                + Self.weight * sin(wanted + settled)
        case .lean(let wanted, let hurry):
            trim = 0
            let effort = Self.inertia * (hurry * hurry * (wanted - senses.lean) - 1.7 * hurry * senses.leanRate)
            torque = Self.weight * sin(senses.heel + senses.lean) * (1 - senses.under) - effort
        case .limp:
            trim = 0
            torque = Self.inertia * (18 * senses.lean + 5 * senses.leanRate)
        }
        return min(Self.strength, max(-Self.strength, torque - burden))
    }
}
