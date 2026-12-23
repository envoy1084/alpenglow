import EngineCore
import Foundation
import simd

/// Where the picture is taken from.
struct Eye {
    var position: V3
    var forward: V3
    var up: V3 = [0, 1, 0]
    /// Vertical angle of view in degrees.
    var fov: Float = 48
    /// Changes when the view cuts, so nothing blends across the cut.
    var shot = 0
}

/// Everything in the world that moves, and the light it moves in.
final class Scene {
    let lake: LakeSurvey
    var weather = Weather() {
        didSet {
            if weather.windSpeed != oldValue.windSpeed || weather.windFrom != oldValue.windFrom {
                swell = Swell(wind: weather.windSpeed, direction: weather.windDirection)
            }
        }
    }
    private(set) var swell: Swell
    private(set) var time: Float = 0
    var eye = Eye(position: [40, 1.1, -60], forward: [0, 0, -1])

    init(_ lake: LakeSurvey) {
        self.lake = lake
        swell = Swell(wind: weather.windSpeed, direction: weather.windDirection)
    }

    func update(_ dt: Float) {
        time += dt
        swell.advance(dt)
    }
}
