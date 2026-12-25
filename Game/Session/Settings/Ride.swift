extension Settings {
    /// The help that counts with the strokes in use.
    var steering: Steering {
        get { controlMode == .advanced ? ride.steeringAdvanced : ride.steering }
        set { if controlMode == .advanced { ride.steeringAdvanced = newValue } else { ride.steering = newValue } }
    }

    /// How the boat, the lake and the paddler behave.
    struct Ride: Codable, Equatable {
        /// Help with balance, 0 none, 1 the most.
        var balance: Float = 0.85
        /// Whether the boat can go over at all.
        var capsize = true
        /// The paddler braces and edges into turns without being asked.
        var strokeHelp = true
        /// Who keeps the course, with the simple and with the advanced strokes.
        var steering = Steering.steady
        var steeringAdvanced = Steering.light
        /// On the guided day the course bends gently along the way.
        var followsWay = true
        /// What shows the way on the guided day.
        var signs = Signs.all
        /// Share of the wind that the weather brings.
        var wind: Float = 1
        /// Height of the waves for that wind.
        var waves: Float = 1
        /// Metres a second that the lake runs towards Interlaken.
        var current: Float = 0
        var tiredness = true
        var hints = true
        var units = Units.metric
        /// Speed, distance and hour, the compass, and the names of places passed.
        var readouts = Readouts.fading
        var compass = Readouts.fading
        var names = true
        /// Whether the game takes pictures for the journal by itself.
        var keepsakes = true

        enum Preset: String, CaseIterable { case calm, natural, expert, custom }

        var preset: Preset {
            for preset in Preset.allCases where preset != .custom {
                var other = self
                other.choose(preset)
                if other == self { return preset }
            }
            return .custom
        }

        mutating func choose(_ preset: Preset) {
            switch preset {
            case .calm:
                (balance, capsize, strokeHelp, wind, waves, current, tiredness) = (
                    1, false, true, 0.5, 0.5, 0, false
                )
                (steering, steeringAdvanced) = (.firm, .light)
            case .natural:
                (balance, capsize, strokeHelp, wind, waves, current, tiredness) = (0.85, true, true, 1, 1, 0, true)
                (steering, steeringAdvanced) = (.steady, .light)
            case .expert:
                (balance, capsize, strokeHelp, wind, waves, current, tiredness) = (0, true, false, 1, 1, 0, true)
                (steering, steeringAdvanced) = (.off, .off)
            case .custom: break
            }
        }

        /// What the strokes ask of `StrokeInput`.
        var assist: Assist { strokeHelp ? balance > 0.93 ? .steady : .natural : .full }
    }

    enum Signs: String, Codable, CaseIterable { case all, lanterns, none }

    /// How firmly the bow stays where the player pointed it.
    enum Steering: String, Codable, CaseIterable {
        case off, light, steady, firm

        /// Newton metres on the hull.
        var level: Float {
            switch self {
            case .off: 0
            case .light: 15
            case .steady: 30
            case .firm: 45
            }
        }

        /// Metres a second of wind from which the skeg goes down by itself.
        var skegWind: Float? { self == .firm ? 3 : nil }
    }

    /// How much the paddler does unasked.
    enum Assist: String, Codable, CaseIterable {
        case steady, natural, full

        /// 1 the most help with balance, 0 none.
        var amount: Float {
            switch self {
            case .steady: 1
            case .natural: 0.85
            case .full: 0
            }
        }
    }

    enum Units: String, Codable, CaseIterable { case metric, imperial, nautical }

    enum Readouts: String, Codable, CaseIterable { case fading, always, hidden }
}
