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
    let rumble = Rumble()
    private(set) var sound: Soundscape?

    private(set) var world: World?
    private(set) var journey: Journey?
    private var strokes = StrokeInput()
    private var board = StrokeBoard()
    private var hints = HintCoach()
    private(set) var fade = Fade()
    private var veil: Float = 0
    private var readoutsLeft: Float = 0
    private var shownHeading: Float = 0
    private var messageLeft: Float = 0
    private var nameLeft: Float = 0
    var ridingView = CameraRig.View.chase
    /// The view of the trip that waits, while a menu page shows something else.
    var waitingView: CameraRig.View?
    private var charted: SIMD2<Float>?
    /// Where the boat lies behind the menu, on which page, and how long another place has been in focus.
    var stagedStart: Start?
    var stagedPage: Interface.Page?
    var stageWait: Float = 0
    var show = StrokeShow()
    private var chipClock: Float = 0
    private var chipAge: Float = 0
    private var lastWeather: Weather?
    private var restartHeld: Float = 0
    /// Keys, sticks and buttons of the moment, set by the window before each tick.
    var wish = Wish()
    /// The same for a player who calls every stroke.
    var direct = DirectWish()
    var restartHeldDown = false
    /// Right, up and ahead in metres a second for the photo camera.
    var carry = V3.zero
    /// The next frame is also saved as a picture.
    var pictureWanted = false
    var quit: () -> Void = {}
    /// Runs when the player changes a setting that belongs to the window.
    var windowChanged: () -> Void = {}

    /// Where the settings and the keys are kept, and which of them the disk does not have yet.
    var unsaved: Set<SaveFile> = []
    var saveWait: Float = 0
    /// Rows changed on trial. They go back unless the player keeps them.
    var trial: SettingTrial?
    /// What this Mac and its display can do. The window finds out.
    var machine = SettingRow.Machine() { didSet { if machine != oldValue { interface.machine = machine } } }
    /// Least seconds between two frames, when the display's own rate is not the one wanted.
    var framePause: Double = 0
    /// How many times brighter than white the display goes right now.
    var headroom: Float = 1 {
        didSet { if abs(headroom - oldValue) > 0.01 { adoptPicture() } }
    }

    var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            interface.settings = settings
            apply(after: oldValue)
            unsaved.insert(.settings)
        }
    }
    var bindingSets: BindingSets {
        didSet {
            guard bindingSets != oldValue else { return }
            interface.bindingSets = bindingSets
            unsaved.insert(.keys)
        }
    }
    /// The boat, the paddle and the clothes, and the outfits kept for another day.
    var outfits: OutfitBook {
        didSet {
            guard outfits != oldValue else { return }
            interface.outfits = outfits
            scene?.kayak.outfit = outfits.worn
            unsaved.insert(.outfits)
        }
    }
    /// The keys of the controls in use.
    var bindings: Bindings {
        get { bindingSets[settings.controlMode] }
        set { bindingSets[settings.controlMode] = newValue }
    }
    private(set) var progress: Progress {
        didSet {
            guard progress != oldValue else { return }
            interface.progress = progress
            save(progress, as: "Progress")
        }
    }

    init(saves: SaveFolder = .standard) {
        self.saves = saves
        settings = saves.read("Settings", over: Settings())
        bindingSets = saves.read("Keys") ?? BindingSets()
        outfits = saves.read(SaveFile.outfits.rawValue) ?? OutfitBook()
        progress = saves.read("Progress", over: Progress())
        interface.settings = settings
        interface.bindingSets = bindingSets
        interface.outfits = outfits
        interface.progress = progress
        gamepad.changed = { [weak self] in self?.deviceChanged() }
        deviceChanged()
    }

    var scene: Scene? { world?.scene }

    func save<Value: Encodable>(_ value: Value, as name: String) {
        do { try saves.write(value, as: name) } catch {
            say("Your \(name.lowercased()) could not be saved. \(error.localizedDescription)")
        }
    }

    private func deviceChanged() {
        interface.pad = gamepad.pad
        machine.hasPad = gamepad.pad != nil
        rumble.attach(gamepad.pad?.controller)
    }

    // MARK: Moving between screens

    func enter(_ world: World) {
        self.world = world
        interface.credits = world.credits
        interface.marks = world.places.map { place in
            let ground = world.scene.lake.basin.height(place.x, place.z)
            return Interface.Mark(
                name: place.name, place: V3(place.x, place.isPeak ? ground : max(3, ground), place.z),
                isPeak: place.isPeak)
        }
        DispatchQueue.global(qos: .utility).async { [interface, lake = world.scene.lake] in
            let shape = LakeShape(lake)
            DispatchQueue.main.async { interface.lakeShape = shape }
        }
        sound = Soundscape(world.sound)
        apply(after: nil)
        showTitle()
        fade.open(seconds: 1.6)
    }

    func showTitle() {
        guard let scene else { return }
        stopJourney()
        scene.begin(at: Start.all[0])
        scene.days.pace = 0
        scene.weather = OpeningCamera.weather
        scene.camera.select(.title)
        stagedStart = nil
        let first = OpeningCamera.place
        chart(SIMD2(first.x, first.z), scene.lake, eye: first.y)
        interface.stage = .title
        interface.show(nil)
    }

    /// Puts another picture behind the menu, through a short moment of dark.
    func dip(_ change: @escaping () -> Void) { fade.through(quick: true, change) }

    /// The opening has flown into the seat. The trip starts in the picture on screen, without a cut.
    private func takeSeat(_ scene: Scene) {
        scene.camera.sitDown()
        settings.outing.apply(to: &scene.days)
        start(scene)
    }

    /// Hands over the paddle.
    private func start(_ scene: Scene, guide: TourGuide? = nil) {
        journey = Journey(from: scene.start.place, guide: guide)
        strokes = StrokeInput()
        board = StrokeBoard()
        interface.readout.speed = 0
        charted = nil
        interface.stage = .playing
        showReadouts()
    }

    /// The picture of the menu comes through the dark, from wherever the opening has flown.
    func showMenu() {
        stagedStart = nil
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
            scene.camera.select(settings.cameras.view)
            scene.lantern = guide?.next?.spot
            self.start(scene, guide: guide)
        }
    }

    func beginTour(from stop: Int) {
        progress.tourStop = max(stop, progress.tourStop ?? 0)
        begin(at: Start.all[0], tourStop: stop)
    }

    /// Writes the trip into the journal, also when the game ends in the middle of it.
    func bankJourney() {
        if let journey { progress.add(journey) }
        journey = nil
    }

    private func stopJourney() {
        bankJourney()
        waitingView = nil
        scene?.camera.aside = 0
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
        if let scene { leaveMenu(scene) }
        scene?.frozen = false
        interface.stage = .playing
        interface.show(nil)
        showReadouts()
    }

    func leave() {
        interface.show(nil)
        fade.through { [self] in
            stopJourney()
            stagedStart = nil
            showMenu()
        }
    }

    /// Back to where this trip or the last lantern was.
    func restart() {
        interface.show(nil)
        fade.through { [self] in
            guard let scene, let world else { return }
            leaveMenu(scene)
            if let journey { progress.add(journey) }
            scene.frozen = false
            if let guide = journey?.guide {
                scene.begin(at: world.tour.stops[min(guide.reached, world.tour.stops.count) - 1].start)
            } else {
                scene.restart()
            }
            journey = Journey(from: scene.start.place, guide: journey?.guide)
            interface.readout.speed = 0
            interface.stage = .playing
            showReadouts()
        }
    }

    func nextCamera() {
        guard let scene, interface.stage == .playing else { return }
        scene.camera.next()
        settings.cameras.view = scene.camera.view
        hints.used(.camera)
    }

    func toggleSkeg() {
        strokes.skeg.toggle()
        board.skeg = strokes.skeg
        say(strokes.skeg ? "Skeg down" : "Skeg up")
    }

    /// Steps through easy, steady, hard and all out. `around` starts again after the last.
    func changeEffort(_ step: Int, around: Bool = false) {
        let levels: [(Float, String)] = [(0.35, "Easy"), (0.62, "Steady"), (0.85, "Hard"), (1, "All out")]
        let now = levels.firstIndex { $0.0 >= board.effort - 0.01 } ?? 0
        let next = around ? (now + step) % levels.count : min(levels.count - 1, max(0, now + step))
        board.effort = levels[next].0
        say("\(levels[next].1) strokes")
    }

    func changeShaft() {
        board.steepness = board.steepness > 0.5 ? 0.1 : 0.9
        say(board.steepness > 0.5 ? "High shaft: short, strong strokes" : "Low shaft: relaxed strokes")
    }

    // MARK: Every frame

    /// Turns the look by radians, from the mouse or a stick.
    func look(_ change: SIMD2<Float>) {
        let taste = settings.cameras
        var turn = change * SIMD2(taste.speedX, taste.speedY)
        if taste.invertX { turn.x = -turn.x }
        if taste.invertY { turn.y = -turn.y }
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
            // Kept, so the next trip starts from where the player likes to look.
            let reach = Settings.Cameras.distances
            let distance = settings.cameras.distance * exp(-amount * 0.04)
            settings.cameras.distance = min(reach.upperBound, max(reach.lowerBound, distance))
        }
    }

    func tick(_ dt: Float) {
        keepFiles(dt)
        runTrial(dt)
        guard let scene, let world else { return }
        if let change = fade.update(dt) { change() }
        let playing = interface.stage == .playing
        if playing {
            scene.controls =
                settings.controlMode == .advanced
                ? board.update(dt, direct, kayak: scene.kayak, assist: settings.ride.assist)
                : strokes.update(dt, wish, kayak: scene.kayak, assist: settings.ride.assist)
            scene.controls.assist = settings.ride.balance
            restartHeld = restartHeldDown ? restartHeld + dt : 0
            if restartHeld > 0.7 {
                restartHeld = -100
                restart()
            }
        } else {
            scene.controls = interface.stage == .menu ? demonstrate(dt, scene) : Controls()
        }
        if interface.stage == .menu || interface.stage == .paused { stageMenu(dt) }
        if interface.stage == .photo {
            scene.camera.photo.move(carry * dt, scene.subject)
        }
        scene.update(dt)
        if interface.stage == .title, scene.camera.opening.isOver { takeSeat(scene) }
        sound?.update(dt, scene, progress: journey?.guide?.progress ?? 0)
        interface.setEye(
            interface.stage == .title || interface.stage == .menu || interface.stage == .paused
                ? EyeFrame(scene.eye, aspect: interface.aspect) : nil)
        timeChip(dt, world)
        focusLens(dt, scene)
        if playing {
            travel(dt, scene, world)
            rumble.update(dt, scene.kayak)
        }
        expireMessages(dt)
    }

    private func focusLens(_ dt: Float, _ scene: Scene) {
        // Long lists of words read better over a soft picture.
        let isSoft = interface.page == .credits || interface.page == .journal
        veil += ((isSoft ? 0.009 : 0) - veil) * (1 - exp(-dt * (settings.reading.reduceMotion ? 30 : 5)))
        scene.lens.veil = veil
        scene.grade.light = fade.light
    }

    /// The page of the graphics tells twice a second what a frame costs.
    private func timeChip(_ dt: Float, _ world: World) {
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

    private func travel(_ dt: Float, _ scene: Scene, _ world: World) {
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
        readout.stroke = settings.controlMode == .advanced ? kayak.paddler.call : nil
        readout.blade = settings.controlMode == .advanced ? blade(kayak) : nil
        interface.readout = readout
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

    private func expireMessages(_ dt: Float) {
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
}
