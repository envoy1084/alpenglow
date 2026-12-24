/// Works out from keys, mouse buttons and the controller how strongly each action is asked for, and keeps on what the
/// player set to stay on after one press.
struct ActionReader {
    private var hands: [Action: Float] = [:]
    private var pad: [Action: Float] = [:]
    private var before: Set<Action> = []
    private var latched: Set<Action> = []

    /// Actions that end each other when they stay on by themselves.
    private static let opposites: [Set<Action>] = [
        [.forward, .back], [.leanLeft, .leanRight], [.sternRudder, .bowRudder],
        [.brace, .braceLeft, .braceRight], [.edgeLeft, .edgeRight],
    ]

    private static func hold(_ action: Action, _ feel: Settings.Hands) -> Settings.Hands.Hold {
        switch action {
        case .leanLeft, .leanRight, .edgeLeft, .edgeRight: feel.lean
        case .sprint: feel.sprint
        case .sternRudder, .bowRudder: feel.rudder
        case .brace, .braceLeft, .braceRight, .placeSupport: feel.brace
        case .forward, .back: feel.paddle
        default: .hold
        }
    }

    /// `down` tells of keys and mouse buttons.
    mutating func read(
        _ down: (Trigger) -> Bool, _ reading: PadReading, _ bindings: Bindings, _ feel: Settings.Hands
    ) {
        let reading = reading.shaped(feel)
        var held: Set<Action> = []
        for action in bindings.actions {
            var amounts: [Bindings.Device: Float] = [:]
            amounts[.hands] = bindings.triggers(action, .hands).contains(where: down) ? 1 : 0
            amounts[.pad] =
                bindings.triggers(action, .pad).map { trigger -> Float in
                    guard case .pad(let part) = trigger else { return 0 }
                    // Steering tips the stick a little forward as well. That is not yet a wish to paddle.
                    let least: Float = action == .forward || action == .back ? part.isStick ? 0.25 : 0 : 0
                    return reading[part] > least ? reading[part] : 0
                }.max() ?? 0
            let strongest = max(amounts[.hands]!, amounts[.pad]!)
            if strongest > 0.5 { held.insert(action) }
            guard Self.hold(action, feel) == .toggle else {
                latched.remove(action)
                (hands[action], pad[action]) = (amounts[.hands], amounts[.pad])
                continue
            }
            if held.contains(action), !before.contains(action) { flip(action) }
            (hands[action], pad[action]) = (latched.contains(action) ? 1 : 0, 0)
        }
        for action in latched { hands[action] = 1 }
        for action in bindings.actions where Self.hold(action, feel) == .toggle && !latched.contains(action) {
            hands[action] = 0
        }
        before = held
    }

    private mutating func flip(_ action: Action) {
        guard latched.remove(action) == nil else { return }
        for group in Self.opposites where group.contains(action) {
            // Asking for the other way first ends this one. A second press then starts it.
            let others = latched.intersection(group)
            guard others.isEmpty else { return latched.subtract(others) }
        }
        latched.insert(action)
    }

    /// Lets go of everything, as when a menu opens.
    mutating func release() { self = ActionReader() }

    subscript(action: Action) -> Float { max(hands[action] ?? 0, pad[action] ?? 0) }
    subscript(action: Action, device: Bindings.Device) -> Float {
        (device == .hands ? hands : pad)[action] ?? 0
    }

    func axis(_ more: Action, _ less: Action) -> Float { self[more] - self[less] }
    func axis(_ more: Action, _ less: Action, _ device: Bindings.Device) -> Float {
        self[more, device] - self[less, device]
    }
    func on(_ action: Action) -> Bool { self[action] > 0.5 }
}

extension Wish {
    init(_ actions: ActionReader) {
        drive = actions.axis(.forward, .back)
        turn = actions.axis(.right, .left)
        lean = actions.axis(.leanRight, .leanLeft)
        slide = actions.axis(.drawRight, .drawLeft)
        sternRudder = actions.on(.sternRudder)
        bowRudder = actions.on(.bowRudder)
        brace = actions.on(.brace)
        braceLeft = actions.on(.braceLeft)
        braceRight = actions.on(.braceRight)
        // A controller has no button to spare for the roll. Both leans at once are it.
        roll = actions.on(.roll) || (actions[.leanLeft, .pad] > 0.5 && actions[.leanRight, .pad] > 0.5)
        exit = actions.on(.exit)
        sprint = actions.on(.sprint)
    }
}

extension DirectWish {
    init(_ actions: ActionReader) {
        self.init()
        let rows: [(Row, left: Action, right: Action)] = [
            (.pull, .pullLeft, .pullRight), (.push, .pushLeft, .pushRight), (.side, .sideLeft, .sideRight),
        ]
        for (row, left, right) in rows {
            // A controller has no room for a third row, so a held button turns its first one sideways.
            let row = row == .pull && actions.on(.sideways) ? .side : row
            self[row, .left] = max(self[row, .left], actions[left])
            self[row, .right] = max(self[row, .right], actions[right])
        }
        ahead = actions[.placeAhead] > 0.4
        behind = actions[.placeBehind] > 0.4
        wide = actions.on(.placeWide)
        support = actions.on(.placeSupport)
        edge = actions.axis(.edgeRight, .edgeLeft)
        pitch = actions.axis(.openBlade, .closeBlade)
        roll = actions.on(.roll)
        exit = actions.on(.exit)
    }
}
