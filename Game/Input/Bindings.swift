import EngineMac

/// Which key, mouse button or part of the controller does what in one kind of controls. Every action has two places for
/// keys and mouse and two for the controller, and always keeps at least one key.
struct Bindings: Equatable {
    enum Device: String, CaseIterable, Codable { case hands, pad }

    static let places = 2

    /// What came of giving an action a new trigger.
    enum Outcome: Equatable {
        case bound
        /// The other action had it and took the old one in return.
        case swapped(Action)
        /// The other action has nothing else to go by.
        case needed(Action)
        case reserved
    }

    let mode: Settings.ControlMode
    private var hands: [Action: [Trigger?]]
    private var pad: [Action: [Trigger?]]

    init(_ mode: Settings.ControlMode, _ layout: Layout = .both) {
        self.mode = mode
        let actions = Action.all(in: mode)
        hands = Dictionary(uniqueKeysWithValues: actions.map { ($0, layout.hands($0, mode)) })
        pad = Dictionary(uniqueKeysWithValues: actions.map { ($0, Layout.pad($0, mode)) })
    }

    var actions: [Action] { Action.all(in: mode) }

    /// The ready made set these keys are, if nobody changed one.
    var layout: Layout? { Layout.allCases.first { Bindings(mode, $0).hands == hands } }

    subscript(action: Action, device: Device) -> [Trigger?] {
        (device == .hands ? hands : pad)[action] ?? [nil, nil]
    }

    func triggers(_ action: Action, _ device: Device) -> [Trigger] { self[action, device].compactMap { $0 } }

    /// Photo mode and leaving the boat share a button: one works upright, the other upside down.
    func actions(_ trigger: Trigger) -> [Action] {
        actions.filter { self[$0, trigger.isPad ? .pad : .hands].contains(trigger) }
    }

    /// Whether losing one key would leave the action without any.
    private func isLast(_ action: Action) -> Bool { !action.isExtra && triggers(action, .hands).count == 1 }

    private static func mayShare(_ a: Action, _ b: Action) -> Bool { Set([a, b]) == [.photo, .exit] }

    private mutating func put(_ trigger: Trigger?, _ action: Action, _ place: Int) {
        if trigger?.isPad ?? false {
            pad[action, default: [nil, nil]][place] = trigger
        } else {
            hands[action, default: [nil, nil]][place] = trigger
        }
    }

    mutating func bind(_ action: Action, place: Int, to trigger: Trigger) -> Outcome {
        guard !Trigger.reserved.contains(trigger) else { return .reserved }
        let device: Device = trigger.isPad ? .pad : .hands
        let old = self[action, device][place]
        guard old != trigger else { return .bound }
        // The same key twice on one action says nothing. It moves here.
        if let twin = self[action, device].firstIndex(of: trigger) {
            set(old, action, device, twin)
            put(trigger, action, place)
            return .bound
        }
        guard let other = actions(trigger).first(where: { !Self.mayShare($0, action) }) else {
            put(trigger, action, place)
            return .bound
        }
        let theirs = self[other, device].firstIndex(of: trigger)!
        if old == nil, device == .hands, isLast(other) { return .needed(other) }
        set(old, other, device, theirs)
        put(trigger, action, place)
        return .swapped(other)
    }

    private mutating func set(_ trigger: Trigger?, _ action: Action, _ device: Device, _ place: Int) {
        if device == .pad {
            pad[action, default: [nil, nil]][place] = trigger
        } else {
            hands[action, default: [nil, nil]][place] = trigger
        }
    }

    /// Empties one place. The last key of an action stays.
    @discardableResult
    mutating func clear(_ action: Action, _ device: Device, place: Int) -> Bool {
        guard self[action, device][place] != nil, device == .pad || !isLast(action) else { return false }
        set(nil, action, device, place)
        return true
    }

    mutating func reset(_ action: Action, _ device: Device, to layout: Layout = .both) {
        for place in 0..<Self.places {
            let usual = (device == .pad ? Layout.pad(action, mode) : layout.hands(action, mode))[place]
            if let usual { _ = bind(action, place: place, to: usual) } else { clear(action, device, place: place) }
        }
    }

    mutating func reset(_ device: Device, to layout: Layout = .both) {
        let fresh = Bindings(mode, layout)
        if device == .pad { pad = fresh.pad } else { hands = fresh.hands }
    }
}

/// The keys of both kinds of controls. Each has its own set, so one key may do two things.
struct BindingSets: Equatable {
    private var simple = Bindings(.simple)
    private var advanced = Bindings(.advanced)

    subscript(mode: Settings.ControlMode) -> Bindings {
        get { mode == .simple ? simple : advanced }
        set { if mode == .simple { simple = newValue } else { advanced = newValue } }
    }

    /// Reads the file of an earlier version, which held one key for each action.
    init(oldKeys: [String: UInt16]) {
        for mode in Settings.ControlMode.allCases {
            for action in self[mode].actions {
                guard let key = oldKeys[action.rawValue].flatMap(Key.init(rawValue:)) else { continue }
                _ = self[mode].bind(action, place: 0, to: .key(key))
            }
        }
    }

    init() {}
}

extension BindingSets: Codable {
    private typealias Saved = [String: [String: [String: [String?]]]]

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        if let old = try? box.decode([String: UInt16].self) {
            self.init(oldKeys: old)
            return
        }
        self.init()
        let saved = try box.decode(Saved.self)
        for mode in Settings.ControlMode.allCases {
            for device in Bindings.Device.allCases {
                self[mode].read(saved[mode.rawValue]?[device.rawValue] ?? [:], device)
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(
            Saved(
                uniqueKeysWithValues: Settings.ControlMode.allCases.map { mode in
                    let devices = Bindings.Device.allCases.map { ($0.rawValue, self[mode].named($0)) }
                    return (mode.rawValue, Dictionary(uniqueKeysWithValues: devices))
                }))
    }
}

extension Bindings {
    fileprivate func named(_ device: Device) -> [String: [String?]] {
        Dictionary(uniqueKeysWithValues: actions.map { ($0.rawValue, self[$0, device].map { $0?.name }) })
    }

    /// Takes a saved list. What a file edited by hand gets wrong, it does not take.
    fileprivate mutating func read(_ list: [String: [String?]], _ device: Device) {
        var taken = self
        for action in actions {
            guard let names = list[action.rawValue] else { continue }
            let triggers = (0..<Self.places).map { place -> Trigger? in
                guard place < names.count, let trigger = names[place].flatMap(Trigger.init(name:)),
                    trigger.isPad == (device == .pad), !Trigger.reserved.contains(trigger)
                else { return nil }
                return trigger
            }
            if device == .hands, !action.isExtra, triggers.allSatisfy({ $0 == nil }) { continue }
            for place in 0..<Self.places { taken.set(triggers[place], action, device, place) }
        }
        // Two actions on one key would work, but nobody could tell why the boat does both.
        let all = taken.actions.flatMap { action in taken.triggers(action, device).map { ($0, action) } }
        let twice = Dictionary(grouping: all, by: \.0).values.contains { users in
            users.count > 1 && !(users.count == 2 && Self.mayShare(users[0].1, users[1].1))
        }
        if !twice { self = taken }
    }
}
