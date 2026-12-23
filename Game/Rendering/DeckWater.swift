import EngineCore
import Foundation
import simd

/// Lake water on the fore deck: a sheet that a plunging bow scoops up, runs aft and falls off the sides,
/// and the damp it leaves. The hull's own water pressure carries its weight.
struct DeckWater {
    /// From the bow, `first`, back to the cockpit, `spacing` apart, in metres. Shaders/Models.metal knows both.
    static let stations = 8
    static let first: Float = -2.0
    static let spacing: Float = 0.21

    /// Metres of water at each station, and how wet the deck still is, 0 to 1.
    private(set) var film = [Float](repeating: 0, count: stations)
    private(set) var damp = [Float](repeating: 0, count: stations)

    private static let deepest: Float = 0.025
    /// Seconds for half a sheet to leave over the rounded deck, and for a wet deck to dry in the sun.
    private static let shedding: Float = 0.30
    private static let drying: Float = 70

    static func place(_ station: Int) -> V3 {
        let z = first + (Float(station) + 0.5) * spacing
        return V3(0, Deck.top(0, z), z)
    }

    mutating func update(_ dt: Float, _ kayak: Kayak, _ swell: Swell) {
        // Water that came aboard stays behind while the boat moves on under it, and runs down the slope.
        let way = max(0, 0.3 + kayak.speed * 0.7 + kayak.forward.y * 3)
        let carried = min(0.9, way * dt / Self.spacing)
        for i in film.indices.reversed() {
            let ahead = i > 0 ? film[i - 1] : 0
            film[i] += (ahead - film[i]) * carried
            film[i] *= exp2(-dt / Self.shedding)
            let local = Self.place(i)
            let spot = kayak.point(local)
            let surface = swell.surface(spot.x, spot.z)
            // The surface climbs the hull by the head of its speed against it.
            let rush = max(0, surface.flow.y - kayak.pointVelocity(local).y)
            // Meeting the stem it piles up most, a wedge that sharp turns the rest aside.
            let meeting = max(0, kayak.speed - dot(surface.flow, kayak.forward))
            let ram = meeting * meeting * (i == 0 ? 0.6 : i == 1 ? 0.35 : 0)
            let climb = (rush * rush + ram) / (2 * HullShape.gravity)
            let over = surface.height + climb - spot.y
            film[i] = max(film[i], min(Self.deepest, over))
            damp[i] = film[i] > 0.0008 ? 1 : damp[i] * exp(-dt / Self.drying)
        }
    }
}
