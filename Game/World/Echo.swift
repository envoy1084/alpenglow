import EngineCore
import Foundation
import simd

/// Waves of the wake grid as the hull feels them: thrown back by rocks, jetties, boats and banks, or left by its own
/// earlier passage. The grid lives on the GPU, so its heights come a frame or two late.
struct Echo {
    static let along = 9
    static let across = 3
    /// Metres between points, along and across the boat.
    static let spacing = SIMD2<Float>(0.55, 0.5)

    /// Heights the GPU read, and where the boat was then.
    struct Reading {
        var middle = SIMD2<Float>.zero
        var ahead = SIMD2<Float>(0, -1)
        var heights = [Float](repeating: 0, count: Echo.along * Echo.across)
    }

    /// Seconds after which a wave that keeps pace with the boat no longer counts. Those are the ones it makes itself,
    /// and its drag and trim already allow for them.
    private static let memory: Float = 2.5
    private static let highest: Float = 0.15

    private var reading = Reading()
    private var steady = [Float](repeating: 0, count: Echo.along * Echo.across)
    private var heights = [Float](repeating: 0, count: Echo.along * Echo.across)
    private var rises = [Float](repeating: 0, count: Echo.along * Echo.across)

    /// Glides to a new reading over the next `dt` seconds.
    mutating func hear(_ new: Reading, over dt: Float) {
        guard dt > 0 else { return }
        reading = new
        for i in heights.indices {
            steady[i] += (new.heights[i] - steady[i]) * (1 - exp(-dt / Self.memory))
            let goal = min(Self.highest, max(-Self.highest, new.heights[i] - steady[i]))
            rises[i] = (goal - heights[i]) / dt
        }
    }

    mutating func advance(_ dt: Float) {
        for i in heights.indices { heights[i] += rises[i] * dt }
    }

    func add(to surface: inout Swell.Surface, _ x: Float, _ z: Float) {
        let away = SIMD2(x, z) - reading.middle
        let side = SIMD2(-reading.ahead.y, reading.ahead.x)
        let u = dot(away, reading.ahead) / Self.spacing.x + Float(Self.along - 1) / 2
        let v = dot(away, side) / Self.spacing.y + Float(Self.across - 1) / 2
        guard u > -1, v > -1, u < Float(Self.along), v < Float(Self.across) else { return }
        let i = min(Self.along - 2, max(0, Int(u)))
        let j = min(Self.across - 2, max(0, Int(v)))
        let s = min(1, max(0, u - Float(i)))
        let t = min(1, max(0, v - Float(j)))
        func blend(_ values: [Float]) -> Float {
            let near = values[j * Self.along + i] * (1 - s) + values[j * Self.along + i + 1] * s
            let far = values[(j + 1) * Self.along + i] * (1 - s) + values[(j + 1) * Self.along + i + 1] * s
            return near + (far - near) * t
        }
        surface.height += blend(heights)
        surface.flow.y += blend(rises)
    }
}
