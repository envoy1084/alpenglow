import EngineCore
import Foundation
import simd

/// The small movements of a camera held by a person, as turns in radians.
struct Handheld {
    private var clock: Float = 0

    mutating func sway(_ dt: Float, amount: Float) -> SIMD3<Float> {
        clock += dt
        func drift(_ a: Float, _ b: Float, _ c: Float) -> Float {
            sin(clock * a) * 0.55 + sin(clock * b + 1.3) * 0.3 + sin(clock * c + 4.1) * 0.15
        }
        return SIMD3(drift(0.61, 1.37, 3.9), drift(0.73, 1.71, 4.6), drift(0.39, 0.97, 2.3)) * amount
    }

    static func apply(_ sway: SIMD3<Float>, to eye: inout Eye) {
        let right = normalize(cross(eye.forward, eye.up))
        let up = cross(right, eye.forward)
        eye.forward = normalize(eye.forward + right * sway.x + up * sway.y)
        eye.up = normalize(eye.up + right * sway.z)
    }
}

/// How a head or a camera on a mount is thrown by bumps: it carries on for a moment when the boat stops.
struct Jolt {
    /// Changes of speed below this many metres per second squared are paddling, not bumps.
    private static let calm: Float = 2.2
    private static let most: Float = 0.05

    private var motion = Glide(V3.zero)
    private var before: V3?

    /// Metres, in world axes.
    mutating func update(_ dt: Float, velocity: V3) -> V3 {
        guard dt > 0 else { return motion.value }
        let change = velocity - (before ?? velocity)
        before = velocity
        let hard = length(change) / dt
        if hard > Self.calm { motion.push(change * (Self.calm / hard - 1) * 0.55) }
        motion.pull(to: .zero, speed: 9, dt)
        let far = length(motion.value)
        return far > Self.most ? motion.value / far * Self.most : motion.value
    }
}
