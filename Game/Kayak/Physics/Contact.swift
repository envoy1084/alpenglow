import EngineCore
import Foundation
import simd

/// Hard edges against the kayak: jetties, hulls and buoys push back where they touch it.
enum Contact {
    struct Touch {
        /// Newtons on the kayak in world axes.
        let force: V3
        /// Where, in the kayak's own axes.
        let local: V3
        let body: Int?
    }

    /// Discs along the hull, seen from above, and one for the paddler's trunk.
    private static let discs: [(at: V3, radius: Float, low: Float, high: Float)] = {
        let stations: [Float] = [
            -2.1, -1.95, -1.75, -1.5, -1.2, -0.8, -0.4, 0, 0.4, 0.8, 1.2, 1.5, 1.75, 1.95, 2.1,
        ]
        let hull = stations.map { z -> (at: V3, radius: Float, low: Float, high: Float) in
            let end = z / 2.15
            return (V3(0, 0.12, z), 0.03 + 0.285 * pow(max(0, 1 - end * end), 0.8), -0.10, 0.26)
        }
        return hull + [(V3(0, 0.62, 0.12), 0.22, 0.3, 1.0)]
    }()

    static func touches(_ kayak: Kayak, _ obstacles: [Obstacle]) -> [Touch] {
        guard !obstacles.isEmpty else { return [] }
        var result: [Touch] = []
        for disc in discs {
            let place = kayak.point(disc.at)
            let motion = kayak.pointVelocity(disc.at)
            let low = place.y - disc.at.y + disc.low
            let high = place.y - disc.at.y + disc.high
            for obstacle in obstacles {
                let middle = obstacle.position.y
                guard low < middle + obstacle.halfExtents.y, high > middle - obstacle.halfExtents.y else {
                    continue
                }
                let edge = obstacle.nearest(SIMD2(place.x, place.z))
                let sink = disc.radius - edge.distance
                guard sink > 0 else { continue }
                let away = V3(edge.away.x, 0, edge.away.y)
                let relative = motion - obstacle.velocity
                let into = dot(relative, away)
                // Polyethylene on wood: gives a little, returns a little.
                let press = min(4200, max(0, sink * 42000 - into * 1500))
                let slip = relative - away * into
                let rub = slip * (-0.28 * press / max(0.08, length(slip)))
                let local = disc.at + kayak.attitude.inverse.act(-away * disc.radius)
                result.append(Touch(force: away * press + rub, local: local, body: obstacle.body))
            }
        }
        return result
    }
}
