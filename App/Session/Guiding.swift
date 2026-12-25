import EngineCore
import Foundation

/// What the guided day changes in the game: the light, the keys that show, the evening and the end.
extension Director {
    /// Whether the player does anything at all right now.
    var isActive: Bool {
        !(settings.controlMode == .advanced ? direct.actions : wish.actions).isEmpty || lookWait > 0
    }

    /// The guided day sets the hour itself, and so early in the morning no steamer runs.
    func prepare(_ scene: Scene) {
        (scene.days.pace, scene.days.holds) = (0, true)
        scene.steamer.rest(at: .iseltwald)
    }

    /// Lena waits a little ahead, her bow the way it will go.
    func meetLead(_ guide: TripGuide, _ scene: Scene) {
        guard !guide.isFree else { return scene.part() }
        let way = guide.post - guide.way.point(0)
        scene.meet(at: guide.post, heading: atan2(way.x, -way.y) + 0.9)
    }

    /// What she says with the paddle.
    private func gesture(_ event: TripGuide.Event, _ guide: TripGuide, _ lead: Lead) {
        switch event {
        case .began(let chapter) where chapter > guide.first:
            if let next = guide.next { lead.ask(.point, towards: next.at) }
        case .met(0), .finished: lead.ask(.greet)
        case .strayed: lead.ask(.knock)
        default: break
        }
    }

    func follow(_ event: TripGuide.Event, _ trip: inout Journey, _ scene: Scene) {
        if let guide = trip.guide, let lead = scene.lead { gesture(event, guide, lead) }
        switch event {
        case .began(let chapter):
            progress.chapter = max(chapter, progress.chapter ?? 0)
            trip.keepsakes.note(trip.time)
            if trip.guide?.isHushed == true {
                // Company for those who stop: two grebes come up to the left of the bow.
                let there = scene.kayak.point([-9, 0, -21])
                scene.wildlife.surface(at: [there.x, there.z])
            }
        case .reached: trip.keepsakes.note(trip.time)
        case .met, .strayed: break
        case .cut: goToEvening()
        case .finished:
            scene.steamer.castOff()
            settings.outing.apply(to: &scene.days)
        }
    }

    /// The guided day brings its own light.
    func shine(_ scene: Scene) {
        guard let guide = journey?.guide else { return }
        let signs = settings.ride.signs
        scene.beacons = signs == .none ? [] : guide.beacons
        scene.lane = signs == .all ? guide.lane : nil
        scene.lead?.post = guide.post
        guard !guide.isFree else { return }
        if guide.isHushed { (readoutsLeft, compassLeft) = (0, 0) }
        scene.squall = guide.sky.squall
        let season = scene.weather.dayOfYear
        scene.weather = guide.sky.weather
        scene.weather.dayOfYear = season
    }

    /// The keys to show now. A guided day says it in words first and shows the keys to who takes long.
    func hintsNow(_ kayak: Kayak) -> [([Action], String)] {
        guard settings.ride.hints, !interface.isQuiet else { return [] }
        let needsHelp = kayak.capsized || kayak.crew != .aboard || kayak.bilge.litres > 0
        guard !needsHelp, let guide = journey?.guide, !guide.isFree else {
            return hints.current(kayak, known: progress.learned, mode: settings.controlMode)
        }
        if guide.isAway { return [([.restart], "Hold to go back to Lena")] }
        return guide.prompt.map { [$0.keys(settings.controlMode)] } ?? []
    }

    /// From the morning into the evening, over a few words on black.
    private func goToEvening() {
        guard let world, let guide = journey?.guide else { return }
        let chapter = guide.chapter + 1
        fade.through(hold: world.trip.cut.seconds) { [self] in
            interface.card = world.trip.cut.card
            interface.caption = nil
            guard interface.stage == .playing, var trip = journey, trip.guide != nil else { return }
            let now = world.trip.chapters[chapter]
            world.scene.weather = now.sky.weather
            world.scene.begin(at: now.start)
            world.scene.steamer.castOff()
            trip.guide = TripGuide(world.trip, from: chapter)
            trip.leap(to: now.at)
            trip.guide.map { meetLead($0, world.scene) }
            journey = trip
        }
    }
}

extension Trip.Prompt {
    fileprivate func keys(_ mode: Settings.ControlMode) -> ([Action], String) {
        let isAdvanced = mode == .advanced
        switch self {
        case .forward:
            return isAdvanced ? ([.pullLeft, .pullRight], "One stroke each") : ([.forward], "One stroke")
        case .turn:
            return isAdvanced
                ? ([.placeWide, .pullLeft, .pullRight], "Wide strokes turn")
                : ([.left, .right], "One tap, one turn")
        case .look: return ([.lookDown], "Look down")
        case .turnMoving:
            return isAdvanced
                ? ([.placeWide, .pullLeft, .pullRight], "Wide strokes on one side")
                : ([.forward, .left, .right], "Together")
        case .skeg: return ([.skeg], "Skeg down")
        }
    }
}
