import EngineCore
import Foundation
import simd

/// The paddler's plan for a sweep roll (screw roll): tuck, sweep the blade out along the surface with its
/// leading edge up, flick the hips, slide over the rear deck, sit up. It only moves arms and trunk. Whether the
/// boat comes up is decided by the water. Sequence: "boat first, head last", Alexander 1995 for time and torque.
struct RollMotion {
    enum Stage: String { case tipping, setup, sweep, finish, done, failed }

    /// A screw roll sweeps out and flicks at once and ends over the rear deck. A C to C sets the blade square out
    /// first, then flicks from one bend of the trunk to the other and stays upright.
    enum Style: String, Codable, CaseIterable { case sweep, cToC }

    private(set) var stage: Stage
    let style: Style
    /// The side the paddler comes up on.
    let side: Side
    private(set) var clock: Float = 0
    /// Bow, 0, to square out, 1, and beyond.
    private(set) var sweep: Float = 0
    private var flick: Float = 0
    /// How far the blade has been pulled down, 0 to 1.
    private var pressed: Float = 0
    private var flicking = false
    private var pulled = false
    private var reaching = false

    static let setupTime: Float = 1.0
    private static let sweepTime: Float = 1.15
    /// Hands ride this far from the middle of the shaft, away from the working blade.
    private static let extended: Float = 0.12

    init(side: Side, capsized: Bool, style: Style = .sweep) {
        self.side = side
        self.style = style
        stage = capsized ? .setup : .tipping
    }

    /// Heel seen from the side the roll finishes on: 180 upside down, 90 with that edge down, 0 upright.
    func turned(_ heel: Float) -> Float {
        var a = heel * side.sign
        if a < -.pi / 2 { a += 2 * .pi }
        return a
    }

    /// `assist` 1 times the hips and sets the blade for the player. At 0 the player flicks with the edge control.
    mutating func update(_ dt: Float, controls: Controls, senses: Paddler.Senses, strength: Float) {
        clock += dt
        let turned = turned(senses.heel)
        func enter(_ next: Stage) {
            stage = next
            clock = 0
        }
        switch stage {
        case .tipping:
            pulled = pulled || abs(senses.heel) > 0.45
            if turned > 2.6 || (turned > 1.9 && abs(senses.heelRate) < 0.3) { enter(.setup) }
            if clock > 5 { enter(.failed) }
        case .setup:
            if turned < 3.5, !reaching {
                reaching = true
                clock = 0
            }
            if !controls.roll {
                enter(.failed)
            } else if clock > (reaching ? Self.setupTime : 3) {
                enter(.sweep)
            }
        case .sweep:
            sweep += dt / Self.sweepTime * (0.7 + 0.3 * strength)
            let late = (1 - controls.assist) * 0.25
            flicking =
                flicking
                || (controls.assist > 0.01
                    ? sweep > (style == .sweep ? 0.42 : 0.92) + late : controls.edge * side.sign > 0.3)
            if flicking { flick = min(1, flick + dt / ((style == .sweep ? 0.55 : 0.42) / max(0.4, strength))) }
            if flicking { pressed = min(1, pressed + dt / 0.9) }
            if turned < 0.75 { enter(.finish) }
            if clock > 2.6 || (!controls.roll && sweep < 0.4) { enter(.failed) }
        case .finish:
            flick = 1
            pressed = 1
            if clock > 2.2 || turned > 1.6 { enter(turned < 0.7 ? .done : .failed) }
        case .done, .failed: break
        }
    }

    /// Trunk lean against the hull, positive right, and how fast the hips go there.
    var aim: Balance.Aim {
        let sign = side.sign
        switch stage {
        // Throw the trunk over the side, then pull the boat on top with the knees.
        case .tipping: return .lean((pulled ? 0.6 : -0.95) * sign, hurry: 5)
        // Hang still until the boat has turned right over, then reach for the surface on the far side.
        case .setup: return .lean((reaching ? -0.85 : 0.1) * sign, hurry: 5)
        case .sweep: return .lean(mix(Float(-0.85), 0.95, t: ease(flick)) * sign, hurry: 6 + 4 * flick)
        // Head last: only now does the trunk come over the boat, and swinging it in stops the hull's own spin.
        case .finish: return .heel(0)
        case .done, .failed: return .limp
        }
    }

    /// Tucked over the fore deck, then back over the rear deck, then upright. Radians, positive back.
    var layback: Float {
        let end: Float = style == .sweep ? 0.85 : 0.10
        switch stage {
        case .tipping, .setup, .failed: return -0.60
        case .sweep: return mix(Float(-0.60), end, t: ease(min(1, max(0, (sweep - 0.2) / 0.7))))
        case .finish: return mix(end, -0.08, t: ease(min(1, max(0, (clock - 0.3) / 0.9))))
        case .done: return -0.08
        }
    }

    /// In a frame that stays level with the water, for the right side.
    func pose(assist: Float) -> Hold.Shape {
        // 8 degrees off the bow to 100, as in a full sweep.
        let around = mix(Float(0.14), 1.75, t: min(1.1, sweep))
        let sink =
            stage == .finish ? 0.70 - 0.62 * ease(min(1, max(0, clock - 0.2) / 1.2)) : 0.05 + 0.65 * ease(pressed)
        let level = V3(sin(around), 0, -cos(around))
        let onward = V3(cos(around), 0, sin(around))
        // As the trunk comes up over the boat, the hands go back in front of it.
        let home = stage == .finish ? ease(min(1, max(0, (clock - 0.15) / 0.8))) : 0
        let hands = V3(0.40, 0.0, mix(-0.38 + 0.36 * min(1, sweep), -0.40, t: home))
        let out = normalize(level + V3(0, (-sink - hands.y) / (PaddlePose.bladeReach + Self.extended), 0))
        // Too flat skids, too steep stalls. Without help the angle is only roughly right.
        let climb: Float = 0.30 - 0.22 * (1 - assist) * sin(clock * 5)
        let lift = V3(0, cos(climb), 0) - onward * sin(climb)
        let reach = PaddlePose.bladeReach + Self.extended
        let blade = hands + out * reach
        return (
            PaddlePose(blade: blade, up: -out, face: -lift, side: .right, extended: Self.extended),
            mix(mix(Float(-24), 35, t: min(1, sweep)), 14, t: home)
        )
    }
}
