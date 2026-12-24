import Foundation

/// Shows how to do the next thing, once, and drops the hint as soon as the player has done it.
struct HintCoach {
    private struct Lesson {
        let actions: [Action]
        let label: String
    }

    private static let lessons = [
        Lesson(actions: [.forward], label: "Paddle"),
        Lesson(actions: [.left, .right], label: "Turn"),
        Lesson(actions: [.leanLeft, .leanRight], label: "Lean into a turn"),
        Lesson(actions: [.camera], label: "Change the view"),
        Lesson(actions: [.brace], label: "Brace on the water"),
    ]

    private(set) var learned: Set<Action> = []
    private var clock: Float = 0
    private var practice: Float = 0

    mutating func used(_ action: Action) { learned.insert(action) }

    mutating func update(_ dt: Float, wish: Wish) {
        clock += dt
        // A single touch is not enough to have learned the stroke.
        if wish.drive > 0 { practice += dt }
        if practice > 3 { used(.forward) }
        if wish.turn != 0 { used(.left) }
        if wish.lean != 0 { used(.leanLeft) }
        if wish.brace || wish.braceLeft || wish.braceRight { used(.brace) }
    }

    /// The actions to show now and what they do together.
    func current(_ kayak: Kayak, known: Set<Action>, mode: Settings.ControlMode) -> [([Action], String)] {
        if kayak.capsized, mode == .advanced {
            return [
                ([.placeSupport], "Hold to roll up"), ([.placeWide, .placeSupport], "C to C roll"),
                ([.exit], "Leave the boat"),
            ]
        }
        if kayak.capsized { return [([.brace], "Hold to roll up"), ([.exit], "Leave the boat")] }
        if kayak.crew == .aboard, kayak.bilge.litres > 0 {
            return [
                ([], kayak.bilge.isPumping ? "Pumping out the cockpit" : "Stop paddling to pump out the cockpit")
            ]
        }
        if mode == .advanced {
            guard clock > 2, clock < 40 else { return [] }
            return [
                ([.pullLeft, .pullRight], "Pull"), ([.pushLeft, .pushRight], "Push"),
                ([.sideLeft, .sideRight], "Sideways"),
                ([.placeAhead, .placeBehind, .placeWide, .placeSupport], "Bow, stern, far out, lean on it"),
            ]
        }
        guard clock > 2, let next = Self.lessons.first(where: { !known.contains($0.actions[0]) }) else {
            return []
        }
        return [(next.actions, next.label)]
    }
}
