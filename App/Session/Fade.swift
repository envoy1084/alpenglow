import EngineCore

/// Takes the picture down to black, changes what is behind it, and brings it back.
struct Fade {
    private static let seconds: Float = 0.7
    /// Between two pictures behind a menu.
    private static let short: Float = 0.24
    /// Seconds until the dark of a quick one.
    static let blink = short
    private var level: Float = 0
    private var speed: Float = 0
    private var change: (() -> Void)?
    private var back = Fade.seconds
    /// Seconds it stays black after the change.
    private var hold: Float = 0

    var light: Float { ease(min(1, max(0, level))) }
    var busy: Bool { change != nil || hold > 0 }
    /// Black, and staying so for a while.
    var isHeld: Bool { change == nil && hold > 0 }
    /// Through white instead of black, as when one comes out of a dark house.
    private(set) var isBright = false
    var glare: Float { isBright ? 1 - light : 0 }

    mutating func open(seconds: Float = Fade.seconds) { speed = 1 / seconds }

    /// A second call before black replaces the first.
    mutating func through(
        quick: Bool = false, bright: Bool = false, hold: Float = 0, _ change: @escaping () -> Void
    ) {
        self.change = change
        self.hold = hold
        isBright = bright
        back = quick ? Self.short * 1.5 : bright ? Self.seconds * 2 : Self.seconds
        speed = -1 / (quick ? Self.short : Self.seconds)
    }

    /// Returns the change to make once the screen is black.
    mutating func update(_ dt: Float) -> (() -> Void)? {
        if level == 0, change == nil, hold > 0 {
            hold -= dt
            return nil
        }
        level = min(1, max(0, level + speed * dt))
        guard level == 0, let change else { return nil }
        self.change = nil
        open(seconds: back)
        return change
    }
}
