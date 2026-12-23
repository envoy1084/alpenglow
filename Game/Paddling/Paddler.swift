import EngineCore
import Foundation
import simd

/// What the player asks for, whatever the device.
struct Controls {
    /// 1 paddles forward, -1 back.
    var drive: Float = 0
    /// 1 turns right, -1 left.
    var turn: Float = 0
    /// Lean the boat: 1 drops the right edge.
    var edge: Float = 0
    /// Slide sideways: 1 to the right.
    var slide: Float = 0
    /// Hold the blade at the stern (positive turns right) while gliding.
    var rudder = false
    var brace = false
    /// Harder, faster strokes.
    var sprint = false
    var skeg: Float = 0
    /// Hold to roll up after a capsize.
    var roll = false
    /// Leave the boat after a capsize.
    var exit = false
    /// Help with balance: 1 the most, 0 none.
    var assist: Float = 1
}

/// Chooses strokes, moves the paddle through them and feels the water push back.
struct Paddler {
    enum Stroke: String {
        case rest, forward, reverse, sweep, reverseSweep, draw, sternRudder, bowRudder, lowBrace, highBrace
    }

    private(set) var stroke = Stroke.rest
    private(set) var side = Side.right
    private(set) var phase: Float = 0
    private(set) var pose = Hold.rest.paddle
    /// Trunk turn in degrees, positive to the left (the right shoulder forward).
    private(set) var trunk: Float = 0
    /// How far the trunk leans towards the right, in degrees.
    private(set) var lean: Float = 0
    /// Share of full strength in use, for breathing and posture.
    private(set) var effort: Float = 0
    /// Strokes since the start, for rhythm and sound.
    private(set) var strokes = 0
    private var width: Float = 0
    private var from = Hold.rest.paddle
    private var fromTrunk: Float = 0
    private var blend: Float = 1
    private var resistance: Float = 0
    private var rudderPitch: Float = 0

    /// Steady pull of a fit touring paddler, and a hard sprint, in newtons at the blade.
    private static let strength: ClosedRange<Float> = 95...215

    private func path(_ stroke: Stroke) -> StrokePath? {
        switch stroke {
        case .forward: return .forward
        case .reverse: return .reverse
        case .sweep: return .sweep
        case .reverseSweep: return .reverseSweep
        case .draw: return .draw
        default: return nil
        }
    }

    private func choose(_ controls: Controls, speed: Float) -> (Stroke, Side)? {
        if controls.brace {
            return (abs(controls.edge) > 0.5 ? .highBrace : .lowBrace, controls.edge < -0.1 ? .left : .right)
        }
        if controls.rudder, speed > 0.4 {
            return controls.edge != 0 && abs(controls.turn) > 0.6
                ? (.bowRudder, controls.turn > 0 ? .right : .left)
                : (.sternRudder, controls.turn > 0.05 ? .right : .left)
        }
        if abs(controls.slide) > 0.2 { return (.draw, controls.slide > 0 ? .right : .left) }
        let next = side.other
        // The outside blade sweeps wide to turn. Turning right sweeps on the left.
        let outside: Side = controls.turn > 0 ? .left : .right
        if controls.drive > 0.1 {
            return abs(controls.turn) > 0.35 && next == outside ? (.sweep, next) : (.forward, next)
        }
        if controls.drive < -0.1 {
            return abs(controls.turn) > 0.35 && next != outside ? (.reverseSweep, next) : (.reverse, next)
        }
        if abs(controls.turn) > 0.1 {
            // Forward sweep outside, reverse sweep inside: the boat spins on the spot.
            return next == outside ? (.sweep, next) : (.reverseSweep, next)
        }
        return nil
    }

    private mutating func begin(_ stroke: Stroke, _ side: Side) {
        from = pose
        fromTrunk = trunk
        blend = 0
        self.stroke = stroke
        self.side = side
        phase = 0
        if path(stroke) != nil { strokes += 1 }
    }

    /// `load` is the water's push on the blades during the last step, in newtons.
    mutating func update(_ dt: Float, _ controls: Controls, speed: Float, load: Float) {
        let wanted = choose(controls, speed: speed)
        resistance += (load - resistance) * min(1, dt * 30)
        let power = controls.sprint ? 1 : max(abs(controls.drive), abs(controls.turn), abs(controls.slide)) * 0.62
        effort += (power - effort) * min(1, dt * 0.8)

        if let path = path(stroke) {
            var pace = (0.72 + 0.62 * power) / path.seconds
            if controls.sprint { pace *= 1.18 }
            // The pull is quick and the recovery relaxed, about 0.5 s of each.
            pace *= path.wet.contains(phase) ? 1.34 : 0.70
            // The arms can only pull so hard. Heavy water slows the blade, a light catch lets it run.
            let limit = mix(Self.strength.lowerBound, Self.strength.upperBound, t: controls.sprint ? 1 : power)
            if path.wet.contains(phase), resistance > limit {
                pace *= max(0.12, (limit / resistance).squareRoot())
            }
            phase += dt * pace
            let released = phase > path.wet.upperBound + 0.12
            if phase >= 1 || (released && wanted == nil) {
                if let wanted {
                    if wanted.0 == .draw, stroke == .draw, wanted.1 == side {
                        phase = 0
                    } else {
                        begin(wanted.0, wanted.1)
                    }
                } else {
                    begin(.rest, side)
                }
            }
        } else if let wanted, stroke == .rest || (wanted.0 != stroke || wanted.1 != side) {
            begin(wanted.0, wanted.1)
        } else if wanted == nil, stroke != .rest {
            begin(.rest, side)
        }

        let target: Float = stroke == .sternRudder || stroke == .bowRudder ? controls.turn * side.sign : 0
        rudderPitch += (target - rudderPitch) * min(1, dt * 6)
        width += ((stroke == .forward ? abs(controls.turn) * 0.4 : 0) - width) * min(1, dt * 5)
        var (paddle, turn) = shape()
        if side == .left { paddle = paddle.mirrored }
        turn *= -side.sign
        blend = min(1, blend + dt / (path(stroke) == nil ? 0.42 : 0.24))
        let share = ease(blend)
        pose = from.mixed(paddle, share)
        trunk = mix(fromTrunk, turn, t: share)
        let tilt = controls.edge * 5.5
        lean += (tilt - lean) * min(1, dt * 5)
    }

    private func shape() -> (PaddlePose, Float) {
        switch stroke {
        case .sternRudder: return Hold.sternRudder(rudderPitch)
        case .bowRudder: return Hold.bowRudder(rudderPitch)
        case .lowBrace: return Hold.lowBrace
        case .highBrace: return Hold.highBrace
        case .forward where width > 0.01:
            let a = StrokePath.forward.pose(phase)
            let b = StrokePath.sweep.pose(phase)
            return (a.paddle.mixed(b.paddle, width), mix(a.trunk, b.trunk, t: width))
        default: return path(stroke)?.pose(phase) ?? Hold.rest
        }
    }
}
