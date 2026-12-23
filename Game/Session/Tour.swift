import EngineCore
import Foundation
import simd

/// The guided route: stops along the shore, each with something to say.
struct Tour: Decodable {
    struct Stop: Decodable {
        let name: String
        let x: Float
        let z: Float
        /// Compass degrees the boat faces when a trip resumes here.
        let heading: Float
        let lines: [String]

        var spot: SIMD2<Float> { [x, z] }
        var start: Start { Start(name: name, note: "", place: spot, heading: heading * .pi / 180) }
    }

    let name: String
    let stops: [Stop]

    static func load(_ resources: URL) throws -> Tour {
        try JSONDecoder().decode(Tour.self, from: Data(contentsOf: resources.appendingPathComponent("Tour.json")))
    }
}

/// One trip along the tour. Lines play one after another, slowly enough to read.
struct TourGuide {
    /// Boats this close to a lantern have arrived, in metres.
    static let arrival: Float = 24

    let tour: Tour
    /// Stops reached so far. The next lantern is at this index.
    private(set) var reached: Int
    private(set) var line: String?
    private var queue: [String] = []
    private var left: Float = 0
    private var pause: Float = 2.5

    /// Resumes at a stop that was already reached.
    init(_ tour: Tour, from stop: Int) {
        self.tour = tour
        let stop = min(max(0, stop), tour.stops.count - 1)
        reached = stop + 1
        queue = tour.stops[stop].lines
    }

    var next: Tour.Stop? { reached < tour.stops.count ? tour.stops[reached] : nil }
    /// Share of the stops behind the boat, 0 to 1.
    var progress: Float { Float(reached) / Float(tour.stops.count) }
    var complete: Bool { next == nil && queue.isEmpty && line == nil }

    /// True when the boat has just arrived at a stop.
    mutating func update(_ dt: Float, at place: SIMD2<Float>) -> Bool {
        speak(dt)
        guard let next, simd_distance(next.spot, place) < Self.arrival else { return false }
        reached += 1
        // The new stop matters more than what was left to say about the last one.
        queue = next.lines
        pause = line == nil ? 0.8 : 0
        left = min(left, 1.5)
        return true
    }

    private mutating func speak(_ dt: Float) {
        if line != nil {
            left -= dt
            if left <= 0 {
                line = nil
                pause = 1.4
            }
            return
        }
        pause -= dt
        guard pause <= 0, !queue.isEmpty else { return }
        let words = queue.removeFirst()
        line = words
        left = 2.2 + Float(words.count) * 0.062
    }
}
