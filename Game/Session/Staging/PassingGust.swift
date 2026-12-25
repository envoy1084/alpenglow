/// One fresh wind that comes over the open lake, stays for some seconds and goes.
struct PassingGust {
    /// Metres off when it shows, and metres per second it travels.
    private static let reach: Float = 95
    private static let pace: Float = 9
    /// Seconds it blows over the boat.
    private static let stay: Float = 20

    /// How much wind it brings in the end, and has brought so far.
    private let gain: Float
    private var brought: Float = 0
    /// The wind it left behind in the last frame.
    private var wind: Float
    private var away = Self.reach

    init(over wind: Float, gain: Float) { (self.wind, self.gain) = (wind, gain) }

    var squall: Squall { Squall(away: away) }

    /// Changes the wind. False once it is over, or when somebody chose another weather.
    mutating func update(_ dt: Float, _ wind: inout Float) -> Bool {
        guard abs(wind - self.wind) < 0.5 else { return false }
        away -= Self.pace * dt
        let isHere = away < 0 && away > -Self.pace * Self.stay
        let change = isHere ? min(gain - brought, 1.6 * dt) : -min(brought, 0.3 * dt)
        brought += change
        wind = max(0, wind + change)
        self.wind = wind
        return away > 0 || isHere || brought > 0.01
    }
}
