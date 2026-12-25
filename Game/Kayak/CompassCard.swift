import EngineCore
import Foundation
import simd

/// The card of the deck compass. It floats in oil: a turning bowl drags it along a little, then it swings back to
/// north, and it stays level while the boat leans.
struct CompassCard {
    /// Radians a second it would swing with free, how much the oil brakes that, and how much of the bowl's turn it takes.
    private static let swing: Float = 2.3
    private static let brake: Float = 0.6
    private static let dragged: Float = 0.45
    /// Radians it can lie aslant in its bowl.
    private static let play: Float = 0.09

    /// How far off north it stands, against the clock, and how fast that changes.
    private var off: Float = 0
    private var rate: Float = 0

    /// `turning` is how fast the boat turns, against the clock.
    mutating func update(_ dt: Float, turning: Float) {
        rate +=
            (-Self.swing * Self.swing * off - 2 * Self.brake * Self.swing * (rate - Self.dragged * turning)) * dt
        off += rate * dt
    }

    /// Its turn on the pin in kayak axes.
    func turn(on attitude: simd_quatf) -> simd_quatf {
        let ahead = attitude.act([0, 0, -1])
        let level = attitude.inverse.act([0, 1, 0])
        let slant = simd_quatf(
            from: [0, 1, 0], to: normalize(max(level.y, 0.2) * V3(0, 1, 0) + V3(level.x, 0, level.z)))
        let share = min(1, Self.play / max(slant.angle, 1e-4))
        return simd_slerp(simd_quatf(angle: 0, axis: [0, 1, 0]), slant, share)
            * simd_quatf(angle: atan2(ahead.x, -ahead.z) + off, axis: [0, 1, 0])
    }
}
