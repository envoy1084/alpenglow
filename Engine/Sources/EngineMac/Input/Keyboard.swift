import AppKit

/// Physical ANSI key positions keep movement bindings stable across keyboard layouts.
public enum Key: UInt16 {
    case a = 0, s, d, f, h, g, z, x, c, v, b = 11, q, w, e, r, y, t
    case one, two, three, four, six, five, equal, nine, seven, minus, eight, zero
    case rightBracket, o, u, leftBracket, i, p, enter, l, j, quote, k, semicolon, backslash
    case comma, slash, n, m, period, tab, space, grave, delete, escape = 53
    case left = 123, right, down, up

    public var digit: Int? {
        let digits: [Key] = [.zero, .one, .two, .three, .four, .five, .six, .seven, .eight, .nine]
        return digits.firstIndex(of: self)
    }
}

public struct Keyboard {
    private var held: Set<Key> = []
    public internal(set) var modifiers: NSEvent.ModifierFlags = []
    public init() {}

    mutating func press(_ key: Key) { held.insert(key) }
    mutating func release(_ key: Key) { held.remove(key) }

    public func down(_ key: Key) -> Bool { held.contains(key) }

    public func axis(_ positive: Key, _ negative: Key) -> Float {
        (down(positive) ? 1 : 0) - (down(negative) ? 1 : 0)
    }
}
