import EngineCore
import Foundation
import simd

/// One stroke on the right side as a path of the working blade. The left side mirrors it.
/// Shapes follow research/scratchpad/strokes.md: plant by the feet, bury before power,
/// drift out along the bow wave, slice out at the hip.
struct StrokePath {
    struct Key {
        /// Share of the stroke at which the blade is here.
        var at: Float
        var blade: V3
        var up: V3
        var face: V3
        /// Trunk turn towards the working side, in degrees. Negative reaches forward.
        var trunk: Float
    }

    let keys: [Key]
    /// Part of the stroke with the blade in the water.
    let wet: ClosedRange<Float>
    /// Seconds for the whole stroke at an easy pace.
    let seconds: Float

    func pose(_ phase: Float) -> (paddle: PaddlePose, trunk: Float) {
        let t = min(1, max(0, phase))
        var i = 0
        while i < keys.count - 2, keys[i + 1].at < t { i += 1 }
        let a = keys[max(0, i - 1)]
        let b = keys[i]
        let c = keys[i + 1]
        let d = keys[min(keys.count - 1, i + 2)]
        let s = (t - b.at) / max(1e-4, c.at - b.at)
        // Catmull-Rom with tangents scaled to uneven spacing, so the blade never jerks at a key.
        func curve(_ value: (Key) -> V3) -> V3 {
            let span = c.at - b.at
            let m0 = (value(c) - value(a)) / max(1e-4, c.at - a.at) * span
            let m1 = (value(d) - value(b)) / max(1e-4, d.at - b.at) * span
            let s2 = s * s
            let s3 = s2 * s
            let left = value(b) * (2 * s3 - 3 * s2 + 1) + m0 * (s3 - 2 * s2 + s)
            return left + value(c) * (3 * s2 - 2 * s3) + m1 * (s3 - s2)
        }
        let trunk = curve { V3($0.trunk, 0, 0) }.x
        return (
            PaddlePose(blade: curve { $0.blade }, up: curve { $0.up }, face: curve { $0.face }, side: .right),
            trunk
        )
    }

    /// The same way run backwards.
    var reversed: StrokePath {
        StrokePath(
            keys: keys.reversed().map { key in
                var copy = key
                copy.at = 1 - key.at
                return copy
            }, wet: (1 - wet.upperBound)...(1 - wet.lowerBound), seconds: seconds)
    }

    static let forward = StrokePath(
        keys: [
            // Where the other side's stroke leaves this blade.
            Key(at: 0, blade: [0.84, 0.44, -0.37], up: [-0.95, 0.11, 0.21], face: [0, 0, 1], trunk: -34),
            Key(at: 0.11, blade: [0.58, 0.42, -0.80], up: [-0.62, 0.45, 0.58], face: [0, 0, 1], trunk: -38),
            Key(at: 0.185, blade: [0.42, 0.22, -0.97], up: [-0.42, 0.64, 0.62], face: [0, -0.1, 1], trunk: -39),
            // The blade already travels aft at the boat's own speed when it touches, so it spears in cleanly.
            Key(at: 0.24, blade: [0.37, 0.00, -0.88], up: [-0.38, 0.75, 0.53], face: [0, 0, 1], trunk: -35),
            Key(at: 0.31, blade: [0.375, -0.20, -0.70], up: [-0.40, 0.84, 0.35], face: [0, 0, 1], trunk: -26),
            Key(at: 0.47, blade: [0.45, -0.24, -0.27], up: [-0.46, 0.88, -0.02], face: [0, 0, 1], trunk: 0),
            Key(
                at: 0.61, blade: [0.54, -0.18, 0.08], up: [-0.54, 0.74, -0.38], face: [-0.05, 0.1, 1], trunk: 24),
            // Beside the hip the blade leaves edge first: its face holds no water on the way up and out.
            Key(
                at: 0.70, blade: [0.66, 0.07, 0.23], up: [-0.70, 0.52, -0.46], face: [-0.38, 0.32, 0.88], trunk: 31
            ),
            Key(at: 0.82, blade: [0.80, 0.42, 0.18], up: [-0.88, 0.18, -0.36], face: [-0.1, 0.2, 1], trunk: 34),
            Key(at: 1, blade: [0.86, 0.64, 0.00], up: [-0.95, -0.11, -0.21], face: [0, 0, 1], trunk: 34),
        ], wet: 0.235...0.68, seconds: 1.05)

    static let sweep = StrokePath(
        keys: [
            Key(at: 0, blade: [0.50, 0.24, -1.00], up: [-0.44, 0.40, 0.80], face: [0.7, 0, 0.6], trunk: -42),
            Key(
                at: 0.10, blade: [0.42, -0.02, -1.04], up: [-0.36, 0.38, 0.84], face: [0.8, 0, 0.5], trunk: -44),
            Key(
                at: 0.26, blade: [0.84, -0.13, -0.74], up: [-0.72, 0.36, 0.52], face: [0.5, 0, 0.8], trunk: -24),
            Key(at: 0.42, blade: [1.10, -0.13, -0.16], up: [-0.93, 0.36, 0.02], face: [0, 0, 1], trunk: 4),
            Key(
                at: 0.60, blade: [0.94, -0.12, 0.48], up: [-0.76, 0.36, -0.52], face: [-0.5, 0, 0.8], trunk: 38),
            Key(
                at: 0.72, blade: [0.60, -0.08, 0.80], up: [-0.44, 0.38, -0.80], face: [-0.8, 0, 0.5], trunk: 54),
            Key(
                at: 0.82, blade: [0.68, 0.22, 0.74], up: [-0.56, 0.30, -0.76], face: [-0.4, 0.2, 0.8], trunk: 50),
            Key(at: 1, blade: [0.90, 0.40, 0.16], up: [-0.93, 0.04, -0.20], face: [0, 0, 1], trunk: 26),
        ], wet: 0.10...0.74, seconds: 1.7)

    static let draw = StrokePath(
        keys: [
            Key(at: 0, blade: [1.00, 0.16, -0.03], up: [-0.42, 0.90, 0.00], face: [-1, -0.2, 0], trunk: 38),
            Key(at: 0.14, blade: [1.00, -0.18, -0.03], up: [-0.36, 0.93, 0.00], face: [-1, -0.2, 0], trunk: 40),
            Key(at: 0.40, blade: [0.68, -0.27, -0.03], up: [-0.14, 0.99, 0.00], face: [-1, 0, 0], trunk: 40),
            Key(at: 0.56, blade: [0.48, -0.26, -0.01], up: [-0.02, 1.00, 0.00], face: [-1, 0, 0.1], trunk: 38),
            // Turn the blade a quarter and slice it back out under water.
            Key(at: 0.66, blade: [0.50, -0.25, 0.01], up: [-0.04, 1.00, 0.00], face: [-0.1, 0, 1], trunk: 38),
            Key(at: 0.90, blade: [0.94, -0.18, -0.03], up: [-0.34, 0.94, 0.00], face: [-0.1, 0, 1], trunk: 40),
            // Ends where the pull starts, so a held draw goes round and round.
            Key(at: 1, blade: [1.00, -0.18, -0.03], up: [-0.36, 0.93, 0.00], face: [-1, -0.2, 0], trunk: 40),
        ], wet: 0.05...1, seconds: 1.5)
    static let drawRepeat: Float = 0.14

    static let reverse = forward.reversed

    /// Short jab beside the hip on the back face. Alternated, it stops the boat within a few strokes.
    static let stop = StrokePath(
        keys: [
            Key(at: 0, blade: [0.62, 0.26, 0.36], up: [-0.66, 0.60, -0.45], face: [0, 0, 1], trunk: 26),
            Key(at: 0.14, blade: [0.52, 0.02, 0.36], up: [-0.52, 0.76, -0.40], face: [0, 0, 1], trunk: 28),
            Key(at: 0.28, blade: [0.50, -0.20, 0.24], up: [-0.50, 0.84, -0.20], face: [0, 0, 1], trunk: 22),
            Key(at: 0.60, blade: [0.50, -0.20, -0.16], up: [-0.50, 0.86, 0.12], face: [0, 0, 1], trunk: 4),
            Key(at: 0.76, blade: [0.60, 0.06, -0.24], up: [-0.64, 0.66, 0.20], face: [0, 0, 1], trunk: -4),
            Key(at: 1, blade: [0.84, 0.46, 0.00], up: [-0.93, -0.10, -0.10], face: [0, 0, 1], trunk: -14),
        ], wet: 0.14...0.74, seconds: 0.9)
    static let reverseSweep = sweep.reversed
}
