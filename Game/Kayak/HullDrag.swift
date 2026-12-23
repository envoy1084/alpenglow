import EngineCore
import Foundation
import simd

/// Water resistance of the hull: friction and wave making along it, cross flow across it strip by strip,
/// and the lift of a slender body that makes it track, weathercock and carve.
struct HullDrag {
    private static let strips = 11
    private static let halfLength: Float = 1.98

    /// `skeg` runs from 0, up, to 1, down.
    func apply(_ kayak: Kayak, _ water: WaterPatch, skeg: Float, _ push: (_ world: V3, _ local: V3) -> Void) {
        // Level even when the boat lies on its side, where deck and bottom meet the flow.
        let right = normalize(cross(kayak.forward, [0, 1, 0]))
        let down = kayak.attitude.act([0, 1, 0]).y
        let stream = kayak.attitude.inverse.act(water.flow(.zero))
        let along = kayak.motion.velocity.z - stream.z
        let v = abs(along)
        // Sea Kayaker's tables scaled from a 5.0 m to this 4.0 m waterline: 16 N at 2.06 m/s, steep past 2.4 m/s.
        // It grows with the weight afloat, as when the cockpit is full of water.
        let drag = (3.25 * v * (1 + pow(v / 2.5, 6) * 0.7) + 0.9 * min(1, v * 10)) * kayak.body.mass / 106
        push(kayak.attitude.act([0, 0, -along * drag]), [0, -0.06, 0.1])

        let heel = kayak.heel
        let lying = abs(sin(heel))
        // On edge the wetted shape bends like a banana towards the low side, and the boat follows the bend.
        let bend = down > 0 ? 0.25 * sin(heel) : 0
        let each = 2 * Self.halfLength / Float(Self.strips)
        for i in 0..<Self.strips {
            let s = (Float(i) + 0.5) / Float(Self.strips) * 2 - 1
            let at = V3(0, -0.05, s * Self.halfLength)
            let offset = kayak.attitude.act(at)
            // How much of the side is really in the water here: waves bury one end and lift the other.
            let middle = kayak.attitude.act(V3(0, 0.05, at.z)).y + kayak.position.y
            let ends = pow(max(0, 1 - s * s), 0.35 + 0.8 * lying)
            let draft = min(0.32, max(0, water.height(offset) - middle + 0.162)) * ends
            guard draft > 0 else { continue }
            let relative = kayak.pointVelocity(at) - water.flow(offset)
            let across = dot(relative, right) + along * bend * 2 * s / Self.halfLength
            let area = draft * each
            // Blunt body drag, plus the steady side force of water leaving a slender hull at an angle.
            push(right * (-0.5 * HullShape.water * area * across * (1.05 * abs(across) + 0.10 * v)), at)
            // The sideways carried water is already on its way downhill.
            let swept = dot(water.acceleration(offset), right) * HullShape.water * 1.57 * draft * draft * each
            push(right * swept, at)
            let beam = 0.58 * pow(max(0, 1 - s * s), 0.6)
            for half in [Float(-0.2), 0.2] {
                let edge = V3(half * beam, at.y, at.z)
                let rise = kayak.pointVelocity(edge).y - water.flow(offset).y
                push([0, -rise * beam * 0.5 * each * (430 + 600 * abs(rise)), 0], edge)
            }
        }
        // On edge the stern lifts free. Level, it and the skeg steer like feathers on an arrow.
        for (at, area) in [
            (V3(0, -0.06, 1.75), Float(0.021) * (1 - 0.9 * lying)),
            (V3(0, -0.16, 1.55), 0.024 * skeg * (1 - 0.5 * lying)),
        ] where area > 0 {
            let offset = kayak.attitude.act(at)
            guard water.height(offset) > offset.y + kayak.position.y else { continue }
            let across = dot(kayak.pointVelocity(at) - water.flow(offset), right)
            push(right * (-0.5 * HullShape.water * area * across * (2.6 * v + 1.1 * abs(across))), at)
        }
    }
}
