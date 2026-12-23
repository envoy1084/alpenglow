import EngineCore
import Foundation

/// What the hands ask for right now, from any device. Digital devices give 0 and 1.
struct Wish: Equatable {
    var drive: Float = 0
    var turn: Float = 0
    var lean: Float = 0
    var slide: Float = 0
    var sternRudder = false
    var bowRudder = false
    var brace = false
    var braceLeft = false
    var braceRight = false
    var roll = false
    var exit = false
    var sprint = false

    var atRest: Bool { self == Wish() }

    /// The stronger wish of two devices wins on each axis.
    func joined(_ other: Wish) -> Wish {
        func stronger(_ a: Float, _ b: Float) -> Float { abs(a) >= abs(b) ? a : b }
        return Wish(
            drive: stronger(drive, other.drive), turn: stronger(turn, other.turn),
            lean: stronger(lean, other.lean), slide: stronger(slide, other.slide),
            sternRudder: sternRudder || other.sternRudder, bowRudder: bowRudder || other.bowRudder,
            brace: brace || other.brace, braceLeft: braceLeft || other.braceLeft,
            braceRight: braceRight || other.braceRight, roll: roll || other.roll,
            exit: exit || other.exit, sprint: sprint || other.sprint)
    }
}

/// Turns wishes into paddling. A tap is one whole stroke. Holding settles into a rhythm that starts
/// softly and builds.
struct StrokeInput {
    /// A tap waits this long for the paddle to finish the stroke before.
    private static let patience: Float = 1.3

    private struct Tap {
        var wish: Wish
        var strokes: Int
        var left: Float
    }

    private var tap: Tap?
    private var before = Wish()
    private var held: Float = 0
    private var turn: Float = 0
    private var lean: Float = 0
    var skeg = false

    mutating func update(_ dt: Float, _ wish: Wish, kayak: Kayak, assist: Settings.Assist) -> Controls {
        catchTap(dt, wish, strokes: kayak.paddler.strokes)
        var wish = wish
        if let tap {
            if wish.drive == 0 { wish.drive = tap.wish.drive }
            if wish.turn == 0 { wish.turn = tap.wish.turn }
            if wish.slide == 0 { wish.slide = tap.wish.slide }
        }
        let paddling = wish.drive != 0 || wish.turn != 0 || wish.slide != 0
        held = paddling ? held + dt : 0
        // The first strokes are easy ones. Half throttle on a stick stays half throttle.
        let build = 0.62 + 0.38 * ease(min(1, held / 2.4))
        turn += (wish.turn - turn) * (1 - exp(-dt * (abs(wish.turn) > abs(turn) ? 9 : 14)))
        lean += (wish.lean - lean) * (1 - exp(-dt * 5))
        if abs(lean) < 0.01, wish.lean == 0 { lean = 0 }

        var controls = Controls()
        controls.drive = wish.drive * build
        // A turn on its own is a sweep at once. While paddling it eases in.
        controls.turn = wish.drive == 0 ? wish.turn * build : turn
        controls.slide = wish.slide * build
        controls.edge = lean
        controls.sprint = wish.sprint && wish.drive != 0
        controls.skeg = skeg ? 1 : 0
        controls.assist = assist.amount
        if kayak.capsized {
            // Upside down, the brace is the natural thing to reach for. It rolls the boat up.
            controls = Controls(edge: lean, roll: wish.roll || wish.brace, exit: wish.exit, assist: assist.amount)
            return controls
        }
        controls.roll = wish.roll
        steer(wish, &controls)
        support(wish, kayak, &controls)
        help(assist, wish, kayak, &controls)
        return controls
    }

    private mutating func catchTap(_ dt: Float, _ wish: Wish, strokes: Int) {
        let fresh =
            (wish.drive != 0 && before.drive == 0) || (wish.turn != 0 && before.turn == 0)
            || (wish.slide != 0 && before.slide == 0)
        before = wish
        if fresh {
            tap = Tap(wish: wish, strokes: strokes, left: Self.patience)
            return
        }
        guard var waiting = tap else { return }
        waiting.left -= dt
        tap = waiting.left <= 0 || strokes != waiting.strokes ? nil : waiting
    }

    private func steer(_ wish: Wish, _ controls: inout Controls) {
        guard wish.sternRudder || wish.bowRudder else { return }
        controls.rudder = true
        controls.drive = 0
        controls.slide = 0
        controls.turn = wish.turn
        guard wish.bowRudder else { return }
        // The paddler plants the bow rudder for a firm turn with some edge on.
        let side: Float = wish.turn < 0 || (wish.turn == 0 && wish.lean < 0) ? -1 : 1
        controls.turn = side * max(0.65, abs(wish.turn))
        if controls.edge == 0 { controls.edge = side * 0.02 }
    }

    private func support(_ wish: Wish, _ kayak: Kayak, _ controls: inout Controls) {
        guard wish.brace || wish.braceLeft || wish.braceRight else { return }
        controls.brace = true
        var side: Float = wish.lean != 0 ? wish.lean : wish.turn
        // With no side asked for, support the one that is dropping.
        if side == 0 { side = kayak.heel }
        if wish.braceLeft { side = -1 }
        if wish.braceRight { side = 1 }
        let amount = max(0.12, abs(controls.edge))
        controls.edge = side < 0 ? -amount : amount
        controls.turn = 0
        controls.drive = 0
        controls.slide = 0
    }

    private func help(_ assist: Settings.Assist, _ wish: Wish, _ kayak: Kayak, _ controls: inout Controls) {
        guard assist != .full, !controls.brace, !kayak.capsized else { return }
        let steady = assist == .steady
        controls.edge *= steady ? 0.7 : 1
        // A quick brace before the boat goes past the point of return.
        let falling = kayak.heel + kayak.spin.z * -0.35
        if abs(falling) > (steady ? 0.42 : 0.62), wish.lean * falling <= 0 {
            controls.brace = true
            controls.edge = falling > 0 ? 0.12 : -0.12
            return
        }
        // Turning on the move the paddler drops the outside edge, and the hull carves round.
        if wish.drive > 0, wish.lean == 0 { controls.edge -= controls.turn * 0.55 * min(1, max(0, kayak.speed)) }
        // Small corrections keep a straight course while nobody steers.
        if wish.drive != 0, wish.turn == 0, abs(kayak.speed) > 0.5 {
            controls.turn = max(-0.3, min(0.3, kayak.spin.y * (steady ? 1.6 : 0.8)))
        }
    }
}
