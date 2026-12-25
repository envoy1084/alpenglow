import EngineCore
import Foundation
import simd

/// What the event director lets happen on a free trip along the shore.
extension Trials {
    static func events() throws {
        let events = try StagedEvent.load(URL(fileURLWithPath: "App/Resources"))
        let scene = try calm()
        let noon = outing(scene, events, hour: 15.5, minutes: 20)
        let small = noon.filter { $0.event.rank == .small }
        let large = noon.filter { $0.event.rank != .small }
        check("small events in twenty minutes", Float(small.count), 8...40, "")
        check("events worth telling", Float(large.count), 3...7, "")
        check("of them told twice", Float(large.count - Set(large.map(\.event.id)).count), 0...0, "")
        let calm = large.map { first in noon.first { $0.time > first.time }.map { $0.time - first.time } ?? 99 }
        check("quiet after each", calm.min() ?? 0, 39...400, "s")

        let dawn = outing(scene, events, hour: 5.6, minutes: 12, pace: 12)
        let suns = dawn.filter { $0.event.rank == .large }.map(\.event.id)
        check("the first sun takes the ridge, then the boat", suns == [.firstSun, .sunHere] ? 1 : 0, 1...1, "")

        scene.staging.isOpen = false
        let before = scene.staging.director.log.count
        run(scene, 90)
        check("events while someone is taught", Float(scene.staging.director.log.count - before), 0...0, "")

        // From first light on, a still morning, wind after noon and a quiet evening.
        for roll in [Float(0.1), 0.6, 0.9] {
            var days = DayCycle()
            days.begin(with: .clear, roll: roll)
            var weather = Weather(.clear, hour: 6)
            var most: (hour: Float, wind: Float) = (0, 0)
            var evening: Float = 0
            while weather.hour < 22 {
                days.advance(0.5, &weather)
                if weather.windSpeed > most.wind { most = (weather.hour, weather.windSpeed) }
                if weather.hour > 21.8 { evening = weather.windSpeed }
            }
            check("the day blows hardest at", most.hour, 12.5...17.5, "h")
            check("and is quiet at night", evening, 0.5...1.8, "m/s")
        }
    }

    /// `pace` is how many times faster than the clock the day goes.
    private static func outing(
        _ scene: Scene, _ events: [StagedEvent], hour: Float, minutes: Float, pace: Float = 1
    ) -> [EventDirector.Entry] {
        scene.weather = Weather(.fair, hour: hour)
        scene.begin(at: Start.all[0])
        scene.days.pace = 0
        scene.forgetEvents(events, seed: 11)
        scene.staging.isOpen = true
        scene.controls = Controls()
        run(scene, minutes * 60) { time in
            scene.weather.hour = hour + time * pace / 3600
            // Out along the bank, with a rest in every minute.
            scene.controls.drive = time.truncatingRemainder(dividingBy: 60) < 40 ? 0.7 : 0
        }
        for entry in scene.staging.director.log {
            print(
                "  \(entry.event.id) at \(Int(entry.time)) s,",
                Int(distance(entry.place, scene.kayak.position)), "m from the end")
        }
        return scene.staging.director.log
    }
}
