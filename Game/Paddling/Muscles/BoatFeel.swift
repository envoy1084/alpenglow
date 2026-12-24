import EngineCore
import simd

/// How the boat throws the paddler about: gravity and the hull's own movement, in kayak axes.
struct BoatFeel {
    private(set) var pull = V3(0, -9.81, 0)
    private(set) var spin = V3.zero
    private(set) var spinRate = V3.zero
    private var velocity: V3?
    private var rate = V3.zero

    /// A knock is felt through seat and thighs, not as a hammer blow.
    private static let most: Float = 14

    mutating func update(_ dt: Float, _ kayak: Kayak) {
        guard dt > 0 else { return }
        let now = kayak.pointVelocity([0, 0.2, 0.15])
        let gained = simd_clamp(
            (now - (velocity ?? now)) / dt, V3(repeating: -Self.most), V3(repeating: Self.most))
        velocity = now
        let share = min(1, dt * 18)
        pull += (kayak.attitude.inverse.act([0, -9.81, 0] - gained) - pull) * share
        let turned = simd_clamp((kayak.spin - spin) / dt, V3(repeating: -Self.most), V3(repeating: Self.most))
        spin = kayak.spin
        rate += (turned - rate) * share
        spinRate = rate
    }
}
