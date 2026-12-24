import EngineMac

/// Something under the player's hands that can set off an action.
enum Trigger: Hashable, Codable {
    enum Mouse: String, CaseIterable { case left, right, middle, wheelUp, wheelDown }

    enum Pad: String, CaseIterable {
        case south, east, west, north
        case leftShoulder, rightShoulder, leftTrigger, rightTrigger
        case padUp, padDown, padLeft, padRight
        case leftStickUp, leftStickDown, leftStickLeft, leftStickRight, leftStickPress
        case rightStickUp, rightStickDown, rightStickLeft, rightStickRight, rightStickPress
        case options

        var isStick: Bool { rawValue.contains("Stick") && !rawValue.hasSuffix("Press") }
    }

    case key(Key)
    case mouse(Mouse)
    case pad(Pad)

    /// Escape and the controller's menu button always open and close the menu, so nobody can lock themselves out.
    static let reserved: Set<Trigger> = [.key(.escape)]

    var isPad: Bool { if case .pad = self { true } else { false } }

    var name: String {
        switch self {
        case .key(let key): "key.\(key.rawValue)"
        case .mouse(let button): "mouse.\(button.rawValue)"
        case .pad(let element): "pad.\(element.rawValue)"
        }
    }

    init?(name: String) {
        let parts = name.split(separator: ".").map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "key":
            guard let key = UInt16(parts[1]).flatMap(Key.init(rawValue:)) else { return nil }
            self = .key(key)
        case "mouse":
            guard let button = Mouse(rawValue: parts[1]) else { return nil }
            self = .mouse(button)
        case "pad":
            guard let element = Pad(rawValue: parts[1]) else { return nil }
            self = .pad(element)
        default: return nil
        }
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        guard let trigger = Trigger(name: try box.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: box, debugDescription: "Unknown trigger")
        }
        self = trigger
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(name)
    }
}
