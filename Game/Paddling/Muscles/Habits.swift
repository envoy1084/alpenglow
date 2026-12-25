import EngineCore
import Foundation
import simd

/// What nobody decides to do: looking around, shifting weight, slouching and sitting up, turning the paddle over in the hands.
/// Rest shows all of it, hard work hardly any.
struct Habits {
    /// Where the head turns besides the way ahead: to the left and up, in radians.
    private(set) var gaze = SIMD2<Float>.zero
    /// How the trunk sits beyond the stroke's plan, as a rotation vector.
    var seat: V3 { V3(slouch.value, twist.value, side.value) + pastime.seat * calm.value }

    /// Somebody or something to look at, to the left and up in radians. It goes before everything else.
    var attention: SIMD2<Float>?

    var shaking: (side: Side, share: Float)? { pastime.shaking }

    private var untilLook: Float = 3
    private var isLooking = false
    private var untilShift: Float = 5
    private var goal = V3.zero
    private var (slouch, twist, side) = (Follow(0), Follow(0), Follow(0))
    /// 1 at rest, 0 while the arms work.
    private var calm = Follow(1)
    private var time: Float = 0
    private var seed = Seed(value: 19)
    private var pastime = Pastime()

    mutating func update(_ dt: Float, _ paddler: Paddler, upset: Bool) {
        time += dt
        calm.pull(to: upset || paddler.stroke != .rest ? 0 : 1, speed: 1.6, dt)
        pastime.update(dt, free: calm.value > 0.95)
        look(dt, upset: upset)
        shift(dt)
    }

    var isSaying: Bool { pastime.isSaying }
    mutating func ask(_ kind: Pastime.Kind, mirrored: Bool) { pastime.ask(kind, mirrored: mirrored) }

    /// Eyes and head go to something for a moment and come back to the bow.
    private mutating func look(_ dt: Float, upset: Bool) {
        untilLook -= dt
        if upset {
            gaze = .zero
            return
        }
        if let attention {
            gaze = attention
            return
        }
        if let busy = pastime.gaze {
            gaze = busy
            return
        }
        guard untilLook < 0 else { return }
        isLooking.toggle()
        let calm = calm.value
        if isLooking {
            // Mostly the shore and the peaks, sometimes the deck and the water beside it.
            let down = seed.next() < 0.3
            let wide = mix(0.22, 0.85, t: calm) * (0.35 + 0.65 * seed.next())
            gaze = SIMD2(seed.next() < 0.5 ? -wide : wide, down ? -0.30 * seed.next() : 0.16 * seed.next())
            untilLook = mix(0.5, 1.2, t: calm) * (1 + 1.8 * seed.next())
        } else {
            gaze = SIMD2(seed.next() - 0.5, (seed.next() - 0.5) * 0.5) * 0.16
            untilLook = mix(4, 1.6, t: calm) * (1 + 1.6 * seed.next())
        }
    }

    /// Every ten seconds or so the weight goes to the other hip.
    private mutating func shift(_ dt: Float) {
        untilShift -= dt
        if untilShift < 0 {
            untilShift = 6 + 9 * seed.next()
            goal = V3(seed.next() * 0.10 - 0.075, seed.next() * 0.20 - 0.10, seed.next() * 0.11 - 0.055)
        }
        let share = mix(0.3, 1, t: calm.value)
        slouch.pull(to: goal.x * share, speed: 2.2, dt)
        // Whoever looks at somebody beside or behind them turns the shoulders too.
        let turned = attention == nil ? 0.16 * gaze.x : mix(0.16, 0.42, t: calm.value) * gaze.x
        twist.pull(to: goal.y * calm.value * (attention == nil ? 1 : 0.3) + turned, speed: 2.6, dt)
        side.pull(to: goal.z * share, speed: 1.8, dt)
    }

    /// The paddle as idle hands hold it: never quite still, never lower than the plan.
    func held(_ plan: PaddlePose) -> PaddlePose {
        let calm = calm.value
        guard calm > 0.01 else { return plan }
        func drift(_ rate: Float, _ start: Float) -> Float {
            (sin(time * rate + start) + 0.6 * sin(time * rate * 2.3 + start * 3)) / 1.6
        }
        let sway = V3(drift(0.41, 0), 0.6 + 0.6 * drift(0.53, 1), drift(0.37, 2)) * [0.014, 0.010, 0.012] * calm
        let turn = simd_quatf(
            vector: V3(drift(0.33, 4) * 0.10, drift(0.29, 5) * 0.045, drift(0.47, 6) * 0.035) * calm)
        let busy = pastime.held(plan, calm)
        return PaddlePose(
            centre: busy.centre + sway, axis: turn.act(busy.axis), face: turn.act(busy.face),
            gripShift: busy.gripShift)
    }
}
