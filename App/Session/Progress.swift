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
    /// Ways over the lake, the newest last.
    var tracks: [[SIMD2<Float>]] = []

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
    private static let kept = 40

    mutating func add(_ trip: Journey) {
        distance += trip.distance
        time += trip.time
        rolls += trip.rolls
        guard trip.distance > Self.shortest else { return }
        trips += 1
        longest = max(longest, trip.distance)
        tracks.append(trip.track)
        if tracks.count > Self.kept { tracks.removeFirst(tracks.count - Self.kept) }
    }
}
