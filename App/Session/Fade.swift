import EngineCore

/// Takes the picture down to black, changes what is behind it, and brings it back.
struct Fade {
    private static let seconds: Float = 0.7
    private var level: Float = 0
    private var speed: Float = 0
    private var change: (() -> Void)?

    var light: Float { ease(min(1, max(0, level))) }
    var busy: Bool { change != nil }

    mutating func open(seconds: Float = Fade.seconds) { speed = 1 / seconds }

    /// A second call before black replaces the first.
    mutating func through(_ change: @escaping () -> Void) {
        self.change = change
        speed = -1 / Self.seconds
    }

    /// Returns the change to make once the screen is black.
    mutating func update(_ dt: Float) -> (() -> Void)? {
        level = min(1, max(0, level + speed * dt))
        guard level == 0, let change else { return nil }
        self.change = nil
        open()
        return change
    }
}
