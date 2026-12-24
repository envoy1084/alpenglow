import Foundation
import simd

/// What the controller reports at one moment, before dead zones and curves.
struct PadReading: Equatable {
    var leftStick = SIMD2<Float>.zero
    var rightStick = SIMD2<Float>.zero
    var leftTrigger: Float = 0
    var rightTrigger: Float = 0
    var buttons: Set<Trigger.Pad> = []

    /// Sticks and triggers as the player wants to feel them.
    func shaped(_ feel: Settings.Hands) -> PadReading {
        var result = self
        if feel.swapSticks { swap(&result.leftStick, &result.rightStick) }
        result.leftStick = Self.stick(result.leftStick, dead: feel.moveDead, curve: feel.moveCurve)
        result.rightStick = Self.stick(result.rightStick, dead: feel.lookDead, curve: feel.lookCurve)
        result.leftTrigger = Self.reach(leftTrigger, dead: feel.triggerDead)
        result.rightTrigger = Self.reach(rightTrigger, dead: feel.triggerDead)
        return result
    }

    private static func reach(_ value: Float, dead: Float) -> Float {
        min(1, max(0, (value - dead) / max(0.05, 1 - dead)))
    }

    /// The dead zone is round, so a slow turn of the stick does not snap to the axes.
    private static func stick(_ stick: SIMD2<Float>, dead: Float, curve: Float) -> SIMD2<Float> {
        let length = simd_length(stick)
        guard length > dead else { return .zero }
        return stick / length * pow(reach(length, dead: dead), curve)
    }

    /// How far one part is pressed, 0 to 1.
    subscript(part: Trigger.Pad) -> Float {
        switch part {
        case .leftTrigger: leftTrigger
        case .rightTrigger: rightTrigger
        case .leftStickUp: max(0, leftStick.y)
        case .leftStickDown: max(0, -leftStick.y)
        case .leftStickLeft: max(0, -leftStick.x)
        case .leftStickRight: max(0, leftStick.x)
        case .rightStickUp: max(0, rightStick.y)
        case .rightStickDown: max(0, -rightStick.y)
        case .rightStickLeft: max(0, -rightStick.x)
        case .rightStickRight: max(0, rightStick.x)
        default: buttons.contains(part) ? 1 : 0
        }
    }

    /// Parts pressed far enough to count as a button.
    var pressed: Set<Trigger.Pad> { Set(Trigger.Pad.allCases.filter { self[$0] > 0.6 }) }
}
