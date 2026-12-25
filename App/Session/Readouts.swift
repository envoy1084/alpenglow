import EngineCore
import Foundation
import simd

/// What the game tells the player while it runs: speed, places, hints and messages.
extension Director {
    /// The page of the graphics tells twice a second what a frame costs.
    func timeChip(_ dt: Float, _ world: World) {
        guard interface.page == .settings(.graphics) else {
            if interface.chip != nil { interface.chip = nil }
            (chipClock, chipAge) = (0, 0)
            return
        }
        chipClock += dt
        guard chipClock > 0.5 else { return }
        let now = world.renderer.governor.milliseconds
        guard now > 0 else { return }
        // The first seconds still hold the page before and the way to this one.
        let before = interface.chip.map(\.before) ?? now
        interface.chip = (now, chipAge < 4 ? now : before)
        chipAge += chipClock
        chipClock = 0
    }

    func travel(_ dt: Float, _ scene: Scene, _ world: World) {
        guard var trip = journey else { return }
        let before = Int(trip.distance / 500)
        for event in trip.update(dt, kayak: scene.kayak, places: world.places) {
            switch event {
            case .near(let place):
                progress.places.insert(place.name)
                announce(place.name, place.kind)
            case .arrived(let stop):
                progress.tourStop = max(stop, progress.tourStop ?? 0)
                sound?.discover(world.tour.stops[stop].name)
                announce(world.tour.stops[stop].name, "Stop \(stop + 1) of \(world.tour.stops.count)")
                scene.lantern = trip.guide?.next?.spot
            }
        }
        journey = trip
        if Int(trip.distance / 500) > before { showReadouts() }
        interface.setCaption(settings.reading.subtitles ? trip.guide?.line : nil)
        let kayak = scene.kayak
        let heading = atan2(kayak.forward.x, -kayak.forward.z)
        if abs(angleDelta(heading - shownHeading)) > 0.6 {
            shownHeading = heading
            showReadouts()
        }
        // The boat surges with each stroke. The number shows its pace, not the surge.
        let pace = abs(kayak.speed)
        readout.speed += (pace - readout.speed) * (1 - exp(-dt * 0.9))
        readout.distance = trip.distance
        readout.heading = heading
        readout.next = trip.next(from: kayak)
        readout.place = SIMD2(kayak.position.x, kayak.position.z)
        readout.hour = scene.weather.hour
        readout.skegDown = scene.controls.skeg > 0.5
        readout.stroke = settings.controlMode == .advanced ? kayak.paddler.call : nil
        readout.blade = settings.controlMode == .advanced ? blade(kayak) : nil
        // A new value lays out the whole interface again, so a hidden one waits. A blade is always in sight.
        if interface.readoutsShown || readout.blade != interface.readout.blade { interface.readout = readout }
        chart(readout.place, scene.lake)
        hints.update(dt, wish: wish)
        for action in hints.learned where !progress.learned.contains(action) { progress.learned.insert(action) }
        let shown =
            settings.ride.hints ? hints.current(kayak, known: progress.learned, mode: settings.controlMode) : []
        interface.setHints(shown.map { interface.hint($0.0, $0.1) })
    }

    private func blade(_ kayak: Kayak) -> Interface.Blade {
        func spot(_ side: Side) -> SIMD2<Float> {
            let blade = kayak.blade(side)
            return SIMD2(blade.x, -blade.z)
        }
        return Interface.Blade(
            left: spot(.left), right: spot(.right),
            isLeftWet: kayak.bladeDepth[0] > 0, isRightWet: kayak.bladeDepth[1] > 0, effort: board.effort,
            steepness: board.steepness, pitch: scene?.controls.pitch ?? 0)
    }

    /// The horizon changes slowly, so it is only drawn afresh every 150 metres.
    func chart(_ place: SIMD2<Float>, _ lake: LakeSurvey, eye: Float = 1) {
        if let charted, simd_distance(charted, place) < 150 { return }
        charted = place
        DispatchQueue.global(qos: .utility).async { [interface] in
            let skyline = Skyline(lake, from: place, eye: eye)
            DispatchQueue.main.async { interface.skyline = skyline }
        }
    }

    func showReadouts() { readoutsLeft = 7 * settings.reading.patience }

    private func announce(_ title: String, _ note: String) {
        interface.name = Interface.Name(title: title, note: note)
        nameLeft = 6 * settings.reading.patience
        showReadouts()
    }

    func say(_ notice: String) {
        interface.notice = notice
        messageLeft = 3.5 * settings.reading.patience
    }

    func expireMessages(_ dt: Float) {
        readoutsLeft -= dt
        nameLeft -= dt
        messageLeft -= dt
        if nameLeft <= 0, interface.name != nil { interface.name = nil }
        if messageLeft <= 0, interface.notice != nil { interface.notice = nil }
        let shown =
            switch settings.ride.readouts {
            case .always: true
            case .fading: readoutsLeft > 0
            case .hidden: false
            }
        if interface.readoutsShown != shown {
            interface.readout = readout
            interface.readoutsShown = shown
        }
    }
}
