import EngineCore
import Foundation
import simd

/// Small things a paddler does with both hands on the paddle when there is time: shake a blade dry, look one over,
/// stretch the back, turn round for the way behind. One now and then, and never the same twice running.
struct Pastime {
    /// A moment of it, seen for the right side. Everything comes on top of the pose at rest.
    struct Key {
        /// Seconds since the last key.
        var after: Float
        /// The paddle's middle in metres, and its turn: the blade ahead or back about Y, up about Z.
        var shift = V3.zero
        var turn = V3.zero
        /// The trunk: back about X, to the left about Y, to the left side about Z.
        var seat = V3.zero
        /// The head: to the left and up.
        var gaze = SIMD2<Float>.zero
    }

    enum Kind {
        case shake, inspect, stretch, lookBack
        /// Said to somebody: the paddle lifted over the head, a blade held out to where the way goes, and the shaft
        /// knocked on the deck to be heard.
        case greet, point, knock

        /// What comes over somebody who is alone.
        static let idle = [shake, inspect, stretch, lookBack]

        var keys: [Key] {
            switch self {
            case .shake:
                let up = Key(
                    after: 1.0, shift: [-0.05, 0.13, -0.05], turn: [0, 0.10, 0.38], seat: [0.02, 0, 0.03],
                    gaze: [-0.42, 0.02])
                var held = up
                held.after = 0.85
                return [up, held, Key(after: 1.2)]
            case .inspect:
                let up = Key(
                    after: 1.3, shift: [-0.10, 0.12, -0.06], turn: [0.35, 0.42, 0.30], seat: [-0.05, 0.06, 0.02],
                    gaze: [-0.46, -0.05])
                var turned = up
                turned.after = 1.1
                turned.turn.x = -0.45
                turned.gaze = [-0.40, -0.12]
                var held = turned
                held.after = 0.9
                return [up, turned, held, Key(after: 1.4)]
            case .stretch:
                let out = Key(after: 1.7, shift: [0, 0.20, -0.24], seat: [-0.17, 0, 0], gaze: [0, -0.24])
                var held = out
                held.after = 1.2
                let tall = Key(after: 1.3, shift: [0, 0.05, 0.05], seat: [0.09, 0, 0], gaze: [0, 0.16])
                return [out, held, tall, Key(after: 1.3)]
            case .lookBack:
                let round = Key(
                    after: 1.5, shift: [-0.03, 0.03, 0.04], turn: [0, -0.24, 0], seat: [0.02, -0.40, 0.04],
                    gaze: [-0.95, 0.03])
                var held = round
                held.after = 1.3
                return [round, held, Key(after: 1.5)]
            case .greet:
                let up = Key(after: 0.95, shift: [0, 0.60, 0.06], turn: [0, 0, 0.24], seat: [0.06, 0, 0])
                var over = up
                (over.after, over.turn.z) = (0.42, -0.24)
                var back = up
                back.after = 0.42
                return [up, over, back, over, Key(after: 1.1)]
            case .point:
                let out = Key(
                    after: 1.0, shift: [-0.06, 0.22, -0.10], turn: [0, 0.95, 0.10], seat: [-0.04, 0.20, 0])
                var held = out
                (held.after, held.turn.z) = (1.6, 0.16)
                return [out, held, Key(after: 1.2)]
            case .knock:
                let up = Key(after: 0.5, shift: [0, 0.05, -0.05])
                let down = Key(after: 0.13, shift: [0, -0.07, -0.05])
                var again = up
                again.after = 0.22
                return [up, down, again, down, again, down, Key(after: 0.7)]
            }
        }
    }

    private var kind = Kind.stretch
    private var keys: [Key] = []
    private var mirrored = false
    private var clock: Float = 0
    private var wait: Float = 14
    private var seed = Seed(value: 41)
    /// What somebody else asked for, and to which side. It waits for free hands.
    private var asked: (kind: Kind, mirrored: Bool)?

    /// Nil while nothing is going on.
    private(set) var gaze: SIMD2<Float>?
    private(set) var seat = V3.zero
    private var shift = V3.zero
    private var turn = V3.zero

    /// The side whose blade is being shaken dry at this moment, and how hard, 0 to 1.
    var shaking: (side: Side, share: Float)? {
        let t = (clock - Self.shake.lowerBound) / (Self.shake.upperBound - Self.shake.lowerBound)
        guard !keys.isEmpty, kind == .shake, t > 0, t < 1 else { return nil }
        return (mirrored ? .left : .right, 1 - t)
    }

    /// Something asked for is still going on, or waits.
    var isSaying: Bool { asked != nil || !keys.isEmpty && !Kind.idle.contains(kind) }

    /// Does this next, for the right side or `mirrored`.
    mutating func ask(_ kind: Kind, mirrored: Bool) { asked = (kind, mirrored) }

    /// `free` says that the hands have nothing else to do.
    mutating func update(_ dt: Float, free: Bool) {
        if keys.isEmpty {
            // What was broken off fades out.
            let left = exp(-dt * 6)
            (seat, shift, turn) = (seat * left, shift * left, turn * left)
        }
        guard free else {
            wait = 12 + 12 * seed.next()
            keys = []
            gaze = nil
            return
        }
        if let asked {
            (kind, mirrored, keys, clock) = (asked.kind, asked.mirrored, asked.kind.keys, 0)
            self.asked = nil
        }
        if keys.isEmpty {
            wait -= dt
            guard wait < 0 else { return }
            let others = Kind.idle.filter { $0 != kind }
            kind = others[min(others.count - 1, Int(seed.next() * Float(others.count)))]
            keys = kind.keys
            mirrored = seed.next() < 0.5
            clock = 0
        }
        clock += dt
        guard let (from, to, share) = moment() else {
            keys = []
            gaze = nil
            wait = 20 + 20 * seed.next()
            return
        }
        let t = ease(share)
        shift = mix(from.shift, to.shift, t: t)
        turn = mix(from.turn, to.turn, t: t)
        seat = mix(from.seat, to.seat, t: t)
        if kind == .shake { turn.x += shaken }
        gaze = mix(from.gaze, to.gaze, t: ease(min(1, share * 1.4)))
        if mirrored {
            shift.x *= -1
            turn *= [1, -1, -1]
            seat *= [1, -1, -1]
            gaze?.x *= -1
        }
    }

    private func moment() -> (Key, Key, Float)? {
        var start: Float = 0
        var from = Key(after: 0)
        for key in keys {
            if clock < start + key.after { return (from, key, (clock - start) / key.after) }
            start += key.after
            from = key
        }
        return nil
    }

    private static let shake: ClosedRange<Float> = 0.95...1.70

    /// Three quick turns of the wrists that throw the drops off.
    private var shaken: Float {
        guard let share = shaking?.share else { return 0 }
        return 0.34 * sin((1 - share) * 6 * .pi) * share
    }

    func held(_ plan: PaddlePose, _ share: Float) -> PaddlePose {
        let turn = simd_quatf(vector: turn * share)
        return PaddlePose(
            centre: plan.centre + shift * share, axis: turn.act(plan.axis), face: turn.act(plan.face),
            gripShift: plan.gripShift)
    }
}
