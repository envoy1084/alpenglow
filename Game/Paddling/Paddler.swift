import EngineCore
import Foundation
import simd

/// Chooses strokes, moves the paddle through them and feels the water push back.
struct Paddler {
    enum Stroke: String {
        case rest, forward, reverse, stop, holdWater
        /// The whole arc from bow to stern, its first half and its last half, and the same ways back.
        case sweep, reverseSweep, bowSweep, sternSweep, reverseBowSweep, reverseSternSweep
        case draw, bowDraw, hangingDraw, scullingDraw, pry, scullingPry, sternRudder, bowRudder
        case lowBrace, highBrace, lowBraceTurn, scullingBrace
        /// Upside down, rolling, and out of the boat.
        case capsized, roll, swim
    }

    /// What the paddler feels. Angles in radians, positive to the right.
    struct Senses {
        var speed: Float = 0
        /// The water's push on the working blade, in newtons.
        var load: Float = 0
        var heel: Float = 0
        var heelRate: Float = 0
        /// Trunk against hull.
        var lean: Float = 0
        var leanRate: Float = 0
        /// Water level at each blade, in metres above the kayak's own waterline.
        var water: SIMD2<Float> = .zero
        /// Share of the trunk under water.
        var under: Float = 0
    }

    private(set) var stroke = Stroke.rest
    private(set) var side = Side.right
    private(set) var phase: Float = 0
    /// Kayak axes. This is the paddle that the water feels and the picture shows.
    private(set) var pose = Hold.rest.paddle
    /// Trunk turn in degrees, positive to the left (the right shoulder forward).
    private(set) var trunk: Float = 0
    /// How far the trunk leans against the hull towards the right, in degrees.
    private(set) var lean: Float = 0
    /// How far the trunk leans back from upright, in degrees. Negative leans forward.
    private(set) var layback: Float = -5
    /// Strokes since the start, for rhythm and sound.
    private(set) var strokes = 0
    private(set) var endurance = Endurance()
    private(set) var roll: RollMotion?
    private(set) var balance = Balance()

    /// Share of full strength in use, for breathing and posture.
    var effort: Float { endurance.effort }
    /// How square the blades are held against the water. A paddler slices them through on the way to a new place.
    private(set) var bite: Float = 1
    /// 0 fresh, 1 spent.
    var fatigue: Float { 1 - endurance.reserve }

    private var plan = Hold.rest
    private var planBefore = Hold.rest
    private var transition = PoseTransition()
    private var width = Follow(0)
    /// 0 for a low touring stroke, 1 for a high racing one.
    private var height = Follow(0.05)
    private var resistance: Float = 0
    private var rudderPitch = Follow(0)
    private var press = Follow(0)
    private var slicingBack = false
    private var level = Follow(0)
    private var water: SIMD2<Float> = .zero
    private var back = Follow(-0.08)
    /// Seconds in this hold, and how long it must last.
    private var idle: Float = 0
    private var steady: Float = 0
    /// The last roll worked. Another needs a new press.
    private var rolled = false
    private var seed = Seed(value: 77)
    /// No two strokes land in quite the same place or take quite the same time.
    private var (wander, wandering) = (V3.zero, V3.zero)
    private var (windup, winding): (Float, Float) = (1, 1)
    private var tempo: Float = 1
    /// Share of the stroke done a second.
    private var speed: Float = 0.7

    /// Steady pull of a fit touring paddler, and a hard sprint, in newtons at the blade.
    private static let strength: ClosedRange<Float> = 95...215

    /// Seconds for one figure of eight.
    private static let scull: Float = 1.1
    private var isSculling: Bool { stroke == .scullingDraw || stroke == .scullingPry || stroke == .scullingBrace }

    /// Share of the present stroke's pull that is done: 0 before the catch, 1 once the blade is out. Nil for a hold.
    var pulled: Float? {
        path(stroke).map { min(1, max(0, (phase - $0.wet.lowerBound) / ($0.wet.upperBound - $0.wet.lowerBound))) }
    }

    /// Going through a stroke, not holding the paddle still.
    var isStroking: Bool { path(stroke) != nil }

    private func path(_ stroke: Stroke) -> StrokePath? {
        switch stroke {
        case .forward: return .touring
        case .reverse: return .reverse
        case .stop: return .stop
        case .sweep: return .sweep
        case .reverseSweep: return .reverseSweep
        case .bowSweep: return .bowSweep
        case .sternSweep: return .sternSweep
        case .reverseBowSweep: return .reverseBowSweep
        case .reverseSternSweep: return .reverseSternSweep
        case .draw: return .draw
        case .bowDraw: return .bowDraw
        case .pry: return .pry
        default: return nil
        }
    }

    private mutating func begin(_ stroke: Stroke, _ side: Side, _ dt: Float, pitch: Float = 0) {
        let linked = path(self.stroke) != nil && path(stroke) != nil
        self.stroke = stroke
        self.side = side
        phase = 0
        press = Follow(0)
        idle = 0
        steady = 0
        if let path = path(stroke) {
            strokes += 1
            vary()
            phase = 0
            let first = shape()
            phase = dt * 0.8 / path.seconds
            let second = shape()
            transition.begin(
                shown: plan, shownBefore: planBefore, plan: first, planNext: second, dt: dt,
                seconds: linked ? 0.26 : 0.34, linked: linked)
        } else {
            let first = shape()
            if isSculling { phase = dt / Self.scull }
            let second = shape()
            phase = 0
            transition.begin(
                shown: plan, shownBefore: planBefore, plan: first, planNext: second, dt: dt,
                seconds: stroke == .rest || stroke == .capsized ? 0.65 : 0.42)
        }
    }

    private mutating func vary() {
        let tired = 1 + fatigue
        wandering = V3(seed.next() - 0.5, (seed.next() - 0.5) * 0.6, seed.next() - 0.5) * 0.05 * tired
        tempo = 1 + (seed.next() - 0.5) * 0.09 * tired
        winding = 1 + (seed.next() - 0.65) * 0.12 * tired
    }

    /// `cadence` is strokes a minute against those with a touring blade. A narrow blade slips more and is swung faster.
    mutating func update(
        _ dt: Float, _ controls: Controls, _ senses: Senses, cadence: Float = 1, aboard: Bool = true
    ) {
        resistance += (senses.load - resistance) * min(1, dt * 30)
        let asked = controls.order?.power ?? max(abs(controls.drive), abs(controls.turn), abs(controls.slide))
        let busy = path(stroke) != nil || stroke == .roll
        let power: Float = busy ? (controls.sprint || stroke == .roll ? 1 : asked * 0.62) : 0.05
        endurance.update(dt, power: power, tires: controls.tires, underWater: senses.under > 0.8)

        if !aboard {
            if stroke != .swim { begin(.swim, side, dt) }
        } else {
            recover(dt, controls, senses)
            if roll == nil, stroke != .capsized { paddle(dt, controls, senses, power, cadence) }
        }
        shapeInputs(dt, controls, senses)
        transition.advance(dt)
        planBefore = plan
        plan = transition.apply(shape())
        show(dt, senses)
    }

    /// Capsize and roll come before every other wish.
    private mutating func recover(_ dt: Float, _ controls: Controls, _ senses: Senses) {
        let over = abs(senses.heel) > 1.35
        if !controls.roll { rolled = false }
        if var motion = roll {
            motion.update(dt, controls: controls, senses: senses, strength: endurance.strength)
            roll = motion
            if motion.stage == .done {
                roll = nil
                begin(.lowBrace, motion.side, dt)
                steady = 1.2
                rolled = true
            } else if motion.stage == .failed {
                roll = nil
                begin(over ? .capsized : .rest, side, dt)
            }
        } else if controls.roll, !rolled, stroke != .capsized || abs(senses.heel) > 2.2 {
            let chosen: Side = controls.edge < -0.1 ? .left : .right
            // Someone already on their side comes up on that side.
            let near: Side = senses.heel > 0 ? .right : .left
            let side = over && abs(senses.heel) < 2.7 ? near : chosen
            roll = RollMotion(side: side, capsized: over, style: controls.rollStyle)
            begin(.roll, side, dt)
        } else if over, stroke != .capsized {
            begin(.capsized, side, dt)
        } else if !over, idle > steady || stroke != .lowBrace, controls.assist > 0.3, stroke != .capsized,
            stroke != .highBrace, stroke != .scullingBrace,
            abs(senses.heel + 0.2 * senses.heelRate) > 0.75 - 0.25 * controls.assist
        {
            // Falling: the nearer blade slaps down before the player could ask.
            begin(.lowBrace, senses.heel + 0.2 * senses.heelRate > 0 ? .right : .left, dt)
            steady = 0.7
        } else if stroke == .capsized || stroke == .swim, abs(senses.heel) < 0.6 {
            begin(.rest, side, dt)
        }
    }

    private mutating func paddle(
        _ dt: Float, _ controls: Controls, _ senses: Senses, _ power: Float, _ cadence: Float
    ) {
        let wanted =
            controls.direct
            ? controls.order?.choice
            : StrokeChoice.next(controls, speed: senses.speed, heel: senses.heel, after: side, during: stroke)
        if let path = path(stroke) {
            let wet = path.wet.contains(phase)
            var pace = (0.72 + 0.62 * power) / path.seconds * tempo * cadence
            if controls.sprint { pace *= 1.18 }
            // A sweep has to outrun the water passing the boat.
            if stroke == .sweep || stroke == .bowSweep || stroke == .sternSweep {
                pace *= 1 + 0.25 * max(0, senses.speed)
            }
            // The pull is quick and the recovery relaxed, about 0.5 s of each.
            pace *= wet ? 1.05 : 0.77
            // The arms can only pull so hard. Heavy water slows the blade, a light catch lets it run.
            let hard = controls.sprint || stroke == .stop ? 1 : power
            // Pushing on the back of the blade uses smaller muscles, and nobody hurries it.
            let backward: Float = stroke == .reverse || stroke == .pry ? 0.6 : 1
            // A light stroke on the inside of a turn leaves the work to the sweep.
            let inside: Float = stroke == .forward && controls.turn * side.sign > 0.35 ? 0.45 : 1
            pace *= mix(1, backward, t: 0.6)
            let limit =
                mix(Self.strength.lowerBound, Self.strength.upperBound, t: hard) * endurance.strength * backward
                * inside
            if wet, resistance > limit { pace *= max(0.12, (limit / resistance).squareRoot()) }
            // A paddle still crossing the boat is not yet at the start of its stroke.
            pace *= transition.pace
            // Arms and paddle have mass, so the hands neither start nor stop at once.
            speed += (pace - speed) * min(1, dt * 28)
            phase += dt * speed
            let released = phase > path.wet.upperBound + 0.12
            // Stopping, steering and bracing cannot wait for the stroke to end. The blade slices out of it.
            let urgent =
                wanted.map {
                    $0.stroke != stroke && self.path($0.stroke) == nil || $0.stroke == .stop && stroke != .stop
                } ?? false
            // A player with every stroke in hand can lift the blade out of a pull, and start the next one early.
            let cut =
                controls.direct && (wanted == nil && wet || wanted != nil && phase > path.wet.upperBound + 0.06)
            guard phase >= 1 || urgent || cut || (released && wanted == nil) else { return }
            guard let wanted else { return begin(.rest, side, dt) }
            if let again = path.again, wanted.stroke == stroke, wanted.side == side {
                phase = again
                vary()
            } else {
                begin(wanted.stroke, wanted.side, dt)
            }
        } else if stroke == .lowBrace, idle < steady {
            return
        } else if stroke == .highBrace || stroke == .scullingBrace, controls.edge == 0, wanted == nil,
            abs(senses.heel) > 0.15
        {
            // The blade carries the paddler until the hull is back under them.
            return
        } else if let wanted, wanted.stroke != stroke || wanted.side != side {
            begin(wanted.stroke, wanted.side, dt)
        } else if wanted == nil, stroke != .rest {
            begin(.rest, side, dt)
        }
    }

    private mutating func shapeInputs(_ dt: Float, _ controls: Controls, _ senses: Senses) {
        idle += dt
        wander += (wandering - wander) * min(1, dt * 5)
        windup += (winding - windup) * min(1, dt * 5)
        let slicing =
            stroke == .rest || stroke == .capsized || stroke == .swim
            || transition.far && stroke != .lowBrace && stroke != .highBrace
            || press.rate < -0.1
            || roll.map { $0.stage == .tipping || $0.stage == .setup } == true
        bite += ((slicing ? 0.1 : 1) - bite) * min(1, dt * (slicing ? 30 : 12))
        let steering = stroke == .sternRudder || stroke == .bowRudder || stroke == .hangingDraw
        let target: Float = !steering ? 0 : controls.direct ? controls.pitch : controls.turn * side.sign
        rudderPitch.pull(to: target, speed: 9, dt)
        let hard = controls.steepness ?? (controls.sprint ? 1 : 0.12 * max(0, abs(controls.drive) - 0.3) / 0.7)
        height.pull(to: hard * (1 - 0.6 * fatigue), speed: 2.5, dt)
        // Only the outside blade goes wide. The same on the inside would undo the turn.
        width.pull(to: stroke == .forward ? max(0, -controls.turn * side.sign) * 0.4 : 0, speed: 7, dt)
        // A brace slaps down when the boat falls towards it, slices back up on edge, and slaps again while needed.
        let falling = (senses.heel + 0.3 * senses.heelRate) * side.sign
        if press.value > 0.85 { slicingBack = true } else if press.value < 0.12 { slicingBack = false }
        let slap: Float = falling > 0.32 + 0.25 * abs(controls.edge) && !slicingBack && !transition.far ? 1 : 0
        press.pull(to: slap, speed: slap > press.value ? 10 : 5, dt)
        if isSculling {
            phase += dt / Self.scull
            if phase > 1 { phase -= 1 }
        }
        let upright: Float = 0.06 + 0.10 * endurance.effort
        back.pull(to: roll?.layback ?? (stroke == .capsized ? 0 : -upright), speed: roll == nil ? 4 : 9, dt)
        layback = back.value * 180 / .pi
        lean = senses.lean * 180 / .pi
    }

    /// The motion before it is fitted to the water, both sides.
    private func shape() -> Hold.Shape {
        var shape: Hold.Shape
        switch stroke {
        case .sternRudder: shape = Hold.sternRudder(rudderPitch.value)
        case .bowRudder: shape = Hold.bowRudder(rudderPitch.value)
        case .hangingDraw: shape = Hold.hangingDraw(rudderPitch.value)
        case .holdWater: shape = Hold.holdWater
        case .lowBrace: shape = Hold.lowBrace(press.value)
        case .highBrace: shape = Hold.highBrace(press.value)
        case .lowBraceTurn: shape = Hold.lowBraceTurn
        case .scullingDraw: shape = Hold.scullingDraw(phase * 2 * .pi)
        case .scullingPry: shape = Hold.scullingPry(phase * 2 * .pi)
        case .scullingBrace: shape = Hold.scullingBrace(phase * 2 * .pi, press.value)
        case .roll:
            shape = roll?.pose(assist: rollCare, heel: level.value, lean: lean, layback: layback) ?? Hold.hugged
        case .capsized, .swim: shape = Hold.hugged
        case .rest:
            let ease = ease(min(1, max(0, (idle - 5) / 2.5)))
            shape = (
                Hold.rest.paddle.mixed(Hold.idle.paddle, ease), mix(Hold.rest.trunk, Hold.idle.trunk, t: ease)
            )
        default:
            guard let path = path(stroke) else { return Hold.rest }
            shape = path.pose(phase)
            if stroke == .forward {
                let high = StrokePath.racing.pose(phase)
                shape = (
                    shape.paddle.mixed(high.paddle, height.value), mix(shape.trunk, high.trunk, t: height.value)
                )
                // Tired arms plant the blade nearer and turn the trunk less.
                let tuck = 0.22 * fatigue
                shape.paddle = shape.paddle.moved([0, 0, -(shape.paddle.centre.z + 0.30) * tuck])
                shape.trunk *= 1 - tuck
            }
            if stroke == .forward, width.value > 0.001 {
                let wide = StrokePath.sweep.pose(phase)
                shape = (
                    shape.paddle.mixed(wide.paddle, width.value), mix(shape.trunk, wide.trunk, t: width.value)
                )
            }
            shape.paddle = shape.paddle.moved(wander)
            shape.trunk *= windup
        }
        if side == .left { shape.paddle = shape.paddle.mirrored }
        shape.trunk *= -side.sign
        return shape
    }

    /// The paddler looks at the water, not at the deck: the paddle stays level and at its depth while the hull moves.
    private mutating func show(_ dt: Float, _ senses: Senses) {
        // A bracing paddler locks the elbows, so the blade is thrown down by the fall it stops.
        // Between slaps it comes back to the surface.
        let bracing =
            stroke == .lowBrace || stroke == .highBrace || stroke == .scullingBrace || roll?.stage == .finish
        if let roll, !bracing {
            let turned = roll.turned(senses.heel) * roll.side.sign
            level.unwind(towards: turned)
            level.pull(to: turned, moving: senses.heelRate, speed: 16, dt)
        } else {
            let held = stroke == .capsized || stroke == .swim
            let speed: Float = bracing && !slicingBack ? 3 : held ? 5 : 11
            level.unwind(towards: 0)
            level.pull(to: held ? 0 : min(0.8, max(-0.8, senses.heel * 0.9)), speed: speed, dt)
        }
        water += (simd_clamp(senses.water, [-0.25, -0.25], [0.25, 0.25]) - water) * min(1, dt * 9)
        let share: Float = stroke == .capsized || stroke == .swim ? 0 : 1
        let rise = (path(stroke) == nil && stroke == .rest ? (water.x + water.y) * 0.5 : water[side.rawValue])
        lift += (rise * share - lift) * min(1, dt * 14)
        trunk = plan.trunk
        let free = plan.paddle.moved([0, lift, 0]).rolled(level.value)
        let held = Reach.within(free, turn: trunk, lean: lean, layback: layback)
        drawnIn += (held.centre - free.centre - drawnIn) * min(1, dt * 16)
        pose = Deck.over(free.moved(drawnIn))
    }

    private var lift: Float = 0
    /// How far the paddle is kept from where the plan wanted it, so that both hands reach it.
    private var drawnIn = V3.zero
    private var rollCare: Float = 1

    /// Hip torque on the trunk, positive towards the left. `load` is what the trunk already carries.
    mutating func hips(_ dt: Float, _ controls: Controls, _ senses: Senses, load: Float) -> Float {
        rollCare = controls.assist
        let aim: Balance.Aim
        if let roll {
            aim = roll.aim
        } else if stroke == .capsized || stroke == .swim {
            aim = .limp
        } else {
            let far: Float = stroke == .scullingBrace ? 1.2 : 1
            aim = .heel(controls.edge * Balance.fullEdge * far)
        }
        return balance.torque(dt, aim, senses: senses, load: load, steadiness: controls.assist)
    }
}
