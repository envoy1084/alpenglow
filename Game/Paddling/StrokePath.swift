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

        fileprivate var values: SIMD16<Float> {
            SIMD16(
                lowHalf: SIMD8(blade.x, blade.y, blade.z, up.x, up.y, up.z, face.x, face.y),
                highHalf: SIMD8(face.z, trunk, 0, 0, 0, 0, 0, 0))
        }
    }

    let keys: [Key]
    /// How fast every value changes at each key, per stroke.
    private let rates: [SIMD16<Float>]
    /// Part of the stroke with the blade in the water.
    let wet: ClosedRange<Float>
    /// Seconds for the whole stroke at an easy pace.
    let seconds: Float
    /// Where a held stroke goes on from once it is through, its blade still under water.
    let again: Float?

    init(keys: [Key], wet: ClosedRange<Float>, seconds: Float, again: Float? = nil) {
        self.again = again
        self.keys = keys
        self.wet = wet
        self.seconds = seconds
        rates = Self.smooth(keys)
    }

    /// Slopes of the cubic spline whose acceleration never jumps, since arms and paddle have mass.
    /// It starts and ends as the straight line to the next key does. Solved with the Thomas algorithm.
    private static func smooth(_ keys: [Key]) -> [SIMD16<Float>] {
        let last = keys.count - 1
        let values = keys.map(\.values)
        func slope(_ i: Int) -> SIMD16<Float> { (values[i + 1] - values[i]) / (keys[i + 1].at - keys[i].at) }
        var upper = [Float](repeating: 0, count: last + 1)
        var rates = [SIMD16<Float>](repeating: .zero, count: last + 1)
        rates[0] = slope(0)
        rates[last] = slope(last - 1)
        for i in 1..<last {
            let before = 1 / (keys[i].at - keys[i - 1].at)
            let after = 1 / (keys[i + 1].at - keys[i].at)
            let scale = 1 / (2 * (before + after) - before * upper[i - 1])
            upper[i] = after * scale
            rates[i] = (3 * (slope(i - 1) * before + slope(i) * after) - before * rates[i - 1]) * scale
        }
        for i in stride(from: last - 1, to: 0, by: -1) { rates[i] -= upper[i] * rates[i + 1] }
        return rates
    }

    func pose(_ phase: Float) -> (paddle: PaddlePose, trunk: Float) {
        let t = min(1, max(0, phase))
        var i = 0
        while i < keys.count - 2, keys[i + 1].at < t { i += 1 }
        let span = keys[i + 1].at - keys[i].at
        let s = (t - keys[i].at) / span
        let s2 = s * s
        let s3 = s2 * s
        let left = keys[i].values * (2 * s3 - 3 * s2 + 1) + rates[i] * span * (s3 - 2 * s2 + s)
        let v = left + keys[i + 1].values * (3 * s2 - 2 * s3) + rates[i + 1] * span * (s3 - s2)
        return (
            PaddlePose(
                blade: [v[0], v[1], v[2]], up: [v[3], v[4], v[5]], face: [v[6], v[7], v[8]], side: .right),
            v[9]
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

    /// Low angle: the shaft at about 38 degrees, the top hand no higher than the shoulder and on its own side of the
    /// boat, so that the lake stays in sight from the seat. The blade runs well out from the hull.
    /// The top arm ends its push nearly straight, as film of paddlers shows (elbow 30 degrees from straight).
    static let touring = StrokePath(
        keys: [
            // Where the other side's stroke leaves this blade.
            Key(at: 0, blade: [0.76, 0.44, -0.90], up: [-0.875, 0.08, 0.48], face: [0, 0, 1], trunk: -28),
            Key(at: 0.11, blade: [0.78, 0.32, -0.91], up: [-0.83, 0.24, 0.49], face: [0, 0, 1], trunk: -32),
            Key(
                at: 0.185, blade: [0.76, 0.13, -0.89], up: [-0.785, 0.41, 0.445], face: [0, -0.1, 1], trunk: -31),
            // The blade already travels aft at the boat's own speed when it touches, so it spears in cleanly.
            Key(at: 0.24, blade: [0.76, -0.01, -0.79], up: [-0.75, 0.53, 0.39], face: [0, 0, 1], trunk: -30),
            Key(at: 0.31, blade: [0.77, -0.12, -0.63], up: [-0.75, 0.61, 0.23], face: [0, 0, 1], trunk: -23),
            Key(at: 0.47, blade: [0.84, -0.15, -0.20], up: [-0.76, 0.61, -0.22], face: [0, 0, 1], trunk: 0),
            Key(
                at: 0.61, blade: [0.85, -0.04, 0.10], up: [-0.675, 0.50, -0.54], face: [-0.05, 0.1, 1], trunk: 20),
            // Beside the hip the blade leaves edge first: its face holds no water on the way up and out.
            Key(
                at: 0.7, blade: [0.86, 0.10, 0.19], up: [-0.68, 0.35, -0.64], face: [-0.38, 0.32, 0.88], trunk: 26),
            Key(at: 0.82, blade: [0.86, 0.32, 0.10], up: [-0.78, 0.16, -0.60], face: [-0.1, 0.2, 1], trunk: 28),
            Key(at: 1, blade: [0.80, 0.60, -0.03], up: [-0.875, -0.08, -0.48], face: [0, 0, 1], trunk: 28),
        ], wet: 0.235...0.68, seconds: 1.05)

    /// High angle: the shaft at about 60 degrees, the top hand at the eyes, the blade close and drifting out.
    static let racing = StrokePath(
        keys: [
            // Where the other side's stroke leaves this blade.
            Key(at: 0, blade: [0.69, 0.53, -0.96], up: [-0.82, 0.12, 0.56], face: [0, 0, 1], trunk: -32),
            Key(at: 0.11, blade: [0.68, 0.36, -0.99], up: [-0.75, 0.30, 0.59], face: [0, 0, 1], trunk: -36),
            Key(at: 0.185, blade: [0.64, 0.14, -0.95], up: [-0.66, 0.50, 0.56], face: [0, -0.1, 1], trunk: -36),
            // The blade already travels aft at the boat's own speed when it touches, so it spears in cleanly.
            Key(at: 0.24, blade: [0.60, -0.02, -0.88], up: [-0.59, 0.64, 0.49], face: [0, 0, 1], trunk: -34),
            Key(at: 0.31, blade: [0.59, -0.17, -0.71], up: [-0.56, 0.76, 0.32], face: [0, 0, 1], trunk: -26),
            Key(at: 0.47, blade: [0.68, -0.22, -0.25], up: [-0.58, 0.79, -0.17], face: [0, 0, 1], trunk: 0),
            Key(
                at: 0.61, blade: [0.73, -0.09, 0.10], up: [-0.54, 0.64, -0.54], face: [-0.05, 0.1, 1], trunk: 22),
            // Beside the hip the blade leaves edge first: its face holds no water on the way up and out.
            Key(
                at: 0.7, blade: [0.79, 0.10, 0.20], up: [-0.61, 0.44, -0.67], face: [-0.38, 0.32, 0.88], trunk: 28),
            Key(at: 0.82, blade: [0.84, 0.39, 0.10], up: [-0.76, 0.20, -0.62], face: [-0.1, 0.2, 1], trunk: 31),
            Key(at: 1, blade: [0.77, 0.75, 0.03], up: [-0.82, -0.12, -0.56], face: [0, 0, 1], trunk: 32),
        ], wet: 0.235...0.68, seconds: 1.05)

    /// Shaft low, blade out wide, from bow to stern.
    static let sweep = StrokePath(
        keys: [
            Key(at: 0, blade: [0.62, 0.27, -0.85], up: [-0.78, 0.40, 0.48], face: [0.7, 0, 0.6], trunk: -38),
            Key(at: 0.10, blade: [0.52, 0.03, -0.85], up: [-0.54, 0.69, 0.48], face: [0.8, 0, 0.5], trunk: -38),
            Key(
                at: 0.26, blade: [0.76, -0.07, -0.64], up: [-0.76, 0.61, 0.22], face: [0.5, 0, 0.8], trunk: -20),
            Key(at: 0.42, blade: [1.00, -0.08, -0.17], up: [-0.84, 0.52, -0.18], face: [0, 0, 1], trunk: 8),
            Key(
                at: 0.60, blade: [0.93, -0.09, 0.43], up: [-0.60, 0.49, -0.64], face: [-0.5, 0, 0.8], trunk: 39),
            Key(
                at: 0.72, blade: [0.68, -0.05, 0.75], up: [-0.34, 0.47, -0.81], face: [-0.8, 0, 0.5], trunk: 53),
            Key(
                at: 0.82, blade: [0.74, 0.20, 0.72], up: [-0.49, 0.27, -0.83], face: [-0.4, 0.2, 0.8], trunk: 48),
            Key(at: 1, blade: [0.92, 0.46, 0.14], up: [-0.91, 0.04, -0.41], face: [0, 0, 1], trunk: 28),
        ], wet: 0.10...0.74, seconds: 1.7)

    static let draw = StrokePath(
        keys: [
            Key(at: 0, blade: [1.06, 0.12, -0.03], up: [-0.78, 0.60, -0.18], face: [-1, -0.2, 0], trunk: 38),
            Key(
                at: 0.14, blade: [1.00, -0.15, -0.01], up: [-0.65, 0.72, -0.23], face: [-1, -0.2, 0], trunk: 33),
            Key(at: 0.40, blade: [0.71, -0.30, -0.03], up: [-0.43, 0.89, -0.15], face: [-1, 0, 0], trunk: 41),
            Key(at: 0.56, blade: [0.54, -0.31, -0.01], up: [-0.28, 0.94, -0.17], face: [-1, 0, 0.1], trunk: 38),
            // Turn the blade a quarter and slice it back out under water.
            Key(at: 0.66, blade: [0.56, -0.31, 0.01], up: [-0.32, 0.93, -0.17], face: [-0.1, 0, 1], trunk: 38),
            Key(at: 0.90, blade: [0.96, -0.17, -0.01], up: [-0.65, 0.72, -0.24], face: [-0.1, 0, 1], trunk: 33),
            // Ends where the pull starts, so a held draw goes round and round.
            Key(at: 1, blade: [1.00, -0.15, -0.01], up: [-0.65, 0.72, -0.23], face: [-1, -0.2, 0], trunk: 33),
        ], wet: 0.05...1, seconds: 1.5, again: 0.14)

    static let reverse = touring.reversed

    /// Short jab beside the hip on the back face. Alternated, it stops the boat within a few strokes.
    static let stop = StrokePath(
        keys: [
            Key(at: 0, blade: [0.86, 0.30, 0.33], up: [-0.71, 0.16, -0.68], face: [0, 0, 1], trunk: 37),
            Key(at: 0.14, blade: [0.81, 0.04, 0.36], up: [-0.66, 0.43, -0.61], face: [0, 0, 1], trunk: 33),
            Key(at: 0.28, blade: [0.80, -0.18, 0.24], up: [-0.57, 0.69, -0.46], face: [0, 0, 1], trunk: 29),
            Key(at: 0.60, blade: [0.79, -0.19, -0.14], up: [-0.68, 0.72, -0.16], face: [0, 0, 1], trunk: 12),
            Key(at: 0.76, blade: [0.83, 0.08, -0.24], up: [-0.88, 0.47, -0.08], face: [0, 0, 1], trunk: 2),
            Key(at: 1, blade: [0.89, 0.46, -0.21], up: [-0.99, -0.01, -0.16], face: [0, 0, 1], trunk: -6),
        ], wet: 0.14...0.74, seconds: 0.9)
    static let reverseSweep = sweep.reversed
}
