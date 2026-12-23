import EngineCore
import Foundation
import simd

/// Hull on stones and sand: contact points press, stick and scrape.
struct Grounding {
    /// Fibreglass on wet shingle.
    private static let friction: Float = 0.42
    private static let stiffness: Float = 14000
    /// How far a stuck point gives, in metres, before it slides.
    private static let give: Float = 0.006

    /// Along the keel and chines, then the deck edges for a boat on its side or upside down.
    private static let points: [V3] =
        [Float(-1.95), -1.2, -0.4, 0.4, 1.2, 1.9].flatMap { z in
            [Float(-0.17), 0, 0.17].map { x in
                let end = abs(z) / 2.1
                return V3(x * (1 - end * end), -0.11 + 0.10 * pow(end, 4), z)
            }
        }
        + [Float(-1.7), -0.6, 0.6, 1.7].flatMap { z in
            [Float(-1), 1].map { V3($0 * 0.32 * (1 - pow(abs(z) / 2.1, 2.5)), 0.20, z) }
        }

    private(set) var aground = false
    /// Power lost to rubbing, in watts, for sound and haptics.
    private(set) var scrape: Float = 0
    private var stuck = [V3](repeating: .zero, count: points.count)

    mutating func apply(
        _ dt: Float, _ kayak: Kayak, _ lake: LakeSurvey, _ push: (_ world: V3, _ local: V3) -> Void
    ) {
        aground = false
        scrape = 0
        for (i, at) in Self.points.enumerated() {
            let place = kayak.point(at)
            let sink = lake.height(place.x, place.z) - place.y
            if sink > 0 {
                touch(dt, i, at, sink: sink, normal: lake.normal(place.x, place.z), kayak, push)
            } else {
                stuck[i] = .zero
            }
        }
        // Obstacles (rocks, piers, walls) join here: for each one near the hull, find how deep a point
        // is inside it and its outward normal, then call `touch` the same way.
    }

    private mutating func touch(
        _ dt: Float, _ i: Int, _ at: V3, sink: Float, normal: V3, _ kayak: Kayak,
        _ push: (_ world: V3, _ local: V3) -> Void
    ) {
        aground = true
        let motion = kayak.pointVelocity(at)
        let into = dot(motion, normal)
        let press = max(0, min(2600, sink * Self.stiffness) - into * 420)
        let slip = motion - normal * into
        // A bristle bends until friction gives way, so the boat can rest on a slope and still slide off.
        let limit = Self.friction * press
        let spring = limit / Self.give
        var bend = stuck[i] - normal * dot(stuck[i], normal) + slip * dt
        let reach = length(bend)
        if reach > Self.give {
            bend *= Self.give / reach
            scrape += limit * length(slip)
        }
        stuck[i] = bend
        push(normal * press - bend * spring - slip * min(120, spring * 0.05), at)
    }
}
