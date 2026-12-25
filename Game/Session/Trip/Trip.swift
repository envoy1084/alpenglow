import EngineCore
import Foundation
import simd

/// The guided day as data: chapters along the shore, each with a light, something to do and a few words.
struct Trip: Decodable {
    struct Lead: Decodable {
        let name: String
    }

    struct Line: Decodable {
        /// What brings it: start, done, known, facing, strokes:1, near:90, wake:40, slow:12 or quiet:25.
        let on: Cue
        let text: String
        let seconds: Float
        /// Seconds of quiet after it.
        let gap: Float
        /// Only for those who call every stroke, or only for those who do not.
        var isAdvanced: Bool?
        /// Only for those who have been out with her before, or only for those who have not.
        var isAgain: Bool?

        private enum CodingKeys: String, CodingKey {
            case on, text, seconds, gap, isAdvanced = "advanced", isAgain = "again"
        }
    }

    /// Said when something goes differently.
    struct Bark: Decodable {
        let text: String
        let seconds: Float
    }

    struct Sky: Decodable {
        fileprivate(set) var hour: Float
        let kind: Weather.Kind
        let wind: Float
        var mist: Float?
        /// Compass degrees. In the morning the wind blows down the valley, and up it later in the day.
        var windFrom: Float?
        /// The clock runs to this hour while the chapter lasts, over so many seconds.
        var runTo: Float?
        var over: Float?
        /// Set when the trip is paddled at another time of year than the one it was written for.
        fileprivate(set) var dayOfYear: Float?

        var weather: Weather {
            var weather = Weather(kind, hour: hour)
            weather.windSpeed = wind
            if let mist { weather.mist = mist }
            if let windFrom { weather.windFrom = windFrom }
            if let dayOfYear { weather.dayOfYear = dayOfYear }
            return weather
        }
    }

    struct Chapter: Decodable {
        let id, title: String
        let at: SIMD2<Float>
        /// Metres from `at` in which it begins. `from` is wider, for one that starts on the way there.
        let radius: Float
        var from: Float?
        /// Compass degrees the boat faces when a trip starts here.
        let heading: Float
        fileprivate(set) var sky: Sky
        let goal: Goal.Group
        let lines: [Line]
        /// The piece of music that belongs to it.
        var music: String?
        /// What the hands have to do. Its keys show only when it takes long.
        var prompt: Prompt?
        /// No music, no hints and no numbers.
        var hush = false
        /// What comes after it: the cut to the evening, or the lake without a guide.
        var then: Ending?

        /// The Lötschberg passes in it, and does so on time.
        var meetsSteamer: Bool { id == "steamer" }

        var start: Start { Start(name: title, note: "", place: at, heading: heading * .pi / 180) }
    }

    enum Prompt: String, Decodable {
        case forward, turn, left, right, back, look, gaze, turnMoving, lean, brace, roll, skeg
    }
    enum Ending: String, Decodable { case cut, free }

    let name: String
    let lead: Lead
    /// Each thing is learned by itself: the keys show at once, nothing runs off, and the next begins when one is done.
    var isLesson = false
    private(set) var chapters: [Chapter]
    let barks: [String: [Bark]]
    let tales: [Tale]

    static func load(_ resources: URL, _ name: String = "Trip") throws -> Trip {
        try JSONDecoder().decode(
            Trip.self, from: Data(contentsOf: resources.appendingPathComponent("\(name).json")))
    }

    /// The same day at another time of year: every chapter keeps its light, so its hour moves with the sun.
    func on(_ season: Outing.Season) -> Trip {
        var other = self
        for index in chapters.indices {
            let written = chapters[index].sky.weather
            var day = written
            day.dayOfYear = season.dayOfYear
            func moved(_ hour: Float) -> Float { day.hour(like: hour, on: written.dayOfYear) }
            other.chapters[index].sky.hour = moved(written.hour)
            other.chapters[index].sky.runTo = chapters[index].sky.runTo.map(moved)
            other.chapters[index].sky.dayOfYear = season.dayOfYear
        }
        return other
    }

    /// The last chapter one can reach from this one on the water, before the next cut.
    func end(of index: Int) -> Int { chapters[index...].firstIndex { $0.then != nil } ?? chapters.count - 1 }
}

extension Trip {
    /// The moment for a line.
    enum Cue: Decodable, Equatable {
        case start, done, known, facing
        case strokes(Int)
        case near(Float)
        case wake(Float)
        /// The chapter has lasted so many seconds and still waits.
        case slow(Float)
        /// Nobody has said a word for so many seconds, and the player paddles on.
        case quiet(Float)

        init(from decoder: Decoder) throws {
            let text = try decoder.singleValueContainer().decode(String.self)
            let parts = text.split(separator: ":")
            let number = parts.count == 2 ? Float(parts[1]) : nil
            switch (parts.first, number) {
            case ("start", nil): self = .start
            case ("done", nil): self = .done
            case ("known", nil): self = .known
            case ("facing", nil): self = .facing
            case ("strokes", let count?): self = .strokes(Int(count))
            case ("near", let metres?): self = .near(metres)
            case ("wake", let metres?): self = .wake(metres)
            case ("slow", let seconds?): self = .slow(seconds)
            case ("quiet", let seconds?): self = .quiet(seconds)
            default:
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "No line comes on \"\(text)\"."))
            }
        }
    }
}

extension Trip {
    private enum Key: String, CodingKey { case name, lead, chapters, barks, tales, lesson }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        name = try box.decode(String.self, forKey: .name)
        lead = try box.decode(Lead.self, forKey: .lead)
        chapters = try box.decode([Chapter].self, forKey: .chapters)
        barks = try box.decode([String: [Bark]].self, forKey: .barks)
        tales = try box.decodeIfPresent([Tale].self, forKey: .tales) ?? []
        isLesson = try box.decodeIfPresent(Bool.self, forKey: .lesson) ?? false
    }
}

extension Trip.Chapter {
    private enum Key: String, CodingKey {
        case id, title, at, radius, from, heading, sky, goal, lines, music, prompt, hush, then
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        id = try box.decode(String.self, forKey: .id)
        title = try box.decode(String.self, forKey: .title)
        at = try box.decode(SIMD2<Float>.self, forKey: .at)
        radius = try box.decode(Float.self, forKey: .radius)
        from = try box.decodeIfPresent(Float.self, forKey: .from)
        heading = try box.decode(Float.self, forKey: .heading)
        sky = try box.decode(Trip.Sky.self, forKey: .sky)
        goal = try box.decode(Goal.Group.self, forKey: .goal)
        lines = try box.decode([Trip.Line].self, forKey: .lines)
        music = try box.decodeIfPresent(String.self, forKey: .music)
        prompt = try box.decodeIfPresent(Trip.Prompt.self, forKey: .prompt)
        hush = try box.decodeIfPresent(Bool.self, forKey: .hush) ?? false
        then = try box.decodeIfPresent(Trip.Ending.self, forKey: .then)
    }
}
