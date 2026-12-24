import EngineCore
import Foundation

/// What two hands ask for when the player calls every stroke. A row says what the blade does, a place says where.
struct DirectWish: Equatable {
    enum Row: Int, CaseIterable { case pull, push, side }

    /// Pull left and right, push left and right, sideways left and right: 0 to 1.
    var calls = SIMD8<Float>.zero
    var ahead = false
    var behind = false
    var wide = false
    var support = false
    var edge: Float = 0
    var pitch: Float = 0
    var roll = false
    var exit = false
    var sprint = false

    subscript(row: Row, side: Side) -> Float {
        get { calls[row.rawValue * 2 + side.rawValue] }
        set { calls[row.rawValue * 2 + side.rawValue] = newValue }
    }

    func joined(_ other: DirectWish) -> DirectWish {
        var all = self
        all.calls = pointwiseMax(calls, other.calls)
        all.ahead = ahead || other.ahead
        all.behind = behind || other.behind
        all.wide = wide || other.wide
        all.support = support || other.support
        all.edge = abs(other.edge) > abs(edge) ? other.edge : edge
        all.pitch = abs(other.pitch) > abs(pitch) ? other.pitch : pitch
        all.roll = roll || other.roll
        all.exit = exit || other.exit
        all.sprint = sprint || other.sprint
        return all
    }
}

/// The advanced controls. One press is one stroke on that side. Held past its end, a forward stroke trails into a
/// rudder and a draw goes on. Let go in the middle, and the blade slices out. Both sides held keep up a rhythm.
struct StrokeBoard {
    private struct Call: Equatable {
        var row: DirectWish.Row
        var side: Side
        var stroke: Paddler.Stroke
    }

    /// A press shorter than this asks for the whole stroke.
    private static let tap: Float = 0.24
    /// How long a call waits for the stroke before it to end.
    private static let patience: Float = 1.1

    private var active: Call?
    private var next: Call?
    private var waited: Float = 0
    private var age: Float = 0
    /// The key was let go early, so the stroke finishes by itself.
    private var tapped = false
    /// The paddler has taken up the call, and at what count of strokes it was made.
    private var begun = false
    private var count = 0
    private var before = DirectWish()
    private var edge: Float = 0
    private var pitch: Float = 0
    var skeg = false
    /// How hard a key pulls, 0.3 to 1. A trigger goes by how far it is drawn.
    var effort: Float = 0.62
    /// 0 for a low, relaxed forward stroke, 1 for a high one close to the hull.
    var steepness: Float = 0.2

    mutating func update(_ dt: Float, _ wish: DirectWish, kayak: Kayak, assist: Settings.Assist) -> Controls {
        edge += (wish.edge - edge) * (1 - exp(-dt * 5))
        if abs(edge) < 0.01, wish.edge == 0 { edge = 0 }
        pitch += (wish.pitch - pitch) * (1 - exp(-dt * 7))
        var controls = Controls()
        controls.direct = true
        controls.edge = edge
        controls.pitch = pitch
        controls.steepness = steepness
        controls.skeg = skeg ? 1 : 0
        controls.assist = assist.amount
        controls.rollStyle = wish.wide ? .cToC : .sweep
        controls.roll = wish.roll || kayak.capsized && wish.support
        defer { before = wish }
        guard !kayak.capsized else {
            controls.exit = wish.exit
            (active, next) = (nil, nil)
            return controls
        }
        listen(dt, wish, kayak)
        follow(dt, wish, kayak)
        guard let active else { return controls }
        let drawn = wish[active.row, active.side]
        let power = wish.sprint ? 1 : drawn > 0 && drawn < 0.99 ? 0.3 + 0.7 * drawn : effort
        controls.order = StrokeOrder(choice: StrokeChoice(active.stroke, active.side), power: power)
        controls.sprint = power > 0.95
        return controls
    }

    /// Notes every fresh press.
    private mutating func listen(_ dt: Float, _ wish: DirectWish, _ kayak: Kayak) {
        waited += dt
        for row in DirectWish.Row.allCases {
            for side in Side.allCases where wish[row, side] > 0.25 && before[row, side] <= 0.25 {
                next = Call(row: row, side: side, stroke: Self.stroke(row, side, wish, kayak))
                waited = 0
            }
        }
        if let call = next, waited > Self.patience, wish[call.row, call.side] <= 0.25 { next = nil }
    }

    private mutating func follow(_ dt: Float, _ wish: DirectWish, _ kayak: Kayak) {
        age += dt
        let paddler = kayak.paddler
        if let call = active {
            let held = wish[call.row, call.side] > 0.25
            if paddler.stroke == call.stroke, paddler.side == call.side, paddler.strokes != count || age > 0.05 {
                begun = true
            }
            let pulled = paddler.pulled
            let through = begun && (pulled.map { $0 >= 1 } ?? (age > 0.7))
            if !held, !tapped, age < Self.tap { tapped = true }
            if let after = next, through || !held && !tapped || pulled == nil && begun {
                start(after, paddler)
            } else if held, through, wish[call.row, call.side.other] > 0.25, call.row != .side {
                start(Call(row: call.row, side: call.side.other, stroke: call.stroke), paddler)
            } else if held, through, call.row == .pull, pulled != nil, !wish.ahead {
                active = Call(row: .pull, side: call.side, stroke: .sternRudder)
            } else if !held, !tapped || through {
                active = nil
            } else if held, through, call.row == .push || wish.ahead, pulled != nil {
                active = nil
            }
        } else if let after = next {
            start(after, paddler)
        }
    }

    private mutating func start(_ call: Call, _ paddler: Paddler) {
        active = call
        next = nil
        age = 0
        tapped = false
        begun = false
        count = paddler.strokes
    }

    /// The table of all strokes: the row under the finger, and where the other hand says the blade should go.
    static func stroke(_ row: DirectWish.Row, _ side: Side, _ wish: DirectWish, _ kayak: Kayak) -> Paddler.Stroke {
        let moving = abs(kayak.speed) > 0.9
        let still = wish.ahead && wish.behind
        switch row {
        case .pull:
            if wish.support { return wish.wide ? .scullingBrace : .highBrace }
            if wish.wide { return .sweep }
            return still ? .forward : wish.ahead ? .bowSweep : wish.behind ? .sternSweep : .forward
        case .push:
            if wish.support { return wish.wide && moving ? .lowBraceTurn : .lowBrace }
            if wish.wide { return .reverseSweep }
            if still { return .holdWater }
            if wish.ahead { return .reverseBowSweep }
            return wish.behind ? .reverseSternSweep : kayak.speed > 0.6 ? .stop : .reverse
        case .side:
            if wish.support { return wish.wide ? .scullingPry : .scullingDraw }
            if wish.wide { return .pry }
            if still { return .hangingDraw }
            if wish.ahead { return moving ? .bowRudder : .bowDraw }
            return wish.behind ? .sternRudder : moving ? .hangingDraw : .draw
        }
    }
}
