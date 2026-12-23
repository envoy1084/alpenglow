import EngineCore
import simd

/// Paragliders in the lift over the sunny slope and airliners far above them.
struct AirTraffic {
    struct Airliner {
        let position: V3
        let velocity: V3
        /// Seconds of trail behind it.
        let trail: Float
    }

    private static let cruise: Float = 10_100
    private static let speed: Float = 232
    /// Seconds from one airliner to the next.
    private static let interval: Float = 420
    private static let crossing: Float = 560
    /// Middle of each climb, metres above the lake. The slope faces the sun, so the lift stays along it.
    private static let thermals: [V3] = [[-1250, 1120, -3500], [700, 520, -2700], [2300, 1450, -4950]]
    private var time: Float = 0

    mutating func update(_ dt: Float) { time += dt }

    static func soars(_ weather: Weather) -> Bool {
        weather.rain < 0.02 && weather.windSpeed < 6 && weather.clouds < 0.9 && weather.mist < 0.4
            && weather.hour > 10 && weather.hour < 19.2
    }

    /// Poses with +X right, +Y up and -Z ahead.
    func gliders(_ weather: Weather) -> [Matrix] {
        guard Self.soars(weather) else { return [] }
        return Self.thermals.enumerated().map { index, middle in
            let beat = time / (23 + 4 * Float(index)) * 2 * .pi + Float(index) * 2.1
            let wander = time / (190 + 37 * Float(index)) * 2 * .pi + Float(index)
            let turn: Float = index == 1 ? -1 : 1
            let place =
                middle + V3(420 * sin(wander), 150 * sin(wander * 0.7 + 1), 160 * cos(wander * 1.3))
                + V3(cos(beat), 0, turn * sin(beat)) * 48
            let ahead = V3(-sin(beat), -0.1, turn * cos(beat))
            let right = normalize(cross(ahead, V3(0, 1, 0)))
            // A circling wing leans into its turn.
            let bank = rotation(-0.42 * turn, V3(0, 0, -1))
            let level = Matrix(
                V4(right, 0), V4(normalize(cross(right, ahead)), 0), V4(-normalize(ahead), 0), V4(place, 1))
            return level * bank
        }
    }

    var airliners: [Airliner] {
        let first = Int((time + 200) / Self.interval)
        return [first, first - 1].compactMap { number in
            let age = time + 200 - Float(number) * Self.interval
            guard number >= 0, age < Self.crossing else { return nil }
            // Two airways cross over the Alps.
            let bearing: Float = number.isMultiple(of: 2) ? 2.42 : 5.05
            let ahead = V3(sin(bearing), 0, -cos(bearing))
            let side = V3(ahead.z, 0, -ahead.x) * (Float(number % 5) * 5200 - 9000)
            let velocity = ahead * Self.speed
            return Airliner(
                position: side + V3(0, Self.cruise, 0) + velocity * (age - Self.crossing / 2), velocity: velocity,
                trail: min(age, 230))
        }
    }
}
