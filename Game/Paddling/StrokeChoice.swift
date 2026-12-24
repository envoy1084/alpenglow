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
            // The brace itself rocks the boat a little. Only a real lean calls for the other side.
            let enough: Float = current == .lowBrace && controls.edge == 0 ? 0.35 : 0.1
            let side: Side = lean < -enough ? .left : lean > enough ? .right : last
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

extension Paddler {
    /// Where the eyes go before the boat does, in radians to the left: over to the blade in a draw, into a turn.
    var glance: Float {
        let left = -side.sign
        return switch stroke {
        case .draw, .bowDraw, .hangingDraw, .scullingDraw: 0.62 * left
        case .pry, .scullingPry: -0.40 * left
        case .bowRudder, .lowBraceTurn: 0.38 * left
        case .sweep, .bowSweep, .sternSweep: -0.24 * left
        case .reverseSweep, .reverseBowSweep, .reverseSternSweep: 0.30 * left
        case .reverse: 0.34 * left
        case .highBrace, .lowBrace, .scullingBrace: 0.22 * left
        default: 0
        }
    }

    /// What a paddler would call the stroke, with its side. Nil at rest.
    var call: String? {
        let name: String
        switch stroke {
        case .rest, .swim: return nil
        case .capsized: return "Upside down"
        case .roll: return roll?.style == .cToC ? "C to C roll" : "Screw roll"
        case .forward: name = "Forward stroke"
        case .reverse: name = "Reverse stroke"
        case .stop: name = "Stopping stroke"
        case .holdWater: name = "Holding water"
        case .sweep: name = "Forward sweep"
        case .reverseSweep: name = "Reverse sweep"
        case .bowSweep: name = "Bow sweep"
        case .sternSweep: name = "Stern sweep"
        case .reverseBowSweep: name = "Reverse bow sweep"
        case .reverseSternSweep: name = "Reverse stern sweep"
        case .draw: name = "Draw"
        case .bowDraw: name = "Bow draw"
        case .hangingDraw: name = "Hanging draw"
        case .scullingDraw: name = "Sculling draw"
        case .pry: name = "Pry"
        case .scullingPry: name = "Sculling pry"
        case .sternRudder: name = "Stern rudder"
        case .bowRudder: name = "Bow rudder"
        case .lowBrace: name = "Low brace"
        case .highBrace: name = "High brace"
        case .lowBraceTurn: name = "Low brace turn"
        case .scullingBrace: name = "Sculling brace"
        }
        return "\(name), \(side == .left ? "left" : "right")"
    }
}
