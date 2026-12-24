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

    /// Where trunk and hands go, right side. Found by search over whole rolls: these leave no arm and no shaft
    /// inside trunk or head at any moment, and the boat comes up.
    private struct Form {
        /// Bend of the trunk at the end of the sweep, radians, positive back.
        var back: Float
        /// Angle of the blade from the bow at the end of the sweep.
        var around: Float
        /// Share of the shaft that must lie across the trunk before the trunk turns all the way to it.
        var across: Float
        /// Furthest turns to the left and to the right, degrees.
        var turns: (left: Float, right: Float)
        /// Middle of the shaft on a paddler who sits straight, and how it moves as the working end points ahead of
        /// the chest and up along the spine.
        var hands: V3
        var ahead: V3
        var up: V3

        static let sweep = Form(
            back: 0.635, around: 1.385, across: 0.85, turns: (58, 24),
            hands: [0.016, 0.415, -0.332], ahead: [-0.258, 0.193, 0.207], up: [-0.151, 0.102, -0.071])
        static let cToC = Form(
            back: 0.427, around: 1.334, across: 0.80, turns: (60, 31),
            hands: [-0.073, 0.550, -0.320], ahead: [0.001, 0.248, 0.399], up: [-0.185, 0.300, 0.070])
    }

    private var form: Form { style == .sweep ? .sweep : .cToC }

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
    private static let extended: Float = 0.126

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
        let end = form.back
        switch stage {
        case .tipping, .setup, .failed: return -0.41
        case .sweep: return mix(Float(-0.41), end, t: ease(min(1, max(0, (sweep - 0.2) / 0.7))))
        case .finish: return mix(end, -0.08, t: ease(min(1, max(0, (clock - 0.3) / 0.9))))
        case .done: return -0.08
        }
    }

    /// In a frame that stays level with the water, for the right side. The hull turns under the paddle, so the
    /// trunk winds round to face wherever the shaft lies, and the hands go with the ribs. Without that the shaft
    /// passes through the chest.
    func pose(assist: Float, heel: Float, lean: Float, layback: Float) -> Hold.Shape {
        // 5 degrees off the bow to 80.
        let around = mix(Float(0.094), form.around, t: min(1.1, sweep))
        let sink =
            stage == .finish ? 0.70 - 0.62 * ease(min(1, max(0, clock - 0.2) / 1.2)) : 0.05 + 0.65 * ease(pressed)
        let level = V3(sin(around), 0, -cos(around))
        let onward = V3(cos(around), 0, sin(around))
        let reach = PaddlePose.bladeReach + Self.extended
        let hull = simd_quatf(angle: heel * side.sign, axis: [0, 0, 1])
        let tilt = Reach.tilt(lean: lean * side.sign, layback: layback)
        // As the trunk comes up over the boat, the hands go back in front of it.
        let home = stage == .finish ? ease(min(1, max(0, (clock - 0.15) / 0.8))) : 0
        var (out, hands, turn) = (level, V3.zero, Float(0))
        // Hands, trunk and shaft each depend on the others.
        for _ in 0..<3 {
            let shaft = tilt.inverse.act(hull.act(out))
            var facing = atan2(-shaft.z, shaft.x)
            if facing < -.pi / 2 { facing += 2 * .pi }
            // A shaft along the spine asks for no turn.
            let across = min(1, length(SIMD2(shaft.x, shaft.z)) / form.across)
            turn = mix(max(-form.turns.right, min(form.turns.left, facing * 180 / .pi)) * across, -9, t: home)
            let ribs = simd_quatf(angle: turn * .pi / 180, axis: [0, 1, 0])
            let along = ribs.inverse.act(shaft)
            let middle = form.hands - along.z * form.ahead + along.y * form.up
            hands = hull.inverse.act(Reach.waist + tilt.act(ribs.act(middle - Reach.waist)))
            hands = mix(hands, V3(0.31, 0.38, -0.40), t: home)
            out = normalize(level + V3(0, max(-1.5, min(1.5, (-sink - hands.y) / reach)), 0))
        }
        // Too flat skids, too steep stalls. Without help the angle is only roughly right.
        let climb: Float = 0.30 - 0.22 * (1 - assist) * sin(clock * 5)
        let lift = V3(0, cos(climb), 0) - onward * sin(climb)
        return (
            PaddlePose(blade: hands + out * reach, up: -out, face: -lift, side: .right, extended: Self.extended),
            -turn
        )
    }
}
