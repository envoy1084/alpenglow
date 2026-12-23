import EngineCore
import Foundation
import simd

/// One trip on the water: how far, past which places, and how far along the tour.
struct Journey {
    private(set) var distance: Float = 0
    var guide: TourGuide?
    private var last: SIMD2<Float>
    /// Places greet the boat once until it has been well away again.
    private var greeted: Set<String> = []

    enum Event {
        case near(Place)
        case arrived(Int)
    }

    init(from place: SIMD2<Float>, guide: TourGuide? = nil) {
        last = place
        self.guide = guide
    }

    mutating func update(_ dt: Float, kayak: Kayak, places: [Place]) -> [Event] {
        let now = SIMD2(kayak.position.x, kayak.position.z)
        distance += simd_distance(now, last)
        last = now
        var events: [Event] = []
        for place in places where place.within > 0 {
            let away = simd_distance(place.spot, now)
            if away < place.within {
                if greeted.insert(place.name).inserted { events.append(.near(place)) }
            } else if away > place.within * 1.6 {
                greeted.remove(place.name)
            }
        }
        if guide?.update(dt, at: now) == true, let stop = guide?.reached { events.append(.arrived(stop - 1)) }
        return events
    }

    /// Compass bearing and distance to the next lantern.
    func next(from kayak: Kayak) -> SIMD2<Float>? {
        guard let spot = guide?.next?.spot else { return nil }
        let way = spot - SIMD2(kayak.position.x, kayak.position.z)
        return SIMD2(atan2(way.x, -way.y), length(way))
    }
}
