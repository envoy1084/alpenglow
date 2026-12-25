import EngineCore
import Foundation

/// Something that may happen near the player, and when it could be true.
struct StagedEvent: Decodable {
    enum Kind: String, Decodable {
        case ring, leap, swallows, dragonfly, kite
        case grebes, takeOff, heron, kingfisher, swans, whistle, gust
        case firstSun, sunHere, alpenglow
    }
    /// Small ones fill a minute, middle ones are worth telling, and a large one is the memory of a trip.
    enum Rank: String, Decodable { case small, middle, large }
    /// What the sun does at this moment.
    enum Light: String, Decodable {
        /// It touches the summits, and the lake lies in shade.
        case ridge
        /// It reaches the boat.
        case boat
        /// It has left the lake for the day and still holds the summits.
        case glow
    }

    let id: Kind
    let rank: Rank
    private let days: [Float]?
    private let hours: [Float]?
    private let wind: [Float]?
    private let rain: [Float]?
    /// Metres of water under the boat, and to the nearest land.
    private let depth: [Float]?
    private let bank: [Float]?
    /// Seconds the paddle must have been out of the water.
    private let rests: Float?
    private let light: Light?
    /// False for what the guided day brings itself.
    private let guided: Bool?
    private let weight: Float?
    /// Seconds until a small one may come again. The others come once.
    private let gap: Float?

    var share: Float { weight ?? 1 }
    var pause: Float { rank == .small ? gap ?? 60 : .infinity }

    /// Whether it could be, here and now.
    func fits(_ now: Circumstances) -> Bool {
        func holds(_ value: Float, _ range: [Float]?) -> Bool {
            guard let range, range.count == 2 else { return true }
            return value >= range[0] && value <= range[1]
        }
        return holds(now.day, days) && holds(now.hour, hours) && holds(now.wind, wind) && holds(now.rain, rain)
            && holds(now.depth, depth) && holds(now.bank, bank) && now.rested >= (rests ?? 0)
            && (light == nil || light == now.light) && (guided ?? true || !now.isGuided)
    }

    static func load(_ resources: URL) throws -> [StagedEvent] {
        try JSONDecoder().decode(
            [StagedEvent].self, from: Data(contentsOf: resources.appendingPathComponent("Data/Events.json")))
    }
}

/// The hour, the weather and the place, as far as an event cares.
struct Circumstances {
    var day: Float = 196
    var hour: Float = 12
    var wind: Float = 0
    var rain: Float = 0
    var depth: Float = 50
    var bank: Float = 40
    /// Seconds since the last stroke.
    var rested: Float = 0
    var light: StagedEvent.Light?
    var isGuided = false
}
