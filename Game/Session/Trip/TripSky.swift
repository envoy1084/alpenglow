import EngineCore
import simd

/// The light of the guided day. It follows the way and not the clock, so slow and fast players see the same.
struct TripSky {
    /// Hours of the day that may go by in a second, and metres per second the wind may change in one.
    private static let haste: (hour: Float, wind: Float) = (0.02, 0.25)

    /// Set to hold one kind of weather all day.
    var kind: Weather.Kind?
    private(set) var weather: Weather
    private var wind: Float

    init(_ sky: Trip.Sky, kind: Weather.Kind? = nil) {
        self.kind = kind
        weather = Self.read(sky, kind)
        wind = weather.windSpeed
    }

    private static func read(_ sky: Trip.Sky, _ kind: Weather.Kind?) -> Weather {
        kind.map { Weather($0, hour: sky.hour) } ?? sky.weather
    }

    /// `share` is how much of the way from one chapter to the next is done. `calm` holds back the wind.
    mutating func update(_ dt: Float, from: Trip.Sky, to: Trip.Sky?, share: Float, time: Float, calm: Float) {
        let start = Self.read(from, kind)
        var goal = start
        var hour = from.hour
        if let to {
            let next = Self.read(to, kind)
            goal = start.turning(to: next, by: share)
            // The wind changes on the last part of the way, as a front one can see coming.
            goal.windSpeed = mix(start.windSpeed, next.windSpeed, t: simd_smoothstep(0.55, 1, share))
            hour = mix(from.hour, to.hour, t: share)
        } else if let end = from.runTo, let over = from.over {
            hour = mix(from.hour, end, t: min(1, time / over))
        }
        func step(_ now: Float, _ goal: Float, _ most: Float) -> Float {
            now + min(most * dt, max(-most * dt, goal - now))
        }
        wind = step(wind, goal.windSpeed * calm, Self.haste.wind)
        hour = step(weather.hour, hour, Self.haste.hour)
        weather = weather.turning(to: goal, by: 1 - exp(-dt / 6))
        weather.hour = hour
        weather.windSpeed = wind
    }
}
