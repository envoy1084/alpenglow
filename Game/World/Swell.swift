import EngineCore
import Foundation
import simd

/// The waves the kayak floats on, longer than about one metre. The GPU draws the same sum
/// into a 64 m tile, so what you see is what lifts the hull.
///
/// Every direction and length has its wave from the start. Wind only changes how high each one stands,
/// slowly, so the lake never jumps when the wind shifts.
struct Swell {
    static let width: Float = 64
    private static let count = 224
    private static let gravity: Float = 9.81
    /// Pulse in radians a second, from 22 m waves to 1 m waves.
    private static let band: ClosedRange<Float> = 1.66...7.85
    /// Seconds for the lake to answer a change of wind.
    private static let memory: Float = 25
    /// Waves lower than this are not worth adding up, in metres.
    private static let least: Float = 0.0004

    struct Wave {
        let turns: SIMD2<Float>
        let number: SIMD2<Float>
        let way: SIMD2<Float>
        let pulse: Float
        let phase: Float
        /// Pulse before it was fitted to the tile, and the share of the band it stands for.
        let wanted: Float
        let share: Float
        var amplitude: Float = 0
        var goal: Float = 0
    }

    private var waves: [Wave]
    /// The ones high enough to matter now.
    private var standing: [Wave] = []
    /// What the steamer adds.
    var wash = Wash()
    /// What comes back from the shore and from the boat's own wake.
    var echo = Echo()
    /// Metres a second that the whole lake drifts.
    var current = SIMD2<Float>.zero
    /// Height of the waves against those the wind would raise.
    var share: Float = 1
    private(set) var time: Float = 0

    init(wind: Float, direction: SIMD2<Float>, fetch: Float = 5200) {
        var seed = Seed(value: 1307)
        let span = log(Self.band.upperBound / Self.band.lowerBound)
        waves = (0..<Self.count).map { i in
            let wanted = Self.band.lowerBound * exp(span * (Float(i) + seed.next()) / Float(Self.count))
            // The golden angle spreads the directions of neighbours in length all round.
            let angle = (Float(i) * 0.618034 + seed.next() * 0.12) * 2 * .pi
            let k = wanted * wanted / Self.gravity
            var turns = (SIMD2(cos(angle), sin(angle)) * k * Self.width / (2 * .pi)).rounded(
                .toNearestOrAwayFromZero)
            if turns == .zero { turns.x = 1 }
            let number = turns * (2 * .pi / Self.width)
            return Wave(
                turns: turns, number: number, way: normalize(number), pulse: sqrt(Self.gravity * length(number)),
                phase: seed.next() * 2 * .pi, wanted: wanted, share: wanted * span * 2 * .pi / Float(Self.count))
        }
        follow(wind: wind, direction: direction, fetch: fetch, atOnce: true)
    }

    /// Share of its JONSWAP height a wave of this pulse reaches. That law was measured in stronger winds. No wave
    /// outruns the wind that feeds it, and below some 2 m/s water damps most of what the wind gives. What
    /// is left of older waves rocks on.
    private static func grown(_ pulse: Float, wind: Float) -> Float {
        let fed = 1 - simd_smoothstep(1, 1.3, gravity / pulse / wind)
        return 0.2 + 0.8 * fed * simd_smoothstep(1.2, 2.6, wind)
    }

    /// Head for the JONSWAP sea of this wind and the open water upwind (Hasselmann 1973).
    mutating func follow(wind: Float, direction: SIMD2<Float>, fetch: Float = 5200, atOnce: Bool = false) {
        let g = Self.gravity
        let u = max(0.4, wind)
        let peak = 22 * pow(g * g / (u * fetch), 1 / 3)
        let alpha = 0.076 * pow(u * u / (fetch * g), 0.22)
        for i in waves.indices {
            let w = waves[i].wanted
            let sigma: Float = w < peak ? 0.07 : 0.09
            let hump = exp(-pow(w - peak, 2) / (2 * sigma * sigma * peak * peak))
            let energy = alpha * g * g / pow(w, 5) * exp(-1.25 * pow(peak / w, 4)) * pow(3.3, hump)
            // Waves near the peak run with the wind. Shorter ones fan out.
            let s: Float = w < peak ? 9 : 1.6 + 7.4 * pow(peak / w, 2)
            let ahead = max(0, 0.5 + 0.5 * dot(waves[i].way, direction))
            // Share of the energy for each radian, as cos(half the angle) to the power 2s.
            let fan = pow(ahead, s) * sqrt((s + 0.25) / .pi) / 2
            waves[i].goal = share * Self.grown(w, wind: u) * sqrt(2 * energy * fan * waves[i].share)
            if atOnce { waves[i].amplitude = waves[i].goal }
        }
        gather()
    }

    private mutating func gather() { standing = waves.filter { $0.amplitude > Self.least } }

    mutating func advance(_ dt: Float) {
        time += dt
        echo.advance(dt)
        let step = 1 - exp(-dt / Self.memory)
        var moved = false
        for i in waves.indices where abs(waves[i].goal - waves[i].amplitude) > 1e-6 {
            waves[i].amplitude += (waves[i].goal - waves[i].amplitude) * step
            moved = true
        }
        if moved { gather() }
    }

    /// Turns across the tile, amplitude and phase now, as the shader reads them.
    var packed: [V4] {
        standing.map {
            V4(
                $0.turns.x, $0.turns.y, $0.amplitude,
                ($0.pulse * time + $0.phase).truncatingRemainder(dividingBy: 2 * .pi))
        }
    }

    struct Surface {
        var height: Float = 0
        var slope = SIMD2<Float>.zero
        /// Orbital speed of the water at the surface.
        var flow = V3.zero
    }

    /// Water surface above a fixed place. Crests lean, so step back once to the water that came from there.
    /// `below` gives what the water does that many metres down, where short waves have died away.
    func surface(_ x: Float, _ z: Float, below: Float = 0) -> Surface {
        var at = SIMD2(x, z)
        var result = Surface()
        for pass in 0..<2 {
            result = Surface()
            var shift = SIMD2<Float>.zero
            for wave in standing {
                let a = dot(wave.number, at) - wave.pulse * time - wave.phase
                let amplitude = below > 0 ? wave.amplitude * exp(-length(wave.number) * below) : wave.amplitude
                let s = sin(a) * amplitude
                let c = cos(a) * amplitude
                shift -= wave.way * s
                result.height += c
                result.slope -= wave.number * s
                result.flow += V3(wave.way.x * c, s, wave.way.y * c) * wave.pulse
            }
            if pass == 0 { at = SIMD2(x, z) - shift }
        }
        result.flow += V3(current.x, 0, current.y)
        wash.add(to: &result, x, z)
        echo.add(to: &result, x, z)
        return result
    }
}
