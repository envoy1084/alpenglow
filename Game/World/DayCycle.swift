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
    /// Hours of the day until the weather turns again.
    private var wait: Float = 2.5
    private var seed = Seed(value: 1914)

    /// What usually follows on a summer day here. Mist belongs to the early morning.
    private static func next(after hour: Float, roll: Float) -> Weather.Kind {
        switch hour {
        case 3..<8: return roll < 0.45 ? .mist : roll < 0.8 ? .clear : .fair
        case 8..<13: return roll < 0.3 ? .clear : roll < 0.8 ? .fair : .breezy
        case 13..<19: return roll < 0.4 ? .fair : roll < 0.65 ? .breezy : roll < 0.82 ? .overcast : .rain
        default: return roll < 0.5 ? .clear : roll < 0.85 ? .fair : .overcast
        }
    }

    /// Start turning towards another weather now.
    mutating func turn(_ now: Weather, to kind: Weather.Kind) {
        (from, to, share) = (now, Weather(kind, hour: now.hour), 0)
    }

    mutating func advance(_ dt: Float, _ weather: inout Weather) {
        let hours = dt / 3600 * pace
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
            weather = from.turning(to: to, by: simd_smoothstep(0, 1, share))
            weather.hour = hour
            weather.dayOfYear = day
            return
        }
        guard !holds, pace > 0 else { return }
        wait -= hours
        if wait <= 0 {
            wait = 1.5 + 3 * seed.next()
            turn(weather, to: Self.next(after: weather.hour, roll: seed.next()))
        }
    }
}
