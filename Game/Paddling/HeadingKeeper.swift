import EngineCore
import Foundation
import simd

/// Keeps the bow where the player pointed it, as a paddler does without thinking.
///
/// Any wish to turn, lean or trail a rudder takes the boat back at once. When the last turning stroke is
/// through, the course the boat swings to becomes the one to keep.
struct HeadingKeeper {
    /// Seconds over which the help comes in, so that no hand is felt.
    private static let onset: Float = 0.6
    private static let least: Float = 0.02

    /// Radians a second the course bends towards the way, the seconds it waits after a turn, and how far off the bow
    /// the way may lie.
    private static let bend = (rate: Float(2 * Float.pi / 180), wait: Float(3), most: Float(35 * Float.pi / 180))

    private var target: Float?
    private var free: Float = 0
    /// Where the bow pointed a step ago. A jump means that the boat was put somewhere else.
    private var last: Float?

    /// `level` is the usual limit of the help in newton metres. `sweeps` lets the paddler correct with wider strokes as well.
    /// `way` is a compass bearing the course may bend to while the player paddles ahead.
    mutating func update(
        _ dt: Float, _ kayak: Kayak, level: Float, sweeps: Bool, way: Float? = nil, _ controls: inout Controls
    ) {
        guard level > 0, !kayak.needsExit, !Self.isSteered(controls), !Self.isTurning(kayak.paddler, controls)
        else {
            target = nil
            free = 0
            return
        }
        free += dt
        let heading = atan2(kayak.forward.x, -kayak.forward.z)
        if let last, abs(angleDelta(heading - last)) > 0.3 { (target, free) = (nil, 0) }
        last = heading
        let rate = -kayak.spin.y
        // The swing the player asked for goes on for a moment. Then the bow stays.
        var target = self.target ?? heading + rate * 0.3
        if let way, controls.drive > 0, free > Self.bend.wait, abs(angleDelta(way - heading)) < Self.bend.most {
            let most = Self.bend.rate * dt
            target += min(most, max(-most, angleDelta(way - target)))
        }
        self.target = target
        let share = min(1, free / Self.onset)
        let off = angleDelta(target - heading)
        // A sea that turns the boat all the same meets more than twice the help.
        let most = level * (1 + 1.5 * simd_smoothstep(0.14, 0.4, abs(off)))
        controls.helm = min(most, max(-most, 140 * off - 90 * rate)) * share
        if sweeps, controls.drive != 0 { controls.turn = min(0.8, max(-0.8, 2.2 * off - 0.9 * rate)) * share }
    }

    private static func isSteered(_ controls: Controls) -> Bool {
        // A brace against a wave leans the boat too, but it does not mean to turn it.
        abs(controls.turn) > least || abs(controls.edge) > least && !controls.brace || controls.rudder
            || controls.roll
    }

    /// A tap is a whole stroke, and it goes on after the finger is off the key.
    private static func isTurning(_ paddler: Paddler, _ controls: Controls) -> Bool {
        guard controls.drive == 0, paddler.stroke.turns else { return false }
        return (paddler.pulled ?? 1) < 1
    }
}

extension Paddler.Stroke {
    /// Made to turn the boat.
    fileprivate var turns: Bool {
        switch self {
        case .sweep, .reverseSweep, .bowSweep, .sternSweep, .reverseBowSweep, .reverseSternSweep: true
        default: false
        }
    }
}
