import EngineCore
import Foundation
import simd

/// Lets time pass on the lake and the weather change with it.
struct DayCycle {
    /// Hours of the day for each hour of play. Zero stops the clock.
    var pace: Float = 24
    /// Keeps today's weather while the clock runs.
    var holds = false

    private var from: Weather?
    private var to: Weather?
    private var share: Float = 1
    private var plan = DayPlan(.fine)
    /// Hours that the weather the player chose stays at least.
    private var untilTurn: Float = 1.2
    private var seed = Seed(value: 1914)

    /// A day that goes on from the weather it begins with. `roll` is from 0 to 1.
    mutating func begin(with kind: Weather.Kind, roll: Float) {
        plan = DayPlan(DayPlan.character(after: kind, roll: roll))
        (from, to, share, untilTurn) = (nil, nil, 1, 1.2)
    }

    /// Start turning towards another weather now.
    mutating func turn(_ now: Weather, to kind: Weather.Kind, wind: Float? = nil) {
        var next = Weather(kind, hour: now.hour)
        if let wind { next.windSpeed = wind }
        (from, to, share) = (now, next, 0)
    }

    mutating func advance(_ dt: Float, _ weather: inout Weather) {
        let hours = dt / 3600 * pace
        let before = weather.hour
        weather.hour += hours
        if weather.hour >= 24 {
            weather.hour -= 24
            weather.dayOfYear = weather.dayOfYear.truncatingRemainder(dividingBy: 365) + 1
        }
        if let from, let to, share < 1 {
            // A change takes most of an hour of the day, and at least a minute of play.
            share = min(1, share + min(max(hours / 0.7, dt / 240), dt / 60))
            let hour = weather.hour
            let day = weather.dayOfYear
            let gust = weather.gust
            weather = from.turning(to: to, by: simd_smoothstep(0, 1, share))
            weather.hour = hour
            weather.dayOfYear = day
            weather.gust = gust
            return
        }
        guard !holds, pace > 0 else { return }
        untilTurn -= hours
        guard let turn = plan.turns.last(where: { $0.hour > before && $0.hour <= weather.hour }) else { return }
        // Each morning is the start of another day.
        if turn.hour == plan.turns.first?.hour {
            plan = DayPlan(DayPlan.character(after: .clear, roll: seed.next()))
        }
        if untilTurn < 0 { self.turn(weather, to: turn.kind, wind: turn.wind) }
    }
}
