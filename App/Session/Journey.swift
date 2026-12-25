import EngineCore
import Foundation
import simd

/// One trip on the water: how far, past which places, and how far along the tour.
struct Journey {
    /// How it began, to go there again.
    struct Start {
        let hour, heading: Float
        var stop: Int?
    }

    let begun: Start
    private(set) var distance: Float = 0
    private(set) var time: Float = 0
    /// Times the paddler came back up.
    private(set) var rolls = 0
    /// The way so far, with a point every few boat lengths.
    private(set) var track: [SIMD2<Float>]
    var guide: TourGuide?
    var keepsakes = Keepsakes()
    /// Names of the places met, in their order.
    private(set) var met: [String] = []
    private var last: SIMD2<Float>
    /// Places greet the boat once until it has been well away again.
    private var greeted: Set<String> = []
    private var wasOver = false
    private static let step: Float = 25
    private static let most = 600

    enum Event {
        case near(Place)
        case arrived(Int)
    }

    init(from place: SIMD2<Float>, begun: Start, guide: TourGuide? = nil) {
        self.begun = begun
        last = place
        track = [place]
        self.guide = guide
    }

    mutating func update(_ dt: Float, kayak: Kayak, places: [Place], patience: Float = 1) -> [Event] {
        let now = SIMD2(kayak.position.x, kayak.position.z)
        distance += simd_distance(now, last)
        last = now
        time += dt
        if wasOver, !kayak.capsized, kayak.crew == .aboard { rolls += 1 }
        wasOver = kayak.capsized && kayak.crew == .aboard
        if let end = track.last, simd_distance(end, now) > Self.step, track.count < Self.most { track.append(now) }
        var events: [Event] = []
        for place in places where place.within > 0 {
            // Each place is named once a trip.
            if simd_distance(place.spot, now) < place.within, greeted.insert(place.name).inserted {
                met.append(place.name)
                events.append(.near(place))
            }
        }
        if guide?.update(dt, at: now, patience: patience) == true, let stop = guide?.reached {
            events.append(.arrived(stop - 1))
        }
        return events
    }

    /// Compass bearing and distance to the next lantern.
    func next(from kayak: Kayak) -> SIMD2<Float>? {
        guard let spot = guide?.next?.spot else { return nil }
        let way = spot - SIMD2(kayak.position.x, kayak.position.z)
        return SIMD2(atan2(way.x, -way.y), length(way))
    }
}
