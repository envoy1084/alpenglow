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
            case .lowSun: 19.2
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

    /// How high the sun climbs, how long the day lasts and what colour the woods have.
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
    /// The time of year of the day with Lena. Nil is the summer it was written for.
    var guidedSeason: Season?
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

    /// What people call this part of the day. In October the evening is hours earlier than in July.
    static func part(_ hour: Float, on dayOfYear: Float) -> String {
        switch Weather().hour(like: hour, on: dayOfYear) {
        case ..<4.5: "Night"
        case ..<6: "First light"
        case ..<8.5: "Early morning"
        case ..<11.5: "Morning"
        case ..<14: "Noon"
        case ..<17: "Afternoon"
        case ..<19.3: "Late afternoon"
        case ..<20.6: "Evening"
        case ..<22: "Last light"
        default: "Night"
        }
    }

    var opening: Weather {
        var day = Weather(weather, hour: hour)
        day.dayOfYear = season.dayOfYear
        return day
    }

    /// `roll` from 0 to 1 decides what becomes of the day.
    func apply(to days: inout DayCycle, roll: Float = .random(in: 0..<1)) {
        days.begin(with: weather, roll: roll)
        days.pace = passing.pace
        days.holds = !changing
    }
}
