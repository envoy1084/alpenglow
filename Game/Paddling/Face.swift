import EngineCore
import Foundation
import simd

/// Eyes, lids and mouth. The eyes jump to where the boat will go before the head gets there, and the lids blink.
struct Face {
    /// Turn of the eyes in the head: to the left, and up, in radians.
    private(set) var gaze = SIMD2<Float>.zero
    /// 0 open, 1 shut.
    private(set) var shut: Float = 0
    /// How far the jaw hangs, in radians.
    private(set) var jaw: Float = 0
    private var aim = SIMD2<Float>.zero
    private var wander = SIMD2<Float>.zero
    private var untilGlance: Float = 1
    private var untilBlink: Float = 2
    private var blink: Float = 1
    private var seed = Seed(value: 41)

    private static let blinkTime: Float = 0.20

    /// `lead` is the turn that the head has yet to make, `breath` runs from -1 to 1.
    mutating func update(_ dt: Float, lead: Float, pitch: Float, effort: Float, breath: Float, splashed: Bool) {
        untilGlance -= dt
        if untilGlance < 0 {
            untilGlance = 0.6 + seed.next() * 2.6
            wander = SIMD2((seed.next() - 0.5) * 0.36, (seed.next() - 0.6) * 0.12)
        }
        let wanted = simd_clamp(
            SIMD2(lead * 0.9, pitch) + wander, SIMD2(repeating: -0.5), SIMD2(repeating: 0.5))
        // Eyes hold still, then jump.
        if simd_distance(wanted, aim) > 0.07 {
            if simd_distance(wanted, aim) > 0.35 { untilBlink = min(untilBlink, 0.05) }
            aim = wanted
        }
        gaze += (aim - gaze) * (1 - exp(-dt * 45))

        untilBlink -= dt
        if untilBlink < 0 || (splashed && untilBlink > 0.4) {
            blink = 0
            untilBlink = splashed ? 0.35 : 1.6 + seed.next() * 4.2
        }
        blink = min(1, blink + dt / Self.blinkTime)
        let close = sin(.pi * pow(blink, 0.7))
        // A little of the lid follows the eye down, and hard work or wind narrows it.
        shut = max(close * close, min(0.5, max(0, -gaze.y * 0.9)))

        let open = effort * (0.014 + 0.012 * breath)
        jaw += (max(0, open) - jaw) * (1 - exp(-dt * 6))
    }
}
