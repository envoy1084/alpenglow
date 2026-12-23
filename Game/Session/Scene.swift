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
    /// A quiet launch place off the wooded bank east of Iseltwald, looking up the lake.
    static let launch = (place: SIMD2<Float>(-60, 30), heading: Float(0.98))

    let lake: LakeSurvey
    let kayak: Kayak
    let moorings: Moorings
    private(set) var steamer = Steamer()
    var controls = Controls()
    var camera = CameraRig()
    var weather = Weather() {
        didSet {
            if weather.windSpeed != oldValue.windSpeed || weather.windFrom != oldValue.windFrom {
                swell = Swell(wind: weather.windSpeed, direction: weather.windDirection, time: swell.time)
            }
        }
    }
    var warning = StormWarning.off
    private(set) var swell: Swell
    private(set) var time: Float = 0
    /// Set to hold the view still for a capture.
    var fixedEye: Eye?
    private(set) var eye = Eye(position: [0, 1, 0], forward: [0, 0, -1])
    private var clock = FixedStep(hertz: 240)
    private var ticks = 0

    init(_ lake: LakeSurvey, assets: URL) throws {
        self.lake = lake
        moorings = try Moorings(assets)
        kayak = Kayak(
            try HullShape(assets.appendingPathComponent("Models/Kayak.hull")), at: Self.launch.place,
            heading: Self.launch.heading)
        swell = Swell(wind: weather.windSpeed, direction: weather.windDirection)
        eye = fixedEye ?? camera.update(0, kayak: kayak, swell: swell)
    }

    func restart() {
        kayak.reset(at: Self.launch.place, heading: Self.launch.heading)
        camera.select(camera.view)
    }

    func update(_ dt: Float) {
        for _ in 0..<clock.advance(dt) {
            swell.advance(clock.seconds)
            ticks += 1
            steamer.advance(to: Float(ticks) * clock.seconds)
            swell.wash = steamer.wash
            moorings.update(clock.seconds, swell: swell, weather: weather, steamer: steamer, kayak: kayak.position)
            kayak.update(clock.seconds, controls, scene: self)
        }
        time += dt
        eye = fixedEye ?? camera.update(dt, kayak: kayak, swell: swell)
    }
}
