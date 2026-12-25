import EngineMac

/// Ready made sets of keys.
enum Layout: String, CaseIterable, Codable {
    /// The usual one, for two hands.
    case both
    /// Everything on the left of the keyboard, or on the right, so that one hand reaches it all.
    case leftHand, rightHand

    func hands(_ action: Action, _ mode: Settings.ControlMode) -> [Trigger?] {
        let usual = Self.both(action, mode)
        switch (self, mode) {
        case (.both, _): return [usual.map(Trigger.key), Self.second(action)]
        case (.leftHand, .simple): return [(Self.left[action] ?? usual).map(Trigger.key), nil]
        case (.rightHand, .simple): return [(Self.right[action] ?? usual).map(Trigger.key), nil]
        case (.leftHand, .advanced): return [(Self.advancedLeft[action] ?? usual).map(Trigger.key), nil]
        case (.rightHand, .advanced): return [(Self.advancedRight[action] ?? usual).map(Trigger.key), nil]
        }
    }

    /// Skeg and roll sit elsewhere in advanced controls, where the directional pad turns the blade.
    static func pad(_ action: Action, _ mode: Settings.ControlMode) -> [Trigger?] {
        let list: [Trigger.Pad?]
        switch action {
        case .forward: list = [.rightTrigger, .leftStickUp]
        case .back: list = [.leftTrigger, .leftStickDown]
        case .left, .edgeLeft: list = [.leftStickLeft, nil]
        case .right, .edgeRight: list = [.leftStickRight, nil]
        case .leanLeft, .pushLeft: list = [.leftShoulder, nil]
        case .leanRight, .pushRight: list = [.rightShoulder, nil]
        case .drawLeft: list = [.padLeft, nil]
        case .drawRight, .harder: list = [.padRight, nil]
        case .sternRudder, .sideways: list = [.west, nil]
        case .bowRudder: list = [.leftStickPress, nil]
        case .brace, .placeSupport: list = [.east, nil]
        case .sprint, .placeWide: list = [.south, nil]
        case .pullLeft: list = [.leftTrigger, nil]
        case .pullRight: list = [.rightTrigger, nil]
        case .placeAhead: list = [.leftStickUp, nil]
        case .placeBehind: list = [.leftStickDown, nil]
        case .openBlade: list = [.padUp, nil]
        case .closeBlade: list = [.padDown, nil]
        case .skeg: list = [mode == .simple ? .padDown : .padLeft, nil]
        case .roll: list = [mode == .simple ? nil : .leftStickPress, nil]
        case .readouts: list = [mode == .simple ? .padUp : nil, nil]
        case .exit, .photo: list = [.options, nil]
        case .lookLeft: list = [.rightStickLeft, nil]
        case .lookRight: list = [.rightStickRight, nil]
        case .lookUp: list = [.rightStickUp, nil]
        case .lookDown: list = [.rightStickDown, nil]
        case .ahead: list = [.rightStickPress, nil]
        case .camera: list = [.north, nil]
        case .braceLeft, .braceRight, .restart, .glance, .nearer, .farther, .map, .sideLeft, .sideRight, .easier,
            .shaft:
            list = [nil, nil]
        }
        return list.map { $0.map(Trigger.pad) }
    }

    private static func second(_ action: Action) -> Trigger? {
        switch action {
        case .forward: .mouse(.left)
        case .sternRudder: .mouse(.right)
        case .pullLeft: .mouse(.left)
        case .pullRight: .mouse(.right)
        case .nearer: .mouse(.wheelUp)
        case .farther: .mouse(.wheelDown)
        default: nil
        }
    }

    private static func both(_ action: Action, _ mode: Settings.ControlMode) -> Key? {
        switch action {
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
        case .sideways: nil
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
        // In advanced controls the arrows tip the boat and turn the blade.
        case .lookLeft: mode == .simple ? .left : .j
        case .lookRight: mode == .simple ? .right : .l
        case .lookUp: mode == .simple ? .up : .i
        case .lookDown: mode == .simple ? .down : .k
        case .glance: .y
        case .ahead: .tab
        case .camera: .v
        case .nearer: .equal
        case .farther: .minus
        case .map: .m
        case .photo: .p
        case .readouts: .h
        case .restart: .r
        }
    }

    private static let left: [Action: Key] = [
        .lookLeft: .four, .lookRight: .five, .lookUp: .r, .lookDown: .v, .camera: .grave, .photo: .six,
        .readouts: .option, .restart: .control, .nearer: .two, .farther: .y, .glance: .n, .map: .m,
    ]

    private static let right: [Action: Key] = [
        .forward: .up, .back: .down, .left: .left, .right: .right, .leanLeft: .k, .leanRight: .l,
        .drawLeft: .comma, .drawRight: .period, .sternRudder: .o, .bowRudder: .i, .brace: .rightShift,
        .braceLeft: .u, .braceRight: .p, .roll: .y, .exit: .n, .sprint: .enter, .skeg: .m,
        .lookLeft: .leftBracket, .lookRight: .rightBracket, .lookUp: .quote, .lookDown: .slash,
        .ahead: .backslash, .camera: .semicolon, .photo: .nine, .readouts: .eight, .restart: .zero,
        .glance: .h, .map: .j,
    ]

    private static let advancedLeft: [Action: Key] = [
        .edgeLeft: .four, .edgeRight: .five, .openBlade: .f, .closeBlade: .g, .shaft: .grave, .camera: .v,
        .photo: .six, .readouts: .option, .nearer: .three, .farther: .y, .lookLeft: .control, .lookRight: .n,
        .lookUp: .h, .lookDown: .m, .glance: .u, .map: .j,
    ]

    private static let advancedRight: [Action: Key] = [
        .pullLeft: .u, .pullRight: .o, .pushLeft: .j, .pushRight: .l, .sideLeft: .m, .sideRight: .period,
        .placeAhead: .i, .placeBehind: .k, .placeWide: .rightShift, .placeSupport: .enter, .skeg: .comma,
        .easier: .nine, .harder: .zero, .shaft: .p, .roll: .y, .exit: .n, .ahead: .backslash,
        .camera: .semicolon, .photo: .seven, .readouts: .eight, .restart: .quote, .nearer: .rightBracket,
        .farther: .leftBracket, .lookLeft: .h, .lookRight: .slash, .lookUp: .six, .lookDown: .b, .glance: .g,
        .map: .t,
    ]
}
