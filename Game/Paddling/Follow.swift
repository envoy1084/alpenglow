/// A value that follows its target as a critically damped spring, so speed never jumps.
struct Follow {
    private(set) var value: Float
    private(set) var rate: Float = 0

    init(_ value: Float) { self.value = value }

    /// For an angle: whole turns between here and there do not count.
    mutating func unwind(towards target: Float) {
        value += 2 * .pi * ((target - value) / (2 * .pi)).rounded()
    }

    /// `moving` is the target's own rate, if known, so a fast target is not trailed.
    mutating func pull(to target: Float, moving: Float = 0, speed: Float, _ dt: Float) {
        rate += (speed * speed * (target - value) + 2 * speed * (moving - rate)) * dt
        value += rate * dt
    }
}
