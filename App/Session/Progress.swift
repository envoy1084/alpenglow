import Foundation
import simd

/// What the player has done so far.
struct Progress: Codable, Equatable {
    /// Furthest stop reached on the tour.
    var tourStop: Int?
    /// Metres paddled over all trips.
    var distance: Float = 0
    /// Controls already used, so their hints stay away.
    var learned: Set<Action> = []
    /// Trips longer than a few strokes, the longest of them, and the time on the water in seconds.
    var trips = 0
    var longest: Float = 0
    var time: Float = 0
    /// Times the paddler came back up.
    var rolls = 0
    /// Names of the places that greeted the boat.
    var places: Set<String> = []
    /// The trips one can look back at, the newest last.
    var days: [Day] = []

    /// Where the last trip ended, so that the next can go on from there.
    var rest: Rest?

    struct Rest: Codable, Equatable {
        let place: SIMD2<Float>
        /// Compass heading in radians.
        let heading: Float
        /// "off Iseltwald"
        let near: String
        let hour: Float
        let weather: Weather.Kind
        let season: Outing.Season
        /// The lantern last reached, on a guided day.
        let stop: Int?
        let when: Date
    }

    static let shortest: Float = 60
    private static let kept = 200

    /// Returns the pictures of days that made room.
    mutating func add(_ trip: Journey, as day: Day?) -> [String] {
        distance += trip.distance
        time += trip.time
        rolls += trip.rolls
        guard day != nil || trip.distance > Self.shortest else { return [] }
        trips += 1
        longest = max(longest, trip.distance)
        if let day { days.append(day) }
        let old = days.prefix(max(0, days.count - Self.kept))
        days.removeFirst(old.count)
        return old.flatMap(\.pictures)
    }
}
