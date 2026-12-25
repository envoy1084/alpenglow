import EngineCore
import simd

/// One soft ball of smoke, steam or cloud. Mirrors `Puff` in Shaders/FarShore/FarShore.metal.
struct Puff {
    /// Middle in metres, radius across.
    var place: V4
    /// How much it hides, seed, height over width, whiteness.
    var look: V4
}

/// Smoke from stoves on cool mornings and shreds of cloud that hang on the slopes after rain.
struct Vapours {
    /// Across the lake, and in the village that the kayak passes.
    private let chimneys, hearths: [V3]
    /// Middle of each shred, with its half width.
    private let shreds, banks: [V4]
    /// 1 right after rain, and dry again some hours later.
    private(set) var dampness: Float = 0
    private var hour: Float?
    private var time: Float = 0

    /// How long smoke lasts, how often a puff leaves, its first radius and how much it hides.
    private struct Smoke {
        let age, every, radius, cover: Float
        static let distant = Smoke(age: 75, every: 2.5, radius: 1.1, cover: 0.42)
        /// A summer hearth: thin, and gone within some 30 m.
        static let close = Smoke(age: 13, every: 0.2, radius: 0.45, cover: 0.13)
    }

    init(chimneys: [V3], hearths: [V3], lake: LakeSurvey) {
        self.chimneys = chimneys
        self.hearths = hearths
        var seed = Seed(value: 1811)
        shreds = (0..<30).compactMap { _ in
            let x = -5200 + 12000 * seed.next()
            let level = 130 + 620 * seed.next() * seed.next() + 60 * seed.next()
            // Up the slope from the middle of the lake until the ground stands this high.
            var z = 700 - 0.42 * x
            while z > -9000, lake.height(x, z) < level { z -= 25 }
            return z > -9000 ? V4(x, level + 45, z + 150, 110 + 190 * seed.next()) : nil
        }
        // Long flat banks between 900 and 1400 m above the sea, on both sides of the valley.
        banks = (0..<16).compactMap { index in
            let x = -5600 + 12000 * seed.next()
            let level = 340 + 500 * seed.next()
            let way: Float = index % 3 == 0 ? 25 : -25
            var z = 700 - 0.42 * x
            while abs(z) < 9000, lake.height(x, z) < level { z += way }
            return abs(z) < 9000 ? V4(x, level + 70, z - 8 * way, 170 + 130 * seed.next()) : nil
        }
    }

    mutating func update(_ dt: Float, _ weather: Weather) {
        time += dt
        var passed = weather.hour - (hour ?? weather.hour)
        if passed < 0 { passed += 24 }
        let source = max(
            weather.rain * 1.3, 0.55 * weather.mist, 0.5 * simd_smoothstep(0.95, 1.25, weather.clouds))
        dampness = hour == nil ? min(1, source) : max(min(1, source), dampness - passed / 3)
        hour = weather.hour
    }

    private func smokes(_ weather: Weather) -> Float {
        let morning = simd_smoothstep(4.8, 6, weather.hour) * (1 - simd_smoothstep(8.6, 10, weather.hour))
        return morning * (1 - simd_smoothstep(3, 6, weather.windSpeed)) * (1 - weather.rain)
    }

    func puffs(_ weather: Weather, traffic: ValleyTraffic) -> [Puff] {
        let wind = V3(weather.windDirection.x, 0, weather.windDirection.y) * weather.windSpeed
        return slopeCloud(wind) + stoves(chimneys, .distant, weather, wind)
            + stoves(lit(weather), .close, weather, wind) + steam(traffic, wind)
    }

    /// The hearths that burn: two in July, most in January.
    private func lit(_ weather: Weather) -> [V3] {
        let cold = 0.5 + 0.5 * cos((weather.dayOfYear - 15) / 365 * 2 * .pi)
        let count = min(hearths.count, 2 + Int(12 * cold))
        return (0..<count).map { hearths[($0 * 7 + 2) % hearths.count] }
    }

    private func slopeCloud(_ wind: V3) -> [Puff] {
        let amount = simd_smoothstep(0.1, 0.8, dampness)
        guard amount > 0 else { return [] }
        return shreds.enumerated().flatMap {
            Self.cloud($1, $0, long: 2.6, flat: 0.58, parts: 9, amount, wind, time)
        }
            + banks.enumerated().flatMap {
                Self.cloud($1, $0 + shreds.count, long: 6.5, flat: 0.34, parts: 15, amount, wind, time)
            }
    }

    /// One cloud of several balls. `long` and `flat` are its length and height over its half width.
    private static func cloud(
        _ shred: V4, _ index: Int, long: Float, flat: Float, parts: Int, _ amount: Float, _ wind: V3, _ time: Float
    ) -> [Puff] {
        let own = Float(index) * 0.618 - (Float(index) * 0.618).rounded(.down)
        guard own < 0.35 + 0.65 * amount else { return [] }
        return (0..<parts).map { part in
            let t = Float(part) / Float(parts - 1) - 0.5
            let sway = sin(time / 90 + own * 40 + Float(part) * 1.7)
            let radius = shred.w * (0.85 - 1.5 * t * t) * (0.75 + 0.35 * sin(own * 90 + Float(part) * 2.3))
            let centre =
                simd_make_float3(shred)
                + V3(
                    t * long * shred.w, sway * 9 + shred.w * 0.52 * flat * sin(own * 50 + Float(part) * 1.9),
                    -t * 0.42 * long * shred.w)
                + wind * 12 * sin(time / 240 + own * 6)
            return Puff(place: V4(centre, radius), look: V4(0.72 * amount, own * 9 + Float(part), flat, 1))
        }
    }

    private func stoves(_ chimneys: [V3], _ smoke: Smoke, _ weather: Weather, _ wind: V3) -> [Puff] {
        let amount = smokes(weather)
        guard amount > 0 else { return [] }
        // Cold air under warm air: smoke climbs a little and then lies down flat.
        return chimneys.enumerated().flatMap { index, chimney in
            (0..<Int(smoke.age / smoke.every)).map { step in
                let shift = time / smoke.every + Float(index) * 0.37
                let age = (Float(step) + shift - shift.rounded(.down)) * smoke.every
                let number = shift.rounded(.down) - Float(step)
                let own = number + Float(index) * 7
                // No two puffs are alike, and the fire breathes, so the plume tears instead of banding.
                func chance(_ salt: Float) -> Float {
                    let v = sin(own * 12.9898 + salt) * 43758.547
                    return v - v.rounded(.down)
                }
                let breath = 0.5 + 0.5 * sin(own * 0.31) * sin(own * 0.127 + 1)
                let lift = 34 * (1 - exp(-age / 14))
                let drift = wind * age * 0.32 + V3(0.35, 0, 0.12) * age
                let loose = V3(chance(1) - 0.5, (chance(2) - 0.5) * 0.7, chance(3) - 0.5) * age * 0.32
                let gone = 1 - age / smoke.age
                return Puff(
                    place: V4(
                        chimney + drift + loose + V3(0, lift, 0),
                        (smoke.radius + age * 0.17) * (0.7 + 0.7 * chance(4))),
                    look: V4(
                        smoke.cover * amount * gone * gone * min(1, age * 0.8) * (0.3 + 1.4 * chance(5)) * breath
                            * 1.6,
                        own, 0.8, 0.8))
            }
        }
    }

    private func steam(_ traffic: ValleyTraffic, _ wind: V3) -> [Puff] {
        (0..<60).flatMap { step in
            let beat = time / 0.7
            let age = (Float(step) + beat - beat.rounded(.down)) * 0.7
            let number = beat.rounded(.down) - Float(step)
            return traffic.plumes(age).map { chimney in
                let lift = 22 * (1 - exp(-age / 6)) + age * 1.3
                let gone = 1 - age / 42.7
                return Puff(
                    place: V4(
                        chimney + wind * age * 0.8
                            + V3(
                                sin(number * 3.1), lift + sin(number * 1.7) * age * 0.12,
                                cos(number * 2.3) * age * 0.1), 1.6 + age * 0.5),
                    look: V4(0.55 * gone * gone, number, 0.9, 1))
            }
        }
    }
}
