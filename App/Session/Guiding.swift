import EngineCore
import Foundation
import simd

/// What the guided day changes in the game: the light, the keys that show, the evening and the end.
extension Director {
    /// Off the shore beyond the falls.
    private static let leadsHome = SIMD2<Float>(3640, -2330)

    /// Whether the player does anything at all right now.
    var isActive: Bool {
        !(settings.controlMode == .advanced ? direct.actions : wish.actions).isEmpty || lookWait > 0
    }

    /// The guided day sets the hour itself, and so early in the morning no steamer runs.
    func prepare(_ scene: Scene) {
        (scene.days.pace, scene.days.holds) = (0, true)
        scene.steamer.rest(at: .iseltwald)
    }

    /// Nothing else happens while she speaks, while someone learns, or on the quiet part of the way.
    func openStage(_ playing: Bool, _ scene: Scene) {
        let guide = journey?.guide
        let isBusy =
            guide.map { !$0.isFree && ($0.isLearning || $0.isHushed || $0.isAway || $0.line != nil) } ?? false
        scene.staging.isOpen = playing && !isBusy
        scene.staging.now.isGuided = guide?.isFree == false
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
            if guide.isCalling {
                lead.ask(.greet)
            } else if let next = guide.next {
                lead.ask(.point, towards: next.at)
            }
        case .met(0), .finished: lead.ask(.greet)
        case .strayed: lead.ask(.knock)
        default: break
        }
    }

    func follow(_ event: TripGuide.Event, _ trip: inout Journey, _ scene: Scene) {
        if let guide = trip.guide, let lead = scene.lead { gesture(event, guide, lead) }
        switch event {
        case .began(let chapter):
            guard trip.guide?.trip.isLesson != true else { return }
            progress.chapter = max(chapter, progress.chapter ?? 0)
            trip.keepsakes.note(trip.time)
            if trip.guide?.trip.chapters[chapter].meetsSteamer == true { scene.steamer.whistle() }
            if trip.guide?.isHushed == true {
                // Company for those who stop: two grebes come up to the left of the bow.
                let there = scene.kayak.point([-9, 0, -21])
                scene.wildlife.surface(at: [there.x, there.z])
            }
        case .reached: trip.keepsakes.note(trip.time)
        case .told(let tale): progress.heard.insert(tale)
        case .met, .strayed: break
        case .cut: goToEvening()
        case .finished:
            scene.steamer.castOff()
            settings.outing.apply(to: &scene.days)
            if trip.guide?.trip.isLesson == true { return offerDay() }
            (untilLookBack, stillness) = (Self.offer, 0)
        }
    }

    /// The guided day brings its own light.
    func shine(_ scene: Scene) {
        guard let guide = journey?.guide else { return }
        let signs = settings.ride.signs
        scene.beacons = signs == .none ? [] : guide.beacons
        scene.lane = signs == .all ? guide.lane : nil
        scene.lead?.post = guide.post
        scene.lead?.isTalking = guide.isTalking && !guide.isFree
        guard !guide.isFree else {
            if let lead = scene.lead, !lead.body.habits.isSaying { sendHome(lead, scene) }
            return
        }
        if guide.isHushed { (readoutsLeft, compassLeft) = (0, 0) }
        scene.squall = guide.sky.squall
        scene.steamer.keep(guide.steamer)
        scene.weather = guide.sky.weather
    }

    /// The keys to show now. A guided day says it in words first and shows the keys to who takes long.
    func hintsNow(_ kayak: Kayak) -> [([Action], String)] {
        guard settings.ride.hints, !interface.isQuiet else { return [] }
        if ride.cue > 0 { return [([.photo], "Worth a picture")] }
        let needsHelp = kayak.capsized || kayak.crew != .aboard || kayak.bilge.litres > 0
        guard !needsHelp, let guide = journey?.guide else {
            return isAtRest && !needsHelp
                ? [] : hints.current(kayak, known: progress.learned, mode: settings.controlMode)
        }
        // Who has come to the end of the day needs no more lessons on the way home.
        guard !guide.isFree else { return [] }
        if guide.isAway { return [([.restart], "Hold to go back to Lena")] }
        return guide.prompt.map { [$0.keys(settings.controlMode)] } ?? []
    }

    /// Who can paddle now may go on with her at once.
    private func offerDay() {
        progress.canPaddle = true
        halt(on: .pause)
        ask(
            Interface.Question(
                title: "Come with Lena?",
                note:
                    "She paddles to Giessbach today. It takes about twenty minutes. Or stay here, and paddle where you like.",
                no: "Stay here", yes: "Go with her", cancel: { [self] in resume() }
            ) { [self] in
                interface.show(nil)
                beginTrip(from: 0)
            })
    }

    /// She lives at Giessbach. Once the day is over she paddles off round the corner.
    private func sendHome(_ lead: Lead, _ scene: Scene) {
        lead.post = Self.leadsHome
        let away = simd_distance(lead.spot, SIMD2(scene.kayak.position.x, scene.kayak.position.z))
        if away > 260 || simd_distance(lead.spot, Self.leadsHome) < 12 { scene.part() }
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
        case .left: return isAdvanced ? ([.placeWide, .pullRight], "Turns left") : ([.left], "Turns left")
        case .right: return isAdvanced ? ([.placeWide, .pullLeft], "Turns right") : ([.right], "Turns right")
        case .back: return isAdvanced ? ([.pushLeft, .pushRight], "Backwards") : ([.back], "Backwards")
        case .gaze: return ([.lookLeft, .lookRight], "Look around")
        case .look: return ([.lookDown], "Look down")
        case .lean: return isAdvanced ? ([.edgeLeft, .edgeRight], "Lean") : ([.leanLeft, .leanRight], "Lean")
        case .brace:
            return isAdvanced
                ? ([.placeSupport, .pullLeft, .pullRight], "Lay the blade flat") : ([.brace], "Hold")
        case .turnMoving:
            return isAdvanced
                ? ([.placeWide, .pullLeft, .pullRight], "Wide strokes on one side")
                : ([.forward, .left, .right], "Together")
        case .roll: return ([.roll], "Hold")
        case .skeg: return ([.skeg], "Skeg down")
        }
    }
}
