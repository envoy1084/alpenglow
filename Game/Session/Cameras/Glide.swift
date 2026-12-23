import Foundation
import simd

/// A value with weight that is drawn to a goal and settles there without overshoot, at any frame rate.
struct Glide<Value: SIMD> where Value.Scalar == Float {
    private(set) var value: Value
    private(set) var rate = Value.zero

    init(_ value: Value) { self.value = value }

    /// `speed` in radians a second: about 4.7 divided by the seconds it takes to arrive.
    mutating func pull(to goal: Value, speed: Value, _ dt: Float) {
        let x = speed * dt
        // Close to exp(-x), and works on every kind of vector.
        let curve: Value = x * x * 0.48 + x * x * x * 0.235
        let rest: Value = 1 / (1 + x + curve)
        let away = value - goal
        let pushed: Value = (rate + speed * away) * dt
        value = goal + (away + pushed) * rest
        rate = (rate - speed * pushed) * rest
    }

    mutating func pull(to goal: Value, speed: Float, _ dt: Float) {
        pull(to: goal, speed: Value(repeating: speed), dt)
    }

    mutating func push(_ change: Value) { rate += change }
    /// Moves value and goal together, as when an angle passes north.
    mutating func shift(_ change: Value) { value += change }
}
