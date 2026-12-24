import Foundation

/// Brings quiet and loud closer together, for small speakers and for nights. Slow enough to leave each splash its shape.
struct RangePress {
    /// Calm paddling, as the mixer trims it.
    private static let usual: Float = 0.05
    private var level: Float = RangePress.usual
    private var gain: Float = 1

    /// `amount` 0 changes nothing, 1 makes everything equally loud.
    mutating func render(_ left: Samples, _ right: Samples, count: Int, amount: Float) {
        guard amount > 0 || abs(gain - 1) > 0.001 else { return }
        var energy: Float = 0
        for n in 0..<count { energy += left[n] * left[n] + right[n] * right[n] }
        let now = sqrt(energy / Float(2 * count))
        let time = Float(count) / soundRate
        level += (now - level) * (1 - exp(-time / (now > level ? 0.04 : 0.6)))
        let wanted = min(5, max(0.15, pow(max(level, 0.002) / Self.usual, -amount)))
        let step = (wanted - gain) * (1 - exp(-time / 0.05)) / Float(count)
        for n in 0..<count {
            gain += step
            left[n] *= gain
            right[n] *= gain
        }
    }
}
