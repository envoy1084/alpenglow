/// The day the player picked: when, in what weather, and how fast time runs.
struct Outing: Codable, Equatable {
    enum Moment: String, Codable, CaseIterable {
        case dawn, morning, midday, afternoon, evening, dusk, night

        var hour: Float {
            switch self {
            case .dawn: 5.9
            case .morning: 8.8
            case .midday: 13
            case .afternoon: 17.4
            case .evening: 20.3
            case .dusk: 21.5
            case .night: 23.8
            }
        }
    }

    enum Passing: String, Codable, CaseIterable {
        case still, real, slow, quick

        /// Hours of the day for each hour of play.
        var pace: Float {
            switch self {
            case .still: 0
            case .real: 1
            case .slow: 8
            case .quick: 24
            }
        }
    }

    var moment = Moment.afternoon
    var weather = Weather.Kind.fair
    var passing = Passing.slow
    /// The weather turns by itself while time passes.
    var changing = true

    var opening: Weather { Weather(weather, hour: moment.hour) }

    func apply(to days: inout DayCycle) {
        days.pace = passing.pace
        days.holds = !changing
    }
}
