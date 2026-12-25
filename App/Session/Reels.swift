import CoreGraphics
import EngineCore
import Foundation
import simd

/// The parts of the guided day that play by themselves: from the morning into the evening, and a look back at the end.
extension Director {
    /// Seconds without a stroke, once the day is over, until it looks back.
    private static let silence: Float = 9
    /// Who has not come to rest this long after the end wants to go on.
    static let offer: Float = 150
    /// Seconds each picture of the day stays.
    static let remembrance: Float = 4.6
    /// The way home is offered this long before the first of them.
    private static let goodbye: Float = 4

    /// From the morning into the evening.
    func goToEvening() {
        fade.through { [self] in
            guard let scene, journey?.guide != nil else { return }
            interface.caption = nil
            interface.stage = .reel
            scene.beacons = []
            scene.lane = nil
            scene.camera.play(.day)
        }
    }

    private func beginEvening() {
        guard let world, var trip = journey, let guide = trip.guide else { return }
        let chapter = guide.chapter + 1
        let now = world.trip.chapters[chapter]
        world.scene.weather = now.sky.weather
        world.scene.begin(at: now.start)
        world.scene.camera.select(settings.cameras.view)
        let evening = TripGuide(world.trip, from: chapter, told: guide.told)
        world.scene.steamer.castOff()
        if let date = evening.steamer { world.scene.steamer.comeBy(date.place, in: date.seconds) }
        trip.guide = evening
        trip.leap(to: now.at)
        trip.guide.map { meetLead($0, world.scene) }
        journey = trip
        interface.stage = .playing
    }

    /// Whoever sits still at the end sees the day once more. A stroke goes on instead.
    func lookBack(_ dt: Float, _ scene: Scene) {
        guard let trip = journey, let guide = trip.guide, guide.isFree, let left = untilLookBack else { return }
        let isCalm = !scene.kayak.capsized && scene.kayak.crew == .aboard && scene.kayak.speed < 0.6
        stillness = isActive || !isCalm || guide.line != nil ? 0 : stillness + dt
        untilLookBack = left - dt > 0 ? left - dt : nil
        guard stillness > Self.silence, !fade.busy else { return }
        untilLookBack = nil
        let names = trip.keepsakes.choice().kept
        let taken = trip.keepsakes.taken.filter { names.contains($0.name) }.sorted { $0.time < $1.time }
        interface.memories = taken.compactMap { album.image($0.name, size: 2600) }
        dip { [self] in
            interface.caption = nil
            interface.stage = .reel
            scene.camera.play(.ending)
        }
    }

    /// Runs in every frame of a reel.
    func stageReel(_ scene: Scene) {
        guard let reel = scene.camera.reel else { return }
        var words = ReelView.Words()
        words.canSkip = reel.reel.kind == .cut
        // A card comes once the picture stands, and goes with it.
        if let card = reel.shot.card, reel.time > 0.8 { words.card = card }
        if reel.shot.isInWorld { words.thread = thread(scene, reel.time) }
        let after = reel.clock - reel.reel.seconds
        words.canGoHome = reel.reel.kind == .ending && after > -Self.goodbye
        if after > 0, reel.reel.kind == .ending {
            let picture = Int(after / Self.remembrance)
            if interface.memories.indices.contains(picture) { words.memory = picture }
        }
        if interface.reelWords != words { interface.reelWords = words }
        guard reel.isOver, words.memory == nil, !fade.busy else { return }
        leaveReel()
    }

    /// A key while a reel plays. The one into the evening ends for keys that skip, the last one for any.
    func reelKey(skips: Bool, accepts: Bool = false) {
        guard interface.stage == .reel, !fade.busy, let reel = scene?.camera.reel else { return }
        if accepts, interface.reelWords.canGoHome { return paddleHome() }
        if skips || reel.reel.kind == .ending { leaveReel() }
    }

    /// Off the open doors, with the lamps lit inside. The last strokes are the player's, see `comeHome`.
    private func paddleHome() {
        fade.through { [self] in
            guard interface.stage == .reel, let scene, var trip = journey else { return }
            interface.reelWords = ReelView.Words()
            interface.memories = []
            let off = Boathouse.world([Boathouse.slip.x, 18, 0])
            let start = Start(
                name: "Home", note: "", place: [off.x, off.z], heading: Boathouse.bearing + .pi)
            scene.part()
            scene.begin(at: start)
            // It has grown late on the way.
            scene.weather.hour = max(scene.weather.hour, scene.weather.hour(like: 21.55))
            scene.steamer.rest(at: .iseltwald)
            scene.boathouse.doors = 1
            scene.boathouse.lamps = [1, 1, 0.8, 0.8]
            scene.camera.select(settings.cameras.view)
            trip.leap(to: start.place)
            journey = trip
            interface.stage = .playing
        }
    }

    private func leaveReel() {
        guard let reel = scene?.camera.reel else { return }
        let isCut = reel.reel.kind == .cut
        fade.through(quick: !isCut) { [self] in
            guard interface.stage == .reel, let scene else { return }
            interface.reelWords = ReelView.Words()
            if isCut { return beginEvening() }
            scene.camera.select(settings.cameras.view)
            interface.stage = .playing
            interface.memories = []
        }
    }

    /// The way of the day over the picture, drawn from its beginning, with the places it passed.
    private func thread(_ scene: Scene, _ time: Float) -> ReelView.Thread? {
        guard let trip = journey, let places = world?.places else { return nil }
        let frame = EyeFrame(scene.eye, aspect: interface.aspect)
        let points = trip.track.compactMap { frame.spot(V3($0.x, 0, $0.y)) }
        guard points.count > 1 else { return nil }
        let share = min(1, max(0, (time - 1.5) / 7.5))
        let met = trip.met.compactMap { name in places.first { $0.name == name } }
        var names: [ReelView.Thread.Name] = []
        for name in met.compactMap({ place -> ReelView.Thread.Name? in
            guard let spot = frame.spot(V3(place.x, 0, place.z)) else { return nil }
            // A name comes when the light gets there.
            let nearest =
                trip.track.indices.min {
                    simd_distance(trip.track[$0], place.spot) < simd_distance(trip.track[$1], place.spot)
                } ?? 0
            guard Float(nearest) / Float(trip.track.count) < share else { return nil }
            return .init(text: place.name, at: CGPoint(x: Double(spot.x), y: Double(spot.y)))
        })
        // Far away the names would lie on top of each other. The one met first stays.
        where !names.contains(where: { abs($0.at.y - name.at.y) < 0.035 && abs($0.at.x - name.at.x) < 0.14 }) {
            names.append(name)
        }
        return ReelView.Thread(
            points: points.map { CGPoint(x: Double($0.x), y: Double($0.y)) }, share: Double(share), names: names)
    }
}
