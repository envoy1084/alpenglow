import EngineMac

/// Everything a key can do on the water.
enum Action: String, CaseIterable, Codable {
    case forward, back, left, right, leanLeft, leanRight, drawLeft, drawRight
    case sternRudder, bowRudder, brace, braceLeft, braceRight, roll, exit, sprint, skeg
    case lookLeft, lookRight, lookUp, lookDown, ahead, camera, photo, readouts, restart

    enum Group: String, CaseIterable {
        case paddling = "Paddling"
        case steering = "Balance and steering"
        case view = "View"
    }

    var group: Group {
        switch self {
        case .forward, .back, .left, .right, .drawLeft, .drawRight, .sprint: .paddling
        case .leanLeft, .leanRight, .sternRudder, .bowRudder, .brace, .braceLeft, .braceRight, .roll, .exit, .skeg:
            .steering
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

/// Which key does what. Every action always has exactly one key.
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

    func action(_ key: Key) -> Action? { Action.allCases.first { self[$0] == key } }

    /// If another action already uses the key, the two trade places.
    mutating func bind(_ action: Action, to key: Key) {
        if let other = self.action(key) { keys[other] = self[action] }
        keys[action] = key
    }
}
