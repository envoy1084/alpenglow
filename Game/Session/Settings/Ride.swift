extension Settings {
    /// How the boat, the lake and the paddler behave.
    struct Ride: Codable, Equatable {
        /// Help with balance, 0 none, 1 the most.
        var balance: Float = 0.85
        /// Whether the boat can go over at all.
        var capsize = true
        /// The paddler braces, edges into turns and holds a straight line without being asked.
        var strokeHelp = true
        /// Share of the wind that the weather brings.
        var wind: Float = 1
        /// Height of the waves for that wind.
        var waves: Float = 1
        /// Metres a second that the lake runs towards Interlaken.
        var current: Float = 0
        var tiredness = true
        var hints = true
        var units = Units.metric
        var readouts = Readouts.fading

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
            case .natural:
                (balance, capsize, strokeHelp, wind, waves, current, tiredness) = (0.85, true, true, 1, 1, 0, true)
            case .expert:
                (balance, capsize, strokeHelp, wind, waves, current, tiredness) = (0, true, false, 1, 1, 0, true)
            case .custom: break
            }
        }

        /// What the strokes ask of `StrokeInput`.
        var assist: Assist { strokeHelp ? balance > 0.93 ? .steady : .natural : .full }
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
