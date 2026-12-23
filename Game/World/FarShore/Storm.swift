import EngineCore
import simd

/// Lightning inside the rain clouds.
struct Storm {
    struct Strike {
        /// Seconds of play at which it flashed.
        let time: Float
        /// Middle of the channel, in metres.
        let place: V3
        /// 0 to 1.
        let power: Float

        /// Metres to a listener. Thunder arrives about three seconds later for every kilometre.
        func distance(from listener: V3) -> Float { simd_distance(place, listener) }
        func delay(to listener: V3) -> Float { distance(from: listener) / 343 }

        /// Brightness now. A flash is a few return strokes down one channel, then an afterglow.
        func glow(at now: Float) -> Float {
            let age = now - time
            guard age >= 0, age < 1.2 else { return 0 }
            var sum: Float = 0
            for (start, share) in [(0, 0.7), (0.07, 1), (0.19, 0.55), (0.31, 0.3)] as [(Float, Float)]
            where age >= start {
                sum += share * exp(-(age - start) / 0.045) + share * 0.12 * exp(-(age - start) / 0.25)
            }
            return sum * power
        }
    }

    /// The latest one. The sound of the lake reads it.
    private(set) var strike: Strike?
    private var wait: Float = 6
    private var seed = Seed(value: 1752)

    /// How ready the clouds are to strike, 0 to 1.
    static func anger(_ weather: Weather) -> Float {
        simd_smoothstep(0.45, 0.9, weather.rain) * simd_smoothstep(0.9, 1.2, weather.clouds)
    }

    mutating func update(_ dt: Float, now: Float, weather: Weather) {
        let anger = Self.anger(weather)
        guard anger > 0 else { return }
        wait -= dt * anger
        guard wait <= 0 else { return }
        wait = 7 + 34 * seed.next() * seed.next() * 2
        let bearing = seed.next() * 2 * .pi
        let range = 1800 + 9000 * seed.next()
        strike = Strike(
            time: now, place: V3(sin(bearing) * range, 2000 + 900 * seed.next(), cos(bearing) * range),
            power: 0.45 + 0.55 * seed.next())
    }
}
