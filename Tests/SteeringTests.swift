import EngineCore
import Foundation
import simd

/// The bow stays where the player pointed it, in every weather.
extension Trials {
    static func steering() throws {
        /// Degrees off after `seconds` of the simple controls, with the wind and the waves from behind the boat.
        func turned(_ weather: Weather, _ seconds: Float, _ help: Settings.Steering, _ ask: (Float) -> Wish)
            throws -> Float
        {
            let scene = try calm()
            // Open water, where the waves have room.
            scene.begin(at: Start(name: "", note: "", place: [-1300, -600], heading: 48 * .pi / 180))
            scene.weather.windSpeed = weather.windSpeed
            scene.weather.windFrom = 48 + 190
            var strokes = StrokeInput()
            var keeper = HeadingKeeper()
            var total: Float = 0
            var last = heading(scene.kayak)
            for i in 0..<Int(seconds * 60) {
                var controls = strokes.update(1 / 60, ask(Float(i) / 60), kayak: scene.kayak, assist: .natural)
                keeper.update(1 / 60, scene.kayak, level: help.level, sweeps: true, &controls)
                scene.controls = controls
                scene.update(1 / 60)
                let now = heading(scene.kayak)
                total += angleDelta(now - last) * 180 / .pi
                last = now
            }
            return total
        }
        func tap(_ wish: Wish) -> (Float) -> Wish { { $0 < 0.1 ? wish : Wish() } }
        for kind in Weather.Kind.allCases {
            let weather = Weather(kind, hour: 12)
            let name = kind.rawValue
            check(
                "\(name): a tap ahead keeps the bow", try turned(weather, 10, .steady, tap(Wish(drive: 1))),
                -5...5, "degrees")
            check(
                "\(name): a tap to the right turns", try turned(weather, 10, .steady, tap(Wish(turn: 1))), 8...20,
                "degrees")
            check(
                "\(name): a boat at rest stays", try turned(weather, 60, .steady) { _ in Wish() }, -10...10,
                "degrees")
        }
        let moved = try calm()
        var keeper = HeadingKeeper()
        for course: Float in [0, 2] {
            moved.begin(at: Start(name: "", note: "", place: [-1300, -600], heading: course))
            for _ in 0..<600 {
                var controls = Controls()
                keeper.update(1 / 60, moved.kayak, level: Settings.Steering.steady.level, sweeps: false, &controls)
                moved.controls = controls
                moved.update(1 / 60)
            }
        }
        check(
            "a boat put elsewhere keeps the course it has there", (heading(moved.kayak) - 2) * 180 / .pi, -10...10,
            "degrees")
        let fair = Weather(.fair, hour: 12)
        check(
            "holds its course for a minute", try turned(fair, 60, .steady) { _ in Wish(drive: 1) }, -12...12,
            "degrees")
        let blown = try turned(Weather(.breezy, hour: 12), 30, .steady, tap(Wish(turn: -1)))
        check("a stiff breeze does not take the boat away", blown, -30 ... -8, "degrees")
        let alone = abs(try turned(fair, 60, .off) { _ in Wish(drive: 1) })
        check("without help it needs correcting", alone, 20...180, "degrees")
    }
}
