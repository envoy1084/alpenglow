import EngineCore
import Foundation
import simd

/// What a trip without a guide keeps in mind. It never asks for anything.
struct FreeRide {
    /// Places that were pointed out already.
    fileprivate var seen: Set<Int> = []
    /// Seconds the camera key still shows.
    fileprivate(set) var cue: Float = 0
    /// Where Lena is out by herself, and the chapter that begins there.
    fileprivate(set) var meeting: Int?
    fileprivate var beside: Float = 0
    fileprivate var hasGreeted = false
    var feats = Feats()
    /// Where the player wants to go.
    var goal: ChosenPlace?
}

/// How long the key for the view is down, and which view to go back to.
struct FilmHold {
    fileprivate(set) var held: Float = 0
    fileprivate(set) var from: CameraRig.View?
}

/// The lake without a guide: the light of a place, a friend who is out early, and a camera for who lets go.
extension Director {
    /// Seconds without a stroke until the lake has the picture for itself.
    private static let rest: Float = 6
    /// Seconds a key goes down until it means holding it.
    static let hold: Float = 0.35

    private var isFree: Bool { journey?.guide?.isFree ?? true }

    func rideFreely(_ dt: Float, _ scene: Scene, _ world: World) {
        ride.cue -= dt
        guard isFree else { return }
        praise(dt, scene)
        let isResting =
            scene.staging.now.rested > Self.rest && scene.kayak.crew == .aboard && !scene.kayak.capsized
        if isResting {
            // Who rests gets the lake without words on it.
            (readoutsLeft, compassLeft) = (min(readoutsLeft, 0), min(compassLeft, 0))
            pointOut(scene, world)
        }
        if ride.meeting != nil { passLena(dt, scene) }
    }

    var isAtRest: Bool { isFree && (scene?.staging.now.rested ?? 0) > Self.rest }

    private func pointOut(_ scene: Scene, _ world: World) {
        let here = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
        for (index, spot) in world.spots.enumerated()
        where !ride.seen.contains(index) && spot.isRight(at: here, scene.weather) {
            ride.seen.insert(index)
            if let time = journey?.time { journey?.keepsakes.note(time) }
            ride.cue = 5 * settings.reading.patience
            sound?.touch(.discover)
        }
    }

    /// One sentence for who beats their own best.
    private func praise(_ dt: Float, _ scene: Scene) {
        let kayak = scene.kayak
        let wind = scene.weather.windDirection * scene.weather.windSpeed
        let moment = Feats.Moment(
            place: SIMD2(kayak.position.x, kayak.position.z), speed: abs(kayak.speed),
            heading: atan2(kayak.forward.x, -kayak.forward.z), strokes: kayak.paddler.strokes,
            isPulling: kayak.paddler.pulled != nil, isOver: kayak.capsized,
            sideWind: wind.x * -kayak.forward.z + wind.y * kayak.forward.x)
        guard let best = ride.feats.update(dt, moment) else { return }
        progress.feats = ride.feats.bests
        let value = Int(best.value.rounded())
        switch best.kind {
        case .glide: say("\(settings.ride.units.short(best.value)) without a stroke. Your longest glide.")
        case .roll: say("Back up in \(value) seconds. Your quickest roll.")
        case .line: say("\(value) seconds straight, with the wind from the side. Your longest line.")
        }
    }

    // MARK: Lena

    /// Some still mornings she is out on her way of the guided day. `roll` is from 0 to 1.
    func setLenaOut(_ scene: Scene, _ world: World, roll: Float = .random(in: 0..<1)) {
        ride = FreeRide()
        ride.feats = Feats(progress.feats)
        let now = scene.weather
        guard now.hour > 5.2, now.hour < 10.5, now.rain < 0.05, now.windSpeed < 4, roll < 0.5 else { return }
        let here = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
        let chapters = world.trip.chapters.prefix(8).enumerated()
        guard
            let near = chapters.filter({ (60...420).contains(simd_distance($0.element.at, here)) })
                .min(by: { simd_distance($0.element.at, here) < simd_distance($1.element.at, here) })
        else { return }
        ride.meeting = near.offset
        scene.meet(at: near.element.at, heading: near.element.start.heading)
        scene.lead?.post = near.element.at
    }

    private func passLena(_ dt: Float, _ scene: Scene) {
        guard let lead = scene.lead, let chapter = ride.meeting else { return }
        let gap = simd_distance(lead.spot, SIMD2(scene.kayak.position.x, scene.kayak.position.z))
        if gap < 32, !ride.hasGreeted {
            ride.hasGreeted = true
            lead.ask(.greet)
        }
        ride.beside = gap < 13 && abs(scene.kayak.speed) < 0.5 ? ride.beside + dt : 0
        guard ride.beside > 2.5 else { return }
        ride.meeting = nil
        halt(on: .pause)
        ask(
            Interface.Question(
                title: "Paddle with Lena?", note: "Her day begins early, and she would like company.",
                no: "Paddle on", yes: "Go with her", cancel: { [self] in resume() }
            ) { [self] in join(chapter, scene) })
    }

    private func join(_ chapter: Int, _ scene: Scene) {
        interface.show(nil)
        fade.through { [self] in
            guard let world else { return }
            leaveMenu(scene)
            let guide = TripGuide(world.trip, from: chapter)
            scene.frozen = false
            scene.begin(at: world.trip.chapters[chapter].start)
            scene.weather = world.trip.chapters[chapter].sky.weather
            prepare(scene)
            meetLead(guide, scene)
            journey?.leap(to: scene.start.place)
            journey?.guide = guide
            interface.stage = .playing
        }
    }

    // MARK: The film camera

    /// A tap changes the view. Held down, a film camera takes over and the boat glides on.
    func pressCamera() { film = FilmHold() }

    func holdCamera(_ dt: Float, isDown: Bool, _ scene: Scene) {
        guard var press = film else { return }
        press.held += dt
        film = press
        if isDown {
            guard press.held > Self.hold, press.from == nil, scene.camera.view != .film else { return }
            film?.from = scene.camera.view
            scene.camera.select(.film)
            interface.isQuiet = true
            return
        }
        film = nil
        if let from = press.from {
            interface.isQuiet = false
            scene.camera.select(from)
        } else {
            nextCamera()
        }
    }
}
