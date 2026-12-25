import Foundation

/// Shows how to do the next thing, one at a time, and drops it once the player has done it three times.
struct HintCoach {
    private struct Lesson {
        /// The first of them stands for all.
        let actions: [Action]
        let label: String
    }

    private static let simple = [
        Lesson(actions: [.forward], label: "Paddle"),
        Lesson(actions: [.left, .right], label: "Turn"),
        Lesson(actions: [.leanLeft, .leanRight], label: "Lean into a turn"),
        Lesson(actions: [.camera], label: "Change the view, or hold to film"),
        Lesson(actions: [.brace], label: "Brace on the water"),
    ]
    private static let full = [
        Lesson(actions: [.pullLeft, .pullRight], label: "Pull, left and right in turn"),
        Lesson(actions: [.pushLeft, .pushRight], label: "Push to stop or go back"),
        Lesson(actions: [.sideLeft, .sideRight], label: "Pull the boat sideways"),
        Lesson(actions: [.placeWide], label: "Hold for a wide stroke that turns"),
        Lesson(actions: [.placeAhead, .placeBehind], label: "Hold to put the blade at bow or stern"),
        Lesson(actions: [.placeSupport], label: "Hold to lean on the blade"),
    ]
    private static let enough = 3

    private(set) var learned: Set<Action> = []
    private var uses: [Action: Int] = [:]
    private var doing: Set<Action> = []
    private var clock: Float = 0

    mutating func used(_ action: Action) {
        uses[action, default: 0] += 1
        if uses[action, default: 0] >= Self.enough { learned.insert(action) }
    }

    /// Holding on counts again every second and a half.
    mutating func update(_ dt: Float, _ now: Set<Action>) {
        let beat = Int((clock + dt) / 1.5) > Int(clock / 1.5)
        clock += dt
        for action in now where beat || !doing.contains(action) { used(action) }
        doing = now
    }

    /// The actions to show now and what they do together.
    func current(_ kayak: Kayak, known: Set<Action>, mode: Settings.ControlMode) -> [([Action], String)] {
        if kayak.capsized, mode == .advanced {
            return [
                ([.placeSupport], "Hold to roll up"), ([.placeWide, .placeSupport], "Roll the wide way"),
                ([.exit], "Leave the boat"),
            ]
        }
        if kayak.capsized { return [([.brace], "Hold to roll up"), ([.exit], "Leave the boat")] }
        if kayak.crew == .aboard, kayak.bilge.litres > 0 {
            return [
                ([], kayak.bilge.isPumping ? "Pumping out the cockpit" : "Stop paddling to pump out the cockpit")
            ]
        }
        let lessons = mode == .advanced ? Self.full : Self.simple
        guard clock > 2, let next = lessons.first(where: { !known.contains($0.actions[0]) }) else { return [] }
        return [(next.actions, next.label)]
    }
}

extension Wish {
    /// What the hands do, named by the first action of each pair.
    var actions: Set<Action> {
        var all: Set<Action> = []
        if drive > 0 { all.insert(.forward) }
        if turn != 0 { all.insert(.left) }
        if lean != 0 { all.insert(.leanLeft) }
        if brace || braceLeft || braceRight { all.insert(.brace) }
        return all
    }
}

extension DirectWish {
    var actions: Set<Action> {
        var all: Set<Action> = []
        for (row, action) in [(Row.pull, Action.pullLeft), (.push, .pushLeft), (.side, .sideLeft)]
        where max(self[row, .left], self[row, .right]) > 0.25 { all.insert(action) }
        if wide { all.insert(.placeWide) }
        if ahead || behind { all.insert(.placeAhead) }
        if support { all.insert(.placeSupport) }
        return all
    }
}
