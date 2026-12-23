import Foundation

/// Which stroke the paddler takes next for what the player asks.
struct StrokeChoice: Equatable {
    var stroke: Paddler.Stroke
    var side: Side

    init(_ stroke: Paddler.Stroke, _ side: Side) {
        self.stroke = stroke
        self.side = side
    }

    /// `last` is the side of the latest stroke, `heel` in radians to the right. Nil means rest.
    static func next(
        _ controls: Controls, speed: Float, heel: Float, after last: Side, during current: Paddler.Stroke
    )
        -> StrokeChoice?
    {
        if controls.brace {
            if abs(controls.slide) > 0.2 { return .init(.scullingDraw, controls.slide > 0 ? .right : .left) }
            if abs(controls.turn) > 0.3, speed > 0.9 {
                return .init(.lowBraceTurn, controls.turn > 0 ? .right : .left)
            }
            let lean = controls.edge != 0 ? controls.edge : heel * 3
            let side: Side = lean < -0.1 ? .left : lean > 0.1 ? .right : last
            // Once sculling, a small roll back does not stop it.
            let low: Float = current == .scullingBrace ? 0.08 : 0.22
            if abs(controls.edge) > 0.5, abs(heel) > low { return .init(.scullingBrace, side) }
            return .init(abs(controls.edge) > 0.5 ? .highBrace : .lowBrace, side)
        }
        if controls.rudder, speed > 0.4 {
            if controls.edge != 0 && abs(controls.turn) > 0.6 {
                return .init(.bowRudder, controls.turn > 0 ? .right : .left)
            }
            // With no turn asked the blade trails from the stroke it just made.
            let side: Side = controls.turn > 0.05 ? .right : controls.turn < -0.05 ? .left : last
            return .init(.sternRudder, side)
        }
        if abs(controls.slide) > 0.2 { return .init(.draw, controls.slide > 0 ? .right : .left) }
        let next = last.other
        // The outside blade sweeps wide to turn. Turning right sweeps on the left.
        let outside: Side = controls.turn > 0 ? .left : .right
        if controls.drive > 0.1 {
            // A stroke on the inside would undo a firm turn, so the sweeps follow one another.
            if abs(controls.turn) > 0.6 { return .init(.sweep, outside) }
            return .init(abs(controls.turn) > 0.35 && next == outside ? .sweep : .forward, next)
        }
        if controls.drive < -0.1 {
            if speed > 0.6 { return .init(.stop, next) }
            return .init(abs(controls.turn) > 0.35 && next != outside ? .reverseSweep : .reverse, next)
        }
        if abs(controls.turn) > 0.1 {
            // Forward sweep outside, reverse sweep inside: the boat spins on the spot.
            return .init(next == outside ? .sweep : .reverseSweep, next)
        }
        return nil
    }
}
