import Foundation

/// The voice of water: air bubbles that ring at the pitch of their size and rise as they near the surface.
/// Minnaert's pitch and the damping of van den Doel, "Physically based models for liquid sounds" (2005).
final class Bubbles {
    private static let most = 72
    private struct Ring {
        var x: Float = 0
        var y: Float = 0
        var hertz: Float = 0
        var damping: Float = 0
        var rise: Float = 0
        var delay = 0
    }

    private var rings: UnsafeMutablePointer<Ring>
    private var live = 0
    private var noise: Noise

    init(seed: UInt32) {
        noise = Noise(seed)
        rings = .allocate(capacity: Self.most)
        rings.initialize(repeating: Ring(), count: Self.most)
    }

    deinit { rings.deallocate() }

    /// `radius` in metres. `delay` in samples from the start of the next block.
    func add(radius: Float, level: Float, delay: Int = 0) {
        guard live < Self.most else { return }
        let hertz = 3.26 / radius
        guard hertz < 15000 else { return }
        // Big pockets near a hull or a blade break up before they ring out.
        let damping = (0.13 / radius + 0.0072 * pow(radius, -1.5)) * (1 + min(1.2, radius * 90))
        // Few bubbles sit close enough to the surface to chirp.
        let chirp = noise.unit() < 0.35 ? noise.between(0.05, 0.22) : 0
        rings[live] = Ring(x: 0, y: level, hertz: hertz, damping: damping, rise: chirp * damping, delay: delay)
        live += 1
    }

    /// Adds bubbles at random moments: `rate` per second around `radius` metres, larger ones rarer but louder.
    func stream(rate: Float, radius: Float, level: Float, count: Int) {
        var left = rate * Float(count) / soundRate
        while left > 0 {
            if noise.unit() < min(1, left) {
                let size = radius * exp(noise.bell() * 0.95)
                let force = min(1.6, size / radius) * pow(noise.unit(), 2.6) * 2.2
                add(radius: size, level: level * force, delay: Int(noise.unit() * Float(count)))
            }
            left -= 1
        }
    }

    func render(into output: Samples, count: Int) {
        var i = 0
        while i < live {
            var ring = rings[i]
            let start = min(ring.delay, count)
            ring.delay -= start
            if start < count {
                let decay = exp(-ring.damping / soundRate)
                let turn = 2 * Float.pi * min(ring.hertz, 18000) / soundRate
                let c = cos(turn) * decay
                let s = sin(turn) * decay
                for n in start..<count {
                    let x = ring.x * c - ring.y * s
                    ring.y = ring.x * s + ring.y * c
                    ring.x = x
                    output[n] += x
                }
                ring.hertz *= 1 + ring.rise * Float(count - start) / soundRate
            }
            if ring.delay == 0, ring.x * ring.x + ring.y * ring.y < 1e-10 {
                live -= 1
                rings[i] = rings[live]
            } else {
                rings[i] = ring
                i += 1
            }
        }
    }
}
