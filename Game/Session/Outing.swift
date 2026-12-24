/// The day the player picked: when, in what weather, and how fast time runs.
struct Outing: Codable, Equatable {
    enum Moment: String, Codable, CaseIterable {
        case dawn, morning, midday, afternoon, lowSun, evening, dusk, night

        var hour: Float {
            switch self {
            case .dawn: 5.9
            case .morning: 8.8
            case .midday: 13
            case .afternoon: 17.4
            case .lowSun: 18.67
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

    /// Light of the year: how high the sun climbs and how long the day lasts. The woods stay in summer leaf.
    enum Season: String, Codable, CaseIterable {
        case may, july, september, october

        var dayOfYear: Float {
            switch self {
            case .may: 130
            case .july: 196
            case .september: 262
            case .october: 288
            }
        }
    }

    /// The sun stands over the lake and draws a path to the bow.
    var moment = Moment.lowSun
    /// An hour set by hand. Nil goes by the moment.
    var clock: Float?
    var season = Season.july
    var weather = Weather.Kind.fair
    var passing = Passing.slow
    /// The weather turns by itself while time passes.
    var changing = true
    /// Share of the birds, fish and grazing animals that are about.
    var wildlife: Float = 1
    /// Share of the other boats and people.
    var company: Float = 1

    var hour: Float {
        get { clock ?? moment.hour }
        set { clock = newValue == moment.hour ? nil : newValue }
    }

    var opening: Weather {
        var day = Weather(weather, hour: hour)
        day.dayOfYear = season.dayOfYear
        return day
    }

    func apply(to days: inout DayCycle) {
        days.pace = passing.pace
        days.holds = !changing
    }
}
