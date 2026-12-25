import EngineCore
import simd

/// The left deck line beside the fore hatch is tied a finger too long. It bows out to the edge and swings as
/// the boat rolls. `slack` in Shaders/Models/Models.metal bends the line by it.
struct SlackCord {
    /// Metres it lies out and down at rest. The deck is under it, so it bows aside.
    private static let rest = SIMD2<Float>(0.015, -0.002)
    /// Radians a second it swings with, and how fast the deck it rubs on stops it.
    private static let swing: Float = 17
    private static let rub: Float = 0.22
    /// Metres it can go either way.
    private static let play: Float = 0.005

    private var off = SIMD2<Float>.zero
    private var rate = SIMD2<Float>.zero

    /// Metres the middle of the line lies out to the side and down.
    var hang: SIMD2<Float> { Self.rest + off }

    /// `heel` is how far the boat leans to its right, and `spin` how fast it rolls and pitches.
    mutating func update(_ dt: Float, heel: Float, spin: V3) {
        // Its weight pulls it down the slope of the deck, and the moving deck drags it along.
        let pull = SIMD2(-0.016 * sin(heel) - 0.010 * spin.z, -0.004 * abs(spin.x))
        rate += (Self.swing * Self.swing * (pull - off) - 2 * Self.rub * Self.swing * rate) * dt
        off = simd_clamp(off + rate * dt, SIMD2(repeating: -Self.play), SIMD2(repeating: Self.play))
    }
}
