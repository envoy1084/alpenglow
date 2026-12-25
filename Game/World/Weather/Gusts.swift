import Foundation
import simd

/// Gusts that drift over lake and wood. `gustOver` in Shaders/Frame/Frame.h draws the same field.
enum Gusts {
    private static let valley = SIMD2<Float>(0.848, -0.530)

    /// 0 in a lull, 1 in the middle of a gust. `path` is how far the wind has carried the field.
    static func strength(at place: SIMD2<Float>, path: SIMD2<Float>) -> Float {
        let q = place - path
        let along = SIMD2(dot(q, valley), dot(q, SIMD2(-valley.y, valley.x)))
        let broad = noise(along * SIMD2(0.0042, 0.011) + 11)
        let fine = noise(along * SIMD2(0.031, 0.071))
        return simd_smoothstep(0.22, 0.74, broad * 0.62 + fine * 0.38)
    }

    private static func hash(_ p: SIMD2<Float>) -> Float {
        var q = simd_fract(SIMD3(p.x, p.y, p.x) * 0.1031)
        q += dot(q, SIMD3(q.y, q.z, q.x) + 33.33)
        return simd_fract((q.x + q.y) * q.z)
    }

    private static func noise(_ p: SIMD2<Float>) -> Float {
        let i = floor(p)
        var t = p - i
        t = t * t * (3 - 2 * t)
        let near = simd_mix(hash(i), hash(i + SIMD2(1, 0)), t.x)
        let far = simd_mix(hash(i + SIMD2(0, 1)), hash(i + 1), t.x)
        return simd_mix(near, far, t.y)
    }
}
