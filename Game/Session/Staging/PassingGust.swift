/// One fresh wind that comes over the open lake, stays for some seconds and goes.
struct PassingGust {
    /// Metres off when it shows, and metres per second it travels.
    private static let reach: Float = 95
    private static let pace: Float = 9
    /// Seconds it blows over the boat.
    private static let stay: Float = 20

    /// How much wind it brings in the end.
    let gain: Float
    /// How much of it blows now, in metres per second.
    private(set) var strength: Float = 0
    private var away = Self.reach

    init(gain: Float) { self.gain = gain }

    var squall: Squall { Squall(away: away) }

    /// False once it is over.
    mutating func update(_ dt: Float) -> Bool {
        away -= Self.pace * dt
        let isHere = away < 0 && away > -Self.pace * Self.stay
        strength += isHere ? min(gain - strength, 1.6 * dt) : -min(strength, 0.3 * dt)
        return away > 0 || isHere || strength > 0
    }
}
