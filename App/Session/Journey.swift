import EngineCore
import Foundation
import simd

/// One trip on the water: how far, past which places, and how far along the tour.
struct Journey {
    private(set) var distance: Float = 0
    private(set) var time: Float = 0
    /// Times the paddler came back up.
    private(set) var rolls = 0
    /// The way so far, with a point every few boat lengths.
    private(set) var track: [SIMD2<Float>]
    var guide: TourGuide?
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

    init(from place: SIMD2<Float>, guide: TourGuide? = nil) {
        last = place
        track = [place]
        self.guide = guide
    }

    mutating func update(_ dt: Float, kayak: Kayak, places: [Place]) -> [Event] {
        let now = SIMD2(kayak.position.x, kayak.position.z)
        distance += simd_distance(now, last)
        last = now
        time += dt
        if wasOver, !kayak.capsized, kayak.crew == .aboard { rolls += 1 }
        wasOver = kayak.capsized && kayak.crew == .aboard
        if let end = track.last, simd_distance(end, now) > Self.step, track.count < Self.most { track.append(now) }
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
