import EngineMac
import GameController

extension Trigger {
    /// What the player sees on the key, the mouse or the controller in their hands.
    @MainActor func glyph(_ pad: GCExtendedGamepad?) -> Interface.Hint.Glyph {
        switch self {
        case .key(let key): return .key(key.label)
        case .mouse(let button): return .key(button.label)
        case .pad(let part):
            if let symbol = pad.flatMap({ part.element($0)?.sfSymbolsName }) { return .symbol(symbol) }
            return .key(part.label)
        }
    }
}

extension Trigger {
    /// In words, for a notice.
    var label: String {
        switch self {
        case .key(let key): key.label
        case .mouse(let button): button.label
        case .pad(let part): part.label
        }
    }
}

extension Trigger.Mouse {
    var label: String {
        switch self {
        case .left: "Left click"
        case .right: "Right click"
        case .middle: "Middle click"
        case .wheelUp: "Wheel up"
        case .wheelDown: "Wheel down"
        }
    }
}

extension Trigger.Pad {
    /// For when no controller is there to say what its own parts are called.
    var label: String {
        switch self {
        case .south: "A"
        case .east: "B"
        case .west: "X"
        case .north: "Y"
        case .leftShoulder: "LB"
        case .rightShoulder: "RB"
        case .leftTrigger: "LT"
        case .rightTrigger: "RT"
        case .padUp: "Pad ↑"
        case .padDown: "Pad ↓"
        case .padLeft: "Pad ←"
        case .padRight: "Pad →"
        case .leftStickUp: "LS ↑"
        case .leftStickDown: "LS ↓"
        case .leftStickLeft: "LS ←"
        case .leftStickRight: "LS →"
        case .leftStickPress: "LS press"
        case .rightStickUp: "RS ↑"
        case .rightStickDown: "RS ↓"
        case .rightStickLeft: "RS ←"
        case .rightStickRight: "RS →"
        case .rightStickPress: "RS press"
        case .options: "View"
        }
    }
}
