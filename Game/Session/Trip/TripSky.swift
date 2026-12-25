import EngineCore
import simd

/// The edge of a fresh wind that comes over the lake.
struct Squall {
    /// Metres per second more that make a wind come this way.
    fileprivate static let rise: Float = 2
    /// Metres before the next chapter at which it shows, and how far off it is then.
    fileprivate static let (start, reach): (Float, Float) = (36, 72)
    fileprivate static let pace: Float = 9
    /// Metres per second the wind gains in one once it is here.
    fileprivate static let haste: Float = 1.6
    /// By now the whole lake looks like it.
    fileprivate static let gone: Float = -260

    /// Metres until it reaches the boat.
    let away: Float
    var strength: Float { simd_smoothstep(Self.gone, -80, away) * (1 - simd_smoothstep(60, Self.reach, away)) }
}

/// The light of the guided day. It follows the way and not the clock, so slow and fast players see the same.
struct TripSky {
    /// Hours of the day that may go by in a second, and metres per second the wind may change in one.
    private static let haste: (hour: Float, wind: Float) = (0.02, 0.25)

    /// Set to hold one kind of weather all day.
    var kind: Weather.Kind?
    private(set) var weather: Weather
    private var wind: Float
    /// Metres a fresh wind still has to come. It is behind the boat below zero.
    private var front: Float?

    var squall: Squall? { front.map { Squall(away: $0) } }

    init(_ sky: Trip.Sky, kind: Weather.Kind? = nil) {
        self.kind = kind
        weather = Self.read(sky, kind)
        wind = weather.windSpeed
    }

    private static func read(_ sky: Trip.Sky, _ kind: Weather.Kind?) -> Weather {
        let written = sky.weather
        guard let kind else { return written }
        var weather = Weather(kind, hour: sky.hour)
        weather.dayOfYear = written.dayOfYear
        return weather
    }

    /// `share` is how much of the way from one chapter to the next is done, and `left` the metres that remain of it.
    /// `calm` holds back the wind.
    mutating func update(
        _ dt: Float, from: Trip.Sky, to: Trip.Sky?, share: Float, left: Float, time: Float, calm: Float
    ) {
        let start = Self.read(from, kind)
        var goal = start
        var hour = from.hour
        if let to {
            let next = Self.read(to, kind)
            goal = start.turning(to: next, by: share)
            goal.windSpeed = mix(start.windSpeed, next.windSpeed, t: simd_smoothstep(0.55, 1, share))
            if next.windSpeed > start.windSpeed + Squall.rise {
                // A fresh wind comes all at once, as an edge one can see on the water.
                if front == nil, left < Squall.start { front = Squall.reach }
                goal.windSpeed = front == nil ? start.windSpeed : next.windSpeed
            }
            hour = mix(from.hour, to.hour, t: share)
        } else if let end = from.runTo, let over = from.over {
            hour = mix(from.hour, end, t: min(1, time / over))
        }
        func step(_ now: Float, _ goal: Float, _ most: Float) -> Float {
            now + min(most * dt, max(-most * dt, goal - now))
        }
        if let front {
            self.front = front > Squall.gone ? front - Squall.pace * dt : nil
            wind = front > 0 ? wind : step(wind, goal.windSpeed * calm, Squall.haste)
        } else {
            wind = step(wind, goal.windSpeed * calm, Self.haste.wind)
        }
        hour = step(weather.hour, hour, Self.haste.hour)
        weather = weather.turning(to: goal, by: 1 - exp(-dt / 6))
        weather.hour = hour
        weather.windSpeed = wind
    }
}
