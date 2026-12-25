import AppKit
import EngineCore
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
    var journey: Journey?
    var strokes = StrokeInput()
    var board = StrokeBoard()
    var keeper = HeadingKeeper()
    var hints = HintCoach()
    var sounds = SoundWords()
    private(set) var fade = Fade()
    private var veil: Float = 0
    /// What the instruments say now. The interface only gets it while someone can see it.
    var readout = Interface.Readout()
    var readoutsLeft: Float = 0
    var compassLeft: Float = 0
    var shownHeading: Float = 0
    var messageLeft: Float = 0
    var nameLeft: Float = 0
    var ridingView = CameraRig.View.seated
    /// Where photo mode was opened from, and the hour it goes back to.
    var cameFromPause = false
    var hourBefore: Float = 12
    /// The view of the trip that waits, while a menu page shows something else.
    var waitingView: CameraRig.View?
    var charted: SIMD2<Float>?
    /// Where the boat lies behind the menu, on which page, and how long another place has been in focus.
    var stagedStart: Start?
    var stagedPage: Interface.Page?
    var stageWait: Float = 0
    var show = StrokeShow()
    lazy var room = RoomStage(progress.rest)
    var departure: Departure?
    private var titleLeft: Float = 0
    /// Frames and seconds since they were last counted.
    var counted: (frames: Int, time: Float, longest: Float) = (0, 0, 0)
    /// Where the pointer lay when a key moved the focus. Until it moves, the keys lead.
    var restingPointer: NSPoint?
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
    var progress: Progress {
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
        interface.stage = .title
        interface.show(nil)
        enterRoom(scene)
        // The doors stand as far open as they do in the last picture of the loading screen, and go on from there.
        scene.boathouse.doors = LoadingView.ajar
        titleLeft = 3.6
    }

    /// The boat lies in its house. What the page wants to show follows in the next frame.
    func enterRoom(_ scene: Scene) {
        scene.days.pace = 0
        scene.weather = room.weather
        scene.begin(at: Boathouse.start)
        scene.boathouse.tied = true
        scene.kayak.unmanned = true
        scene.camera.select(.menu)
        scene.camera.menu.stand(at: Boathouse.View.main.camera, atOnce: true)
        stagedStart = Boathouse.start
        chart(Boathouse.start.place, scene.lake)
    }

    /// Puts another picture behind the menu, through a short moment of dark.
    func dip(_ change: @escaping () -> Void) { fade.through(quick: true, change) }
    func fadeOut(_ change: @escaping () -> Void) { fade.through(change) }
    /// Through the white of the open doors.
    func glare(_ change: @escaping () -> Void) { fade.through(bright: true, change) }

    /// Hands over the paddle.
    private func start(_ scene: Scene, guide: TourGuide? = nil) {
        journey = Journey(from: SIMD2(scene.kayak.position.x, scene.kayak.position.z), guide: guide)
        strokes = StrokeInput()
        board = StrokeBoard()
        keeper = HeadingKeeper()
        readout.speed = 0
        charted = nil
        interface.stage = .playing
        showReadouts()
        showCompass()
    }

    func showMenu() {
        interface.stage = .menu
        interface.stop = max(0, min(progress.tourStop ?? 0, (world?.tour.stops.count ?? 2) - 2))
        interface.show(.main)
    }

    /// `weather` is nil for the day the player picked.
    func begin(at start: Start, tourStop: Int? = nil, weather: Weather? = nil) {
        // For a start close by, the water outside is the place itself, and nothing has to be put anywhere.
        let isHere =
            simd_distance(start.place, Boathouse.start.place) < 250 && settings.cameras.view == .seated
        let sky = weather ?? settings.outing.opening
        depart(isHere: isHere, in: sky) { [self] in
            guard let world else { return }
            let scene = world.scene
            let isOut = isHere && departure?.isAboard == true
            stopJourney()
            departure = nil
            scene.weather = sky
            settings.outing.apply(to: &scene.days)
            let guide = tourStop.map { TourGuide(world.tour, from: $0) }
            if isOut {
                scene.adopt(start)
            } else {
                scene.begin(at: start)
                scene.camera.select(settings.cameras.view)
            }
            scene.lantern = guide?.next?.spot
            self.start(scene, guide: guide)
        }
    }

    func beginTour(from stop: Int) {
        guard let stops = world?.tour.stops, stops.indices.contains(stop) else { return }
        progress.tourStop = max(stop, progress.tourStop ?? 0)
        begin(at: stops[stop].start, tourStop: stop)
    }

    /// What the page of a trip is for.
    func goOut(_ kind: Interface.Trip) {
        switch kind {
        case .guided: beginTour(from: interface.stop)
        case .free: begin(at: interface.start)
        }
    }

    /// From where the last trip ended, in the light it ended in.
    func goOn(_ rest: Progress.Rest) {
        var weather = Weather(rest.weather, hour: rest.hour)
        weather.dayOfYear = rest.season.dayOfYear
        begin(
            at: Start(name: rest.near, note: "", place: rest.place, heading: rest.heading), tourStop: rest.stop,
            weather: weather)
    }

    /// Writes the trip into the journal, also when the game ends in the middle of it.
    func bankJourney() {
        guard let journey else { return }
        if journey.distance > Progress.shortest, let scene, !scene.kayak.capsized, scene.kayak.crew == .aboard {
            progress.rest = resting(journey, scene)
        }
        progress.add(journey)
        self.journey = nil
    }

    private func resting(_ journey: Journey, _ scene: Scene) -> Progress.Rest {
        let kayak = scene.kayak
        let spot = SIMD2(kayak.position.x, kayak.position.z)
        let near = world?.places.filter { !$0.isPeak }.min {
            simd_distance($0.spot, spot) < simd_distance($1.spot, spot)
        }
        let isClose = near.map { simd_distance($0.spot, spot) < 1200 } ?? false
        let day = settings.outing
        return Progress.Rest(
            place: spot, heading: atan2(kayak.forward.x, -kayak.forward.z),
            near: isClose ? "off \(near!.name)" : "far out on the lake", hour: scene.weather.hour,
            weather: day.weather, season: day.season, stop: journey.guide.map { $0.reached - 1 }, when: Date())
    }

    private func stopJourney() {
        bankJourney()
        waitingView = nil
        scene?.camera.aside = 0
        scene?.lantern = nil
        scene?.frozen = false
        scene?.boathouse.tied = false
        scene?.boathouse.lamps = .zero
        scene?.boathouse.sunLamp = nil
        scene?.kayak.unmanned = false
        scene?.lens = LensSettings()
        scene?.grade = Grade()
        interface.caption = nil
        interface.name = nil
        interface.hints = []
        interface.readoutsShown = false
        interface.compassShown = false
        interface.isQuiet = false
    }

    func pause() {
        guard interface.stage == .playing, !fade.busy else { return }
        halt(on: .pause)
    }

    func halt(on page: Interface.Page) {
        scene?.frozen = true
        interface.stage = .paused
        interface.readout = readout
        interface.show(page)
        interface.hints = []
    }

    func resume() {
        guard interface.stage == .paused else { return }
        if interface.page == .map { closeMap() } else { paddleOn() }
    }

    func paddleOn() {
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
            room = RoomStage(progress.rest)
            if let scene { enterRoom(scene) }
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
            readout.speed = 0
            interface.stage = .playing
            showReadouts()
            showCompass()
        }
    }

    private func askToRestart() {
        pause()
        guard interface.stage == .paused else { return }
        ask(
            Interface.Question(
                title: "Start again?", note: "You go back to where this trip began, or to the last lantern.",
                no: "Paddle on", yes: "Start again", cancel: { [self] in resume() }
            ) { [self] in restart() })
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
            scene.controls = paddling(dt, scene)
            restartHeld = restartHeldDown ? restartHeld + dt : 0
            if restartHeld > 0.7 {
                restartHeld = -100
                askToRestart()
            }
        } else {
            switch interface.stage {
            case .menu: scene.controls = demonstrate(dt, scene)
            case .leaving: scene.controls = leaveRoom(dt, scene)
            default: scene.controls = Controls()
            }
        }
        if interface.stage == .menu || interface.stage == .paused { stageMenu(dt) }
        if interface.stage == .title {
            room.light(dt, scene.boathouse, [0.3, 0, 0, 0], atOnce: interface.isStill)
            titleLeft -= dt
            if titleLeft < 0 { showMenu() }
        }
        if interface.stage == .photo {
            scene.camera.photo.move(carry * dt, scene.subject)
        }
        scene.update(dt)
        sound?.update(dt, scene, progress: journey?.guide?.progress ?? 0)
        interface.setEye(
            interface.stage == .title || interface.stage == .menu || interface.stage == .paused
                ? EyeFrame(scene.eye, aspect: interface.aspect) : nil)
        count(dt)
        focusLens(dt, scene)
        if playing {
            travel(dt, scene, world)
            rumble.update(dt, scene.kayak)
        }
        expireMessages(dt)
    }

    private func focusLens(_ dt: Float, _ scene: Scene) {
        // Long lists of words read better over a soft picture.
        let isSoft = interface.page == .journal
        veil += ((isSoft ? 0.009 : 0) - veil) * (1 - exp(-dt * (settings.reading.reduceMotion ? 30 : 5)))
        scene.lens.veil = veil
        scene.grade.light = fade.isBright ? 1 : fade.light
        let glare = Double(fade.glare)
        if interface.glare != glare { interface.glare = glare }
    }

    // MARK: Pictures

    @discardableResult
    func draw(
        _ dt: Float, to output: MTLTexture, between: MTLTexture? = nil, drawable: CAMetalDrawable? = nil
    ) throws -> MTLCommandBuffer? {
        guard let world else { return nil }
        let weather = world.scene.weather
        // Someone who drags the sun across the sky wants to see it now, not over the next second.
        let jumped = lastWeather.map {
            // At midnight the clock starts again, the sun does not.
            abs(remainder($0.hour - weather.hour, 24)) > 0.02 || abs($0.clouds - weather.clouds) > 0.05
        }
        lastWeather = weather
        return try world.renderer.draw(
            world.scene, dt: world.scene.frozen ? 0 : dt, elapsed: dt, output: output, drawable: drawable,
            whole: jumped ?? true, middle: between)
    }
}
