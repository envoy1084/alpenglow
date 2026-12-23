import EngineCore
import Foundation
import Metal
import QuartzCore
import simd

/// Runs the game: what is on screen, what the world does, and what the player's choices change.
@MainActor
final class Director {
    let interface = Interface()
    let saves: SaveFolder
    let gamepad = Gamepad()
    private let rumble = Rumble()

    private(set) var world: World?
    private var journey: Journey?
    private var strokes = StrokeInput()
    private var hints = HintCoach()
    private var fade = Fade()
    private var veil: Float = 0
    private var readoutsLeft: Float = 0
    private var shownHeading: Float = 0
    private var messageLeft: Float = 0
    private var nameLeft: Float = 0
    private var ridingView = CameraRig.View.chase
    private var charted: SIMD2<Float>?
    private var lastWeather: Weather?
    private var restartHeld: Float = 0
    /// Keys, sticks and buttons of the moment, set by the window before each tick.
    var wish = Wish()
    var restartHeldDown = false
    /// Right, up and ahead in metres a second for the photo camera.
    var carry = V3.zero
    /// The next frame is also saved as a picture.
    var pictureWanted = false
    var quit: () -> Void = {}
    /// Runs when the player changes a setting that belongs to the window.
    var windowChanged: () -> Void = {}

    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            interface.settings = settings
            apply()
            save(settings, as: "Settings")
        }
    }
    var bindings: Bindings {
        didSet {
            interface.bindings = bindings
            save(bindings, as: "Keys")
        }
    }
    private(set) var progress: Progress {
        didSet {
            guard progress.tourStop != oldValue.tourStop || progress.learned != oldValue.learned else { return }
            save(progress, as: "Progress")
        }
    }

    init(saves: SaveFolder = .standard) {
        self.saves = saves
        settings = saves.read("Settings") ?? Settings()
        bindings = saves.read("Keys") ?? Bindings()
        progress = saves.read("Progress") ?? Progress()
        interface.settings = settings
        interface.bindings = bindings
        gamepad.changed = { [weak self] in self?.deviceChanged() }
        deviceChanged()
    }

    var scene: Scene? { world?.scene }

    private func save<Value: Encodable>(_ value: Value, as name: String) {
        do { try saves.write(value, as: name) } catch {
            say("Your \(name.lowercased()) could not be saved. \(error.localizedDescription)")
        }
    }

    private func deviceChanged() {
        interface.pad = gamepad.pad
        rumble.attach(gamepad.pad?.controller)
    }

    // MARK: Moving between screens

    func enter(_ world: World) {
        self.world = world
        interface.credits = world.credits
        apply()
        showTitle()
        fade.open(seconds: 1.6)
    }

    private func showTitle() {
        guard let scene else { return }
        stopJourney()
        scene.begin(at: Start.all[0])
        scene.days.pace = 0
        scene.weather = Weather(.fair, hour: 20.45)
        scene.camera.select(.title)
        interface.stage = .title
        interface.show(nil)
    }

    func showMenu() {
        interface.stage = .menu
        interface.show(.main)
    }

    func begin(at start: Start, tourStop: Int? = nil) {
        interface.show(nil)
        fade.through { [self] in
            guard let world else { return }
            let scene = world.scene
            stopJourney()
            scene.weather = settings.outing.opening
            settings.outing.apply(to: &scene.days)
            let guide = tourStop.map { TourGuide(world.tour, from: $0) }
            scene.begin(at: tourStop.map { world.tour.stops[$0].start } ?? start)
            scene.camera.select(settings.view)
            scene.lantern = guide?.next?.spot
            journey = Journey(from: scene.start.place, guide: guide)
            strokes = StrokeInput()
            charted = nil
            interface.stage = .playing
            showReadouts()
        }
    }

    func beginTour(from stop: Int) {
        progress.tourStop = max(stop, progress.tourStop ?? 0)
        begin(at: Start.all[0], tourStop: stop)
    }

    private func stopJourney() {
        progress.distance += journey?.distance ?? 0
        if journey != nil { save(progress, as: "Progress") }
        journey = nil
        scene?.lantern = nil
        scene?.frozen = false
        scene?.kayak.unmanned = false
        scene?.lens = LensSettings()
        scene?.grade = Grade()
        interface.caption = nil
        interface.name = nil
        interface.hints = []
        interface.readoutsShown = false
    }

    func pause() {
        guard interface.stage == .playing, !fade.busy else { return }
        scene?.frozen = true
        interface.stage = .paused
        interface.show(.pause)
        interface.hints = []
    }

    func resume() {
        guard interface.stage == .paused else { return }
        scene?.frozen = false
        interface.stage = .playing
        interface.show(nil)
        showReadouts()
    }

    func leave() {
        interface.show(nil)
        fade.through { [self] in
            showTitle()
            showMenu()
        }
    }

    /// Back to where this trip or the last lantern was.
    func restart() {
        interface.show(nil)
        fade.through { [self] in
            guard let scene, let world else { return }
            scene.frozen = false
            if let guide = journey?.guide {
                scene.begin(at: world.tour.stops[min(guide.reached, world.tour.stops.count) - 1].start)
            } else {
                scene.restart()
            }
            journey = Journey(from: scene.start.place, guide: journey?.guide)
            interface.stage = .playing
            showReadouts()
        }
    }

    func openPhoto() {
        guard let scene, interface.stage == .playing || interface.stage == .paused, !fade.busy else { return }
        ridingView = scene.camera.view
        scene.frozen = true
        scene.camera.photo.take(over: scene.eye)
        scene.camera.select(.photo)
        scene.lens.focus = simd_distance(scene.eye.position, scene.kayak.position)
        interface.stage = .photo
        interface.panelShown = true
        interface.hints = []
        interface.show(.photo)
    }

    func closePhoto() {
        guard let scene, interface.stage == .photo else { return }
        scene.camera.select(ridingView)
        scene.lens = LensSettings()
        scene.grade = Grade()
        scene.kayak.unmanned = false
        scene.frozen = false
        interface.stage = .playing
        interface.show(nil)
        showReadouts()
    }

    /// The panel shows values that live in the scene, which views cannot watch.
    func refreshPanel() { interface.panelVersion += 1 }

    /// Puts a day chosen while the boat waits on the water in place at once.
    func applyOuting() {
        guard let scene, journey != nil else { return }
        scene.weather = settings.outing.opening
        settings.outing.apply(to: &scene.days)
    }

    func nextCamera() {
        guard let scene, interface.stage == .playing else { return }
        scene.camera.next()
        settings.view = scene.camera.view
        hints.used(.camera)
    }

    func toggleSkeg() {
        strokes.skeg.toggle()
        say(strokes.skeg ? "Skeg down" : "Skeg up")
    }

    // MARK: Every frame

    private func apply() {
        guard let world else { return }
        world.renderer.governor.fixed = settings.sharpness.scale
        world.renderer.governor.interval = 1 / Double(settings.framesPerSecond)
        world.scene.camera.width = settings.fieldOfView
        world.scene.camera.reduceMotion = settings.reduceMotion
        rumble.strength = settings.rumble
        windowChanged()
    }

    /// Turns the look by radians, from the mouse or a stick.
    func look(_ change: SIMD2<Float>) {
        var turn = change * settings.lookSpeed
        if settings.invertLook { turn.y = -turn.y }
        scene?.camera.turn(turn)
        if length(change) > 0.02 { hints.used(.lookLeft) }
    }

    func zoom(_ amount: Float) {
        guard let scene else { return }
        if interface.stage == .photo {
            let angles = PhotoCamera.angles
            let fov = scene.camera.photo.fov * exp(-amount * 0.05)
            scene.camera.photo.fov = min(angles.upperBound, max(angles.lowerBound, fov))
        } else if interface.stage == .playing {
            scene.camera.distance *= exp(-amount * 0.04)
        }
    }

    func tick(_ dt: Float) {
        guard let scene, let world else { return }
        if let change = fade.update(dt) { change() }
        let playing = interface.stage == .playing
        if playing {
            scene.controls = strokes.update(dt, wish, kayak: scene.kayak, assist: settings.assist)
            restartHeld = restartHeldDown ? restartHeld + dt : 0
            if restartHeld > 0.7 {
                restartHeld = -100
                restart()
            }
        } else {
            scene.controls = Controls()
        }
        if interface.stage == .photo {
            scene.camera.photo.move(
                carry * dt, CameraSubject(kayak: scene.kayak, swell: scene.swell, lake: scene.lake))
        }
        scene.update(dt)
        focusLens(dt, scene)
        if playing {
            travel(dt, scene, world)
            rumble.update(dt, scene.kayak)
        }
        expireMessages(dt)
    }

    private func focusLens(_ dt: Float, _ scene: Scene) {
        let menu = interface.stage == .menu || interface.stage == .paused
        let wanted: Float = menu ? 0.011 : 0
        veil += (wanted - veil) * (1 - exp(-dt * (settings.reduceMotion ? 30 : 5)))
        scene.lens.veil = veil
        let title = scene.camera.view == .title ? scene.camera.titleLight : 1
        scene.grade.light = fade.light * title
    }

    private func travel(_ dt: Float, _ scene: Scene, _ world: World) {
        guard var trip = journey else { return }
        let before = Int(trip.distance / 500)
        for event in trip.update(dt, kayak: scene.kayak, places: world.places) {
            switch event {
            case .near(let place): announce(place.name, place.kind)
            case .arrived(let stop):
                progress.tourStop = max(stop, progress.tourStop ?? 0)
                announce(world.tour.stops[stop].name, "Stop \(stop + 1) of \(world.tour.stops.count)")
                scene.lantern = trip.guide?.next?.spot
            }
        }
        journey = trip
        if Int(trip.distance / 500) > before { showReadouts() }
        interface.setCaption(settings.subtitles ? trip.guide?.line : nil)
        let kayak = scene.kayak
        let heading = atan2(kayak.forward.x, -kayak.forward.z)
        if abs(angleDelta(heading - shownHeading)) > 0.6 {
            shownHeading = heading
            showReadouts()
        }
        var readout = interface.readout
        // The boat surges with each stroke. The number shows its pace, not the surge.
        let pace = abs(kayak.speed)
        readout.speed += (pace - readout.speed) * (1 - exp(-dt * 0.9))
        readout.distance = trip.distance
        readout.heading = heading
        readout.next = trip.next(from: kayak)
        readout.place = SIMD2(kayak.position.x, kayak.position.z)
        readout.hour = scene.weather.hour
        readout.skegDown = strokes.skeg
        interface.readout = readout
        chart(readout.place, scene.lake)
        hints.update(dt, wish: wish)
        for action in hints.learned where !progress.learned.contains(action) { progress.learned.insert(action) }
        interface.setHints(hints.current(kayak, known: progress.learned).map { interface.hint($0.0, $0.1) })
    }

    /// The horizon changes slowly, so it is only drawn afresh every 150 metres.
    private func chart(_ place: SIMD2<Float>, _ lake: LakeSurvey) {
        if let charted, simd_distance(charted, place) < 150 { return }
        charted = place
        DispatchQueue.global(qos: .utility).async { [interface] in
            let skyline = Skyline(lake, from: place)
            DispatchQueue.main.async { interface.skyline = skyline }
        }
    }

    func showReadouts() { readoutsLeft = 7 }

    private func announce(_ title: String, _ note: String) {
        interface.name = Interface.Name(title: title, note: note)
        nameLeft = 6
        showReadouts()
    }

    func say(_ notice: String) {
        interface.notice = notice
        messageLeft = 3.5
    }

    private func expireMessages(_ dt: Float) {
        readoutsLeft -= dt
        nameLeft -= dt
        messageLeft -= dt
        if nameLeft <= 0, interface.name != nil { interface.name = nil }
        if messageLeft <= 0, interface.notice != nil { interface.notice = nil }
        let shown =
            switch settings.readouts {
            case .always: true
            case .fading: readoutsLeft > 0
            case .hidden: false
            }
        if interface.readoutsShown != shown { interface.readoutsShown = shown }
    }

    // MARK: Pictures

    @discardableResult
    func draw(_ dt: Float, to output: MTLTexture, drawable: CAMetalDrawable? = nil) throws -> MTLCommandBuffer? {
        guard let world else { return nil }
        let weather = world.scene.weather
        // Someone who drags the sun across the sky wants to see it now, not over the next second.
        let jumped = lastWeather.map {
            abs($0.hour - weather.hour) > 0.02 || abs($0.clouds - weather.clouds) > 0.05
        }
        lastWeather = weather
        return try world.renderer.draw(
            world.scene, dt: world.scene.frozen ? 0 : dt, elapsed: dt, output: output, drawable: drawable,
            whole: jumped ?? true)
    }

    /// Draws the current view once more without the panel and saves it.
    func takePicture(width: Int, height: Int) {
        guard let world, interface.stage == .photo else { return }
        do {
            let device = world.renderer.device
            let spec = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            spec.usage = [.renderTarget, .shaderRead]
            guard let texture = device.makeTexture(descriptor: spec) else {
                throw BuildError.resource("Not enough memory for the picture.")
            }
            let command = try draw(1.0 / 60, to: texture)
            command?.waitUntilCompleted()
            let image = try PictureFile.image(texture)
            let url = try PictureFile.next()
            interface.pictures += 1
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = Result { try PictureFile.write(image, to: url) }
                DispatchQueue.main.async {
                    switch result {
                    case .success: self?.say("Saved in Pictures, Alpenglow")
                    case .failure(let error): self?.say(error.localizedDescription)
                    }
                }
            }
        } catch {
            say("The picture was not saved. \(error.localizedDescription)")
        }
    }
}
