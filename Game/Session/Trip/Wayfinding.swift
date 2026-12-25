import EngineCore
import simd

/// A lantern on a float where a chapter waits.
struct Beacon: Equatable {
    let spot: SIMD2<Float>
    /// How high the flame stands: 1 on the next one, less on the others.
    var flame: Float = 1
    /// Seconds since the boat came by. Nil while it is still ahead.
    var reached: Float?
}

/// A lane over the lake in which the ripples lie down, from the bow to the next lantern.
struct CalmLane {
    static let count = 8
    /// Metres of it that can be seen at once.
    static let reach: Float = 130

    private(set) var points: [SIMD2<Float>]
    /// Metres along the lane at its end, where the lantern floats.
    let length: Float
    /// 0 there is none, 1 as clear as it gets.
    var strength: Float = 1

    /// It leaves the bow in the direction the boat has and swings over to the way.
    init(_ way: TripWay, from place: SIMD2<Float>, heading: Float, along: Float, to end: Float) {
        length = min(Self.reach, max(0, end - along))
        let ahead = SIMD2(sin(heading), -cos(heading))
        points = (0..<Self.count).map { [length] index in
            // Close together near the bow, where the lane bends most.
            let share = Float(index) / Float(Self.count - 1)
            let metres = length * share * mix(0.45, 1, t: share)
            return mix(place + ahead * metres, way.point(along + metres), t: simd_smoothstep(2, 34, metres))
        }
    }
}

extension TripGuide {
    /// The lanterns of this part of the day: the next one burns high, the one after it low, and those the boat has
    /// passed stay lit.
    var beacons: [Beacon] {
        guard !isFree else {
            return passed.map { Beacon(spot: trip.chapters[$0.key].at, flame: 0.4, reached: $0.value) }
        }
        return marks.keys.sorted().filter { $0 > first }.compactMap { index in
            let spot = trip.chapters[index].at
            if let since = passed[index] { return Beacon(spot: spot, flame: 0.4, reached: since) }
            guard let goal else { return nil }
            return index == goal ? Beacon(spot: spot) : index == goal + 1 ? Beacon(spot: spot, flame: 0.3) : nil
        }
    }

    /// Fades while the player should look elsewhere, and where the wind would break it up.
    var lane: CalmLane? {
        guard let goal, let end = marks[goal], course != nil else { return nil }
        return CalmLane(way, from: facts.place, heading: facts.heading, along: along, to: end)
    }
}
