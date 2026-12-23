import EngineCore
import Foundation
import simd

/// The waves the kayak floats on, longer than about one metre. The GPU draws the same sum
/// into a 64 m tile, so what you see is what lifts the hull.
struct Swell {
    static let width: Float = 64
    static let count = 56

    struct Wave {
        var turns: SIMD2<Float>
        var amplitude: Float
        var pulse: Float
        var phase: Float
    }

    let waves: [Wave]
    private(set) var time: Float = 0

    /// JONSWAP waves for the wind and the open water upwind (Hasselmann 1973).
    init(wind: Float, direction: SIMD2<Float>, fetch: Float = 5200, time: Float = 0) {
        self.time = time
        let g: Float = 9.81
        let u = max(0.4, wind)
        let peak = 22 * pow(g * g / (u * fetch), 1 / 3)
        let alpha = 0.076 * pow(u * u / (fetch * g), 0.22)
        let top = sqrt(g * 2 * Float.pi / 1.0)
        let low = min(peak * 0.72, top * 0.7)
        var seed = Seed(value: 1307)
        var result: [Wave] = []
        let step = (top - low) / Float(Self.count)
        for i in 0..<Self.count {
            let w = low + (Float(i) + seed.next()) * step
            let sigma: Float = w < peak ? 0.07 : 0.09
            let hump = exp(-pow(w - peak, 2) / (2 * sigma * sigma * peak * peak))
            let energy = alpha * g * g / pow(w, 5) * exp(-1.25 * pow(peak / w, 4)) * pow(3.3, hump)
            // Waves near the peak run with the wind. Shorter ones fan out.
            let fan = (seed.next() + seed.next() + seed.next() - 1.5) * (0.42 + 0.35 * min(2, w / peak - 0.7))
            let c = cos(fan)
            let s = sin(fan)
            let way = SIMD2(direction.x * c - direction.y * s, direction.x * s + direction.y * c)
            let k = w * w / g
            var turns = (way * k * Self.width / (2 * .pi)).rounded(.toNearestOrAwayFromZero)
            if turns == .zero { turns.x = way.x < 0 ? -1 : 1 }
            let real = length(turns) * 2 * .pi / Self.width
            result.append(
                Wave(
                    turns: turns, amplitude: sqrt(2 * energy * step), pulse: sqrt(g * real),
                    phase: seed.next() * 2 * .pi))
        }
        waves = result
    }

    mutating func advance(_ dt: Float) { time += dt }

    /// Turns across the tile, amplitude and phase now, as the shader reads them.
    var packed: [V4] {
        waves.map {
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
            for wave in waves {
                let k = wave.turns * (2 * .pi / Self.width)
                let number = length(k)
                let a = dot(k, at) - wave.pulse * time - wave.phase
                let amplitude = below > 0 ? wave.amplitude * exp(-number * below) : wave.amplitude
                let s = sin(a) * amplitude
                let c = cos(a) * amplitude
                shift -= k / number * s
                result.height += c
                result.slope -= k * s
                result.flow += V3(k.x / number * c, s, k.y / number * c) * wave.pulse
            }
            if pass == 0 { at = SIMD2(x, z) - shift }
        }
        return result
    }
}
