import EngineMac

/// Everything a key can do on the water.
enum Action: String, CaseIterable, Codable {
    case forward, back, left, right, leanLeft, leanRight, drawLeft, drawRight
    case sternRudder, bowRudder, brace, braceLeft, braceRight, roll, exit, sprint, skeg
    /// One hand on the strokes, the other on where the blade goes. Only in advanced controls.
    case pullLeft, pullRight, pushLeft, pushRight, sideLeft, sideRight
    case placeAhead, placeBehind, placeWide, placeSupport
    case edgeLeft, edgeRight, openBlade, closeBlade, harder, easier, shaft
    case lookLeft, lookRight, lookUp, lookDown, ahead, camera, photo, readouts, restart

    enum Group: String, CaseIterable {
        case paddling = "Paddling"
        case steering = "Balance and steering"
        case strokes = "Strokes"
        case blade = "Where the blade goes"
        case view = "View"
    }

    /// The controls an action belongs to. Nil belongs to both, so its key is taken in both.
    var mode: Settings.ControlMode? {
        switch self {
        case .forward, .back, .left, .right, .leanLeft, .leanRight, .drawLeft, .drawRight, .sternRudder,
            .bowRudder,
            .brace, .braceLeft, .braceRight, .sprint, .lookLeft, .lookRight, .lookUp, .lookDown:
            .simple
        case .pullLeft, .pullRight, .pushLeft, .pushRight, .sideLeft, .sideRight, .placeAhead, .placeBehind,
            .placeWide, .placeSupport, .edgeLeft, .edgeRight, .openBlade, .closeBlade, .harder, .easier, .shaft:
            .advanced
        default: nil
        }
    }

    var group: Group {
        switch self {
        case .forward, .back, .left, .right, .drawLeft, .drawRight, .sprint: .paddling
        case .leanLeft, .leanRight, .sternRudder, .bowRudder, .brace, .braceLeft, .braceRight, .roll, .exit, .skeg:
            .steering
        case .pullLeft, .pullRight, .pushLeft, .pushRight, .sideLeft, .sideRight, .harder, .easier, .shaft:
            .strokes
        case .placeAhead, .placeBehind, .placeWide, .placeSupport, .edgeLeft, .edgeRight, .openBlade, .closeBlade:
            .blade
        default: .view
        }
    }

    var title: String {
        switch self {
        case .forward: "Paddle forward"
        case .back: "Paddle back"
        case .left: "Turn left"
        case .right: "Turn right"
        case .leanLeft: "Lean left"
        case .leanRight: "Lean right"
        case .drawLeft: "Draw left"
        case .drawRight: "Draw right"
        case .sternRudder: "Stern rudder"
        case .bowRudder: "Bow rudder"
        case .brace: "Brace"
        case .braceLeft: "Brace left"
        case .braceRight: "Brace right"
        case .roll: "Roll up (hold)"
        case .exit: "Leave the boat"
        case .sprint: "Paddle hard"
        case .skeg: "Skeg up or down"
        case .pullLeft: "Pull left"
        case .pullRight: "Pull right"
        case .pushLeft: "Push left"
        case .pushRight: "Push right"
        case .sideLeft: "Sideways left"
        case .sideRight: "Sideways right"
        case .placeAhead: "Blade at the bow"
        case .placeBehind: "Blade at the stern"
        case .placeWide: "Blade far out"
        case .placeSupport: "Lean on the blade"
        case .edgeLeft: "Edge left"
        case .edgeRight: "Edge right"
        case .openBlade: "Open the blade"
        case .closeBlade: "Close the blade"
        case .harder: "Pull harder"
        case .easier: "Pull easier"
        case .shaft: "Low or high shaft"
        case .lookLeft: "Look left"
        case .lookRight: "Look right"
        case .lookUp: "Look up"
        case .lookDown: "Look down"
        case .ahead: "Look ahead"
        case .camera: "Change camera"
        case .photo: "Photo mode"
        case .readouts: "Show readouts"
        case .restart: "Start again (hold)"
        }
    }

    var usualKey: Key {
        switch self {
        case .forward: .w
        case .back: .s
        case .left: .a
        case .right: .d
        case .leanLeft: .q
        case .leanRight: .e
        case .drawLeft: .z
        case .drawRight: .c
        case .sternRudder: .f
        case .bowRudder: .g
        case .brace: .space
        case .braceLeft: .one
        case .braceRight: .three
        case .roll: .t
        case .exit: .b
        case .sprint: .shift
        case .skeg: .x
        case .pullLeft: .q
        case .pullRight: .e
        case .pushLeft: .a
        case .pushRight: .d
        case .sideLeft: .z
        case .sideRight: .c
        case .placeAhead: .w
        case .placeBehind: .s
        case .placeWide: .shift
        case .placeSupport: .space
        case .edgeLeft: .left
        case .edgeRight: .right
        case .openBlade: .up
        case .closeBlade: .down
        case .harder: .two
        case .easier: .one
        case .shaft: .g
        case .lookLeft: .left
        case .lookRight: .right
        case .lookUp: .up
        case .lookDown: .down
        case .ahead: .tab
        case .camera: .v
        case .photo: .p
        case .readouts: .h
        case .restart: .r
        }
    }
}

/// Which key does what. Every action always has exactly one key. Simple and advanced controls may share keys.
struct Bindings: Codable, Equatable {
    private var keys: [Action: Key]

    init() { keys = Dictionary(uniqueKeysWithValues: Action.allCases.map { ($0, $0.usualKey) }) }

    init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.singleValueContainer().decode([String: UInt16].self)
        for (name, code) in saved {
            if let action = Action(rawValue: name), let key = Key(rawValue: code) { keys[action] = key }
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(Dictionary(uniqueKeysWithValues: keys.map { ($0.key.rawValue, $0.value.rawValue) }))
    }

    subscript(action: Action) -> Key { keys[action] ?? action.usualKey }

    /// What a key does in one of the two kinds of controls.
    func action(_ key: Key, in mode: Settings.ControlMode) -> Action? {
        Action.allCases.first { self[$0] == key && ($0.mode ?? mode) == mode }
    }

    /// Actions that hear the key at the same time as this one trade places with it. The other controls keep theirs.
    mutating func bind(_ action: Action, to key: Key) {
        let old = self[action]
        for other in Action.allCases
        where other != action && self[other] == key
            && (other.mode == nil || action.mode == nil || other.mode == action.mode)
        {
            keys[other] = old
        }
        keys[action] = key
    }
}
