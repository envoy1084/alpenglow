import EngineCore
import simd

/// Single events the world reports: a knock on the hull, a flash of lightning, the steamer's whistle.
struct Happenings {
    private var flashed: Float?
    private var whistled = false
    private var knocked = 0

    mutating func update(_ scene: Scene, hull: HullSound, valley: Valley, listener: V3) {
        if let strike = scene.farShore.storm.strike, strike.time != flashed {
            flashed = strike.time
            valley.strike(at: strike.place, power: strike.power, listener: listener)
        }
        let steamer = scene.steamer
        if steamer.whistling, !whistled {
            valley.sail(from: V3(steamer.place.x, 9, steamer.place.y), listener: listener)
        }
        whistled = steamer.whistling
        if let knock = scene.moorings.knock, knock.count != knocked {
            knocked = knock.count
            hull.knock(knock.rock ? .rock : .wood, at: knock.place, speed: knock.speed)
        }
    }
}
