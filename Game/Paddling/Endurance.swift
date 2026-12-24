import Foundation

/// Strength in store. Hard strokes drain it, easy ones let it come back (critical power model, Monod 1965).
struct Endurance {
    /// Share of full strength that can be kept up for hours.
    private static let steady: Float = 0.62
    /// Seconds at full strength that empty the store.
    private static let store: Float = 75

    /// 1 rested, 0 spent.
    private(set) var reserve: Float = 1
    /// Share of full strength in use, smoothed, for breathing and posture.
    private(set) var effort: Float = 0
    /// Seconds of air left while the head is under water.
    private(set) var breath: Float = Endurance.fullBreath
    static let fullBreath: Float = 25

    /// What the arms can give now, 0.7 to 1.
    var strength: Float { 0.70 + 0.30 * min(1, reserve * 2.5) }

    mutating func update(_ dt: Float, power: Float, tires: Bool, underWater: Bool) {
        effort += (power - effort) * min(1, dt * 0.8)
        let drain = !tires ? -1 : (power - Self.steady) / (1 - Self.steady) / Self.store
        reserve = min(1, max(0, reserve - (drain > 0 ? drain : drain * 0.5) * dt))
        breath = underWater ? max(0, breath - dt) : min(Self.fullBreath, breath + dt * 4)
    }
}
