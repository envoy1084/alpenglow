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
        let half = V3(stands ? 0.37 : 0.27, stands ? 0.09 : 0.26, long)
        return Obstacle.hull(
            at: V3(spot.x, place.columns.3.y, spot.y), half: half, heading: heading, velocity: V3(way.x, 0, way.y),
            mass: mass, body: body)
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
        WakeField.Push.hull(at: spot, ahead: ahead, long: long, section: stands ? 0.020 : 0.042, speed: speed)
            + (bladeInWater.map { [.blade(at: $0, push: -ahead * 0.5)] } ?? [])
    }

    private var bladeInWater: V3? {
        let blade = stands ? simd_make_float3(oar * V4(0, -1.75, 0, 1)) : stroke.blade(workSide)
        let at = simd_make_float3(place * V4(blade, 1))
        return at.y < place.columns.3.y - 0.05 ? at : nil
    }
}

extension Obstacle {
    /// A slim hull as three boxes that follow its taper.
    static func hull(
        at place: V3, half: V3, heading: Float, velocity: V3, mass: Float, body: Int
    ) -> [Obstacle] {
        let ahead = SIMD2(sin(heading), -cos(heading))
        return [(Float(0), Float(0.5), Float(1)), (-0.67, 0.17, 0.62), (0.67, 0.17, 0.62)].map {
            middle, share, taper in
            let off = ahead * middle * half.z
            return Obstacle(
                position: place + V3(off.x, (half.y - 0.1) / 2, off.y),
                halfExtents: V3(half.x * taper, (half.y + 0.1) / 2, share * half.z), heading: heading,
                velocity: velocity, mass: mass, body: body)
        }
    }
}

extension WakeField.Push {
    /// `section` is the area in square metres that the hull pushes aside.
    static func hull(at spot: SIMD2<Float>, ahead: SIMD2<Float>, long: Float, section: Float, speed: Float)
        -> [Self]
    {
        let radius: Float = 0.24
        let rate = speed * section / (.pi * radius * radius)
        return [(Float(0.86), Float(0.55)), (0.55, 0.45), (-0.55, -0.45), (-0.86, -0.55)].map { end, share in
            let at = spot + ahead * end * long
            return Self(
                place: V4(at.x, at.y, radius, 0),
                force: V4(rate * share, 0, 0, end > 0.8 ? max(0, speed - 0.9) * 5 : 0))
        }
    }

    static func blade(at place: V3, push: SIMD2<Float>) -> Self {
        Self(place: V4(place.x, place.z, 0.13, 0), force: V4(0, push.x, push.y, 1.2))
    }
}
