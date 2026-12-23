import Foundation

/// Holds the output under a ceiling. It sees peaks 3 ms early, so it never clicks.
final class Limiter {
    private static let ahead = 144
    /// -2 dB leaves room for the peaks between samples.
    private let ceiling: Float = 0.794
    private let left = samples(Limiter.ahead)
    private let right = samples(Limiter.ahead)
    private var head = 0
    private var gain: Float = 1
    private var hold = 0
    private var target: Float = 1

    deinit {
        left.deallocate()
        right.deallocate()
    }

    func render(_ l: Samples, _ r: Samples, count: Int) {
        let attack = 1 - exp(-5 / Float(Self.ahead))
        for n in 0..<count {
            let peak = max(abs(l[n]), abs(r[n]))
            let need = peak > ceiling ? ceiling / peak : 1
            if need < target {
                target = need
                hold = Self.ahead * 2
            } else if hold > 0 {
                hold -= 1
            } else {
                target += (1 - target) * 0.00012
            }
            gain += (target - gain) * (target < gain ? attack : 0.002)
            let a = left[head]
            let b = right[head]
            left[head] = l[n]
            right[head] = r[n]
            head = (head + 1) % Self.ahead
            l[n] = min(ceiling, max(-ceiling, a * gain))
            r[n] = min(ceiling, max(-ceiling, b * gain))
        }
    }
}
