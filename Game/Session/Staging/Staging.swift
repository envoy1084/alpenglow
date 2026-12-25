import EngineCore
import Foundation
import simd

/// Puts on the water what the event director asks for, always as the animals and the light would have it.
struct Staging {
    var director = EventDirector()
    /// Nobody is being taught, and nobody is in trouble.
    var isOpen = false
    var now = Circumstances()
    fileprivate var gust: PassingGust?
    fileprivate var untilLook: Float = 0
    fileprivate var seed = Seed(value: 4021)
}

extension Scene {
    /// Runs in every frame. Nothing happens without events, and never while the player is busy.
    func stageEvents(_ dt: Float) {
        if var gust = staging.gust {
            let blows = gust.update(dt, &weather.windSpeed)
            staging.gust = blows ? gust : nil
            squall = blows ? gust.squall : nil
        }
        staging.look(dt, self)
        guard staging.isOpen, !kayak.capsized, kayak.crew == .aboard else { return }
        guard let event = staging.director.next(dt, staging.now) else { return }
        if let place = stage(event.id) {
            staging.director.took(event, at: place)
        } else {
            staging.director.missed(event)
        }
    }

    /// A new trip has not seen anything yet.
    func forgetEvents(_ events: [StagedEvent], seed: UInt32) {
        staging = Staging()
        staging.director = EventDirector(events, seed: seed)
    }

    /// Where it happens. Nil when it cannot be here.
    @discardableResult
    func stage(_ kind: StagedEvent.Kind) -> V3? {
        switch kind {
        case .ring, .leap:
            guard let spot = spot(kind == .leap ? 7...14 : 5...13, deeper: 1.2) else { return nil }
            wildlife.rise(at: spot, leaps: kind == .leap)
            return V3(spot.x, 0, spot.y)
        case .swallows:
            return pass(.swallow, "Swallow", .swallow, count: staging.seed.pick(4...7), by: 4...8, height: 0.7)
        case .kingfisher: return pass(.kingfisher, "Kingfisher", .kingfisher, count: 1, by: 6...10, height: 0.6)
        case .swans: return pass(.swan, "Swan", .swan, count: 2, by: 20...34, height: 4, from: 170)
        case .dragonfly:
            guard let spot = spot(2.5...4.5, deeper: 0.2) else { return nil }
            wildlife.hover(at: spot)
            return V3(spot.x, 0.6, spot.y)
        case .kite: return wildlife.call(.kite, within: 420, of: kayak.position)
        case .grebes:
            guard let spot = spot(18...32, deeper: 2.5) else { return nil }
            wildlife.surface(at: spot)
            return V3(spot.x, 0, spot.y)
        case .takeOff, .heron:
            return wildlife.flush(kind == .heron, before: eye.position, towards: eye.forward)
        case .whistle:
            let gap = distance(steamer.place, SIMD2(kayak.position.x, kayak.position.z))
            guard steamer.speed > 2, gap > 180, gap < 1500 else { return nil }
            steamer.whistle()
            return V3(steamer.place.x, 6, steamer.place.y)
        case .gust:
            guard staging.gust == nil, squall == nil else { return nil }
            staging.gust = PassingGust(over: weather.windSpeed, gain: staging.seed.between(2.6, 4))
            let way = weather.windDirection
            return kayak.position - V3(way.x, 0, way.y) * 80
        case .firstSun, .sunHere, .alpenglow:
            // The summits north and west of the lake take the light first and give it back last.
            let way: V3 =
                kind == .firstSun ? [-0.5, 0.12, -0.86] : kind == .sunHere ? weather.sun : [-0.86, 0.12, -0.5]
            return kayak.position + way * 4000
        }
    }

    /// Water in sight but not in the middle of it, 15 to 40 degrees to one side.
    private func spot(_ metres: ClosedRange<Float>, deeper: Float) -> SIMD2<Float>? {
        let course = atan2(eye.forward.x, -eye.forward.z)
        for _ in 0..<8 {
            let side: Float = staging.seed.chance(0.5) ? 1 : -1
            let way = ahead(course + side * staging.seed.between(0.26, 0.70))
            let spot =
                SIMD2(kayak.position.x, kayak.position.z)
                + way * staging.seed.between(metres.lowerBound, metres.upperBound)
            let isFree = !crowd.afloat.contains { distance(crowd.boats[$0].spot, spot) < 7 }
            if lake.height(spot.x, spot.y) < -deeper, isFree, lead.map({ distance($0.spot, spot) > 8 }) ?? true {
                return spot
            }
        }
        return nil
    }

    /// Birds that come from outside the view, cross in front of the bow and go on.
    private func pass(
        _ kind: AnimalKind, _ model: String, _ wings: WingHabit, count: Int, by gap: ClosedRange<Float>,
        height: Float, from far: Float = 70
    ) -> V3? {
        let course = atan2(eye.forward.x, -eye.forward.z)
        let side: Float = staging.seed.chance(0.5) ? 1 : -1
        let here = SIMD2(kayak.position.x, kayak.position.z)
        for side in [side, -side] {
            let middle = here + ahead(course) * staging.seed.between(gap.lowerBound, gap.upperBound)
            let way = ahead(course + side * (.pi / 2 + staging.seed.between(-0.25, 0.4)))
            let start = middle - way * far
            // They come over water, and there is no wall in their way.
            let isClear = stride(from: Float(0), through: 1, by: 0.125).allSatisfy {
                let p = start + way * far * 1.6 * $0
                return lake.height(p.x, p.y) < height * 0.3
            }
            guard isClear else { continue }
            wildlife.pass(
                Passer(
                    kind, model: model, wings, count: count, from: V3(start.x, height, start.y),
                    over: V3(middle.x, height, middle.y), seed: staging.seed))
            _ = staging.seed.next()
            return V3(middle.x, height, middle.y)
        }
        return nil
    }
}

extension Staging {
    /// Looks round once a second.
    fileprivate mutating func look(_ dt: Float, _ scene: Scene) {
        let kayak = scene.kayak
        now.rested = kayak.paddler.pulled == nil ? now.rested + dt : 0
        untilLook -= dt
        guard untilLook <= 0 else { return }
        untilLook = 1
        let here = SIMD2(kayak.position.x, kayak.position.z)
        let weather = scene.weather
        now.day = weather.dayOfYear
        now.hour = weather.hour
        now.wind = weather.windSpeed
        now.rain = weather.rain
        now.depth = -scene.lake.height(here.x, here.y)
        now.bank = TripWatcher.bank(from: here, scene.lake)
        now.light = light(weather.sun, clouds: weather.clouds, hour: weather.hour, scene.lake, here)
    }

    private func light(_ sun: V3, clouds: Float, hour: Float, _ lake: LakeSurvey, _ here: SIMD2<Float>)
        -> StagedEvent.Light?
    {
        guard clouds < 0.6, sun.y > 0.004, sun.y < 0.45 else { return nil }
        let slope = sun.y / max(1e-3, length(SIMD2(sun.x, sun.z)))
        let isLit = slope > Skyline.slope(lake, from: here, bearing: atan2(sun.x, -sun.z), eye: 1)
        if hour < 12 { return isLit ? .boat : sun.y < 0.1 ? .ridge : nil }
        return isLit || sun.y > 0.16 ? nil : .glow
    }
}
