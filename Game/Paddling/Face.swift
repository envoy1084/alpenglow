import EngineCore
import Foundation
import simd

/// What the paddler's face does. The eyes jump to where the boat will go before the head gets there, and the lids blink.
struct Face {
    /// Turn of the eyes in the head: to the left, and up, in radians.
    private(set) var gaze = SIMD2<Float>.zero
    /// 0 open, 1 shut.
    private(set) var shut: Float = 0
    /// How open the mouth is from breathing and from speaking, whether a line is being said, how hard the blade is pulled, and how much air is blown out: 0 to 1.
    private var jaw: Float = 0
    private var words: Float = 0
    private var talk: Float = 0
    private var strain: Float = 0
    private var blow: Float = 0
    private var squint: Float = 0
    private var aim = SIMD2<Float>.zero
    private var wander = SIMD2<Float>.zero
    private var untilGlance: Float = 1
    private var untilBlink: Float = 2
    private var blink: Float = 1
    private var seed = Seed(value: 41)

    private static let blinkTime: Float = 0.20

    /// `lead` is the turn that the head has yet to make, `breath` runs from -1 to 1.
    mutating func update(
        _ dt: Float, lead: SIMD2<Float>, effort: Float, breath: Float, splashed: Bool, speech: Float
    ) {
        untilGlance -= dt
        if untilGlance < 0 {
            untilGlance = 0.6 + seed.next() * 2.6
            wander = SIMD2((seed.next() - 0.5) * 0.36, (seed.next() - 0.6) * 0.12)
        }
        let wanted = simd_clamp(
            lead * 0.9 + SIMD2(0, -0.03) + wander, SIMD2(repeating: -0.5), SIMD2(repeating: 0.5))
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
        shut = close * close

        let out = max(0, -breath)
        let ease = 1 - exp(-dt * 6)
        jaw += (effort * (0.05 + 0.12 * max(0, breath)) - jaw) * ease
        // A mouth opens fast and shuts a little slower. Between two words the lips stay ready.
        words += (speech - words) * (1 - exp(-dt * (speech > words ? 32 : 20)))
        talk += ((speech > 0.05 ? 1 : 0) - talk) * (1 - exp(-dt * (speech > 0.05 ? 9 : 1.6)))
        blow += (max(0, effort - 0.35) * out - blow) * ease
        strain += (effort * max(0, breath) * 0.55 - strain) * ease
        squint += ((splashed ? 0.9 : 0.12 + 0.30 * effort) - squint) * ease
    }

    /// How far each shape of the model is pulled, in the order of `SHAPES` in Art/Paddler/visage.py.
    var shapes: [Float] {
        let up = max(0, gaze.y) / 0.5, down = max(0, -gaze.y) / 0.5
        return [
            shut, shut, squint, up, down, min(1, jaw + 0.42 * words), 0.12 * (1 - strain) + 0.14 * talk, 0.5 * up,
            0.35 * strain + 0.3 * squint, strain,
            blow,
        ]
    }
}
