import EngineCore
import Foundation
import simd

/// What the hull of another small boat does to the player's kayak and to the lake.
extension SmallBoat {
    var ahead: SIMD2<Float> { SIMD2(sin(heading), -cos(heading)) }

    /// With the person on it.
    private var mass: Float { stands ? 88 : 105 }
    private var long: Float { stands ? 1.65 : 2.15 }

    /// The hull in three boxes that follow its taper. `body` tells the moorings whose they are.
    func obstacles(body: Int) -> [Obstacle] {
        let wide: Float = stands ? 0.37 : 0.27
        let top: Float = stands ? 0.09 : 0.26
        return [(Float(0), Float(0.5), Float(1)), (-0.67, 0.17, 0.62), (0.67, 0.17, 0.62)].map {
            middle, half, share in
            let at = spot + ahead * middle * long
            return Obstacle(
                position: V3(at.x, place.columns.3.y + (top - 0.1) / 2, at.y),
                halfExtents: V3(wide * share, (top + 0.1) / 2, half * long), heading: heading,
                velocity: V3(way.x, 0, way.y), mass: mass, body: body)
        }
    }

    /// An impulse in newton seconds at a place in the world. The water that moves along makes the hull heavier.
    mutating func shove(_ impulse: V3, at point: V3) {
        let arm = SIMD2(point.x, point.z) - spot
        let push = SIMD2(impulse.x, impulse.z)
        drift += push / (mass * 1.4)
        spin += (arm.x * push.y - arm.y * push.x) / (mass * long * long * 0.4)
        startled = 1.5
    }

    /// A hull that glides lifts the lake ahead of its middle and lets it down behind. Its paddle stirs it.
    var pushes: [WakeField.Push] {
        let section: Float = stands ? 0.020 : 0.042
        let radius: Float = 0.24
        let rate = speed * section / (.pi * radius * radius)
        var result = [(Float(0.86), Float(0.55)), (0.55, 0.45), (-0.55, -0.45), (-0.86, -0.55)].map { end, share in
            let at = spot + ahead * end * long
            return WakeField.Push(
                place: V4(at.x, at.y, radius, 0),
                force: V4(rate * share, 0, 0, end > 0.8 ? max(0, speed - 0.9) * 5 : 0))
        }
        if let blade = bladeInWater {
            result.append(
                WakeField.Push(
                    place: V4(blade.x, blade.z, 0.13, 0), force: V4(0, -ahead.x * 0.5, -ahead.y * 0.5, 1.2)))
        }
        return result
    }

    private var bladeInWater: V3? {
        let blade = stands ? simd_make_float3(oar * V4(0, -1.75, 0, 1)) : stroke.blade(workSide)
        let at = simd_make_float3(place * V4(blade, 1))
        return at.y < place.columns.3.y - 0.05 ? at : nil
    }
}
