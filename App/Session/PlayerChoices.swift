import EngineCore

/// The two files that hold what the player chose.
enum SaveFile: String { case settings = "Settings", keys = "Keys", outfits = "Outfits" }

/// Changes to the display that wait for a word from the player, who may not see a thing any more.
struct SettingTrial {
    static let seconds: Float = 15
    let before: Settings
    var rows: [SettingRow]
    var left = SettingTrial.seconds

    func undone(_ settings: Settings) -> Settings {
        var back = settings
        for row in rows { row.reset(&back, to: before) }
        return back
    }
}

/// Puts the player's choices in place, and keeps them.
extension Director {
    /// `before` is nil when the world has just been loaded.
    func apply(after before: Settings?) {
        rumble.strength = settings.hands.rumble
        sound?.volumes = settings.volumes
        machine.canSmooth = world?.renderer.canSmooth ?? false
        if before?.display != settings.display { windowChanged() }
        if before?.outing.guidedSeason != settings.outing.guidedSeason || before == nil {
            world?.hold(tripIn: settings.outing.guidedSeason ?? .july)
        }
        adoptPicture()
        scene?.kayak.outfit = outfits.worn
        if let before { changeDay(from: before.outing) }
    }

    /// The menu waits in the boathouse.
    var isInRoom: Bool {
        journey == nil && [.title, .menu].contains(interface.stage) && stagedStart == Boathouse.start
    }

    /// The most pictures a second. The room costs so little that it always moves smoothly, whatever the lake is set to.
    var frameRate: Int {
        isInRoom
            ? min(60, machine.refresh)
            : settings.display.frameLimit.rate(on: machine.refresh, step: machine.refreshStep)
    }

    /// Whether every other picture is made from its neighbours.
    var isSmoothing: Bool { settings.display.smoothMotion && machine.canSmooth && world != nil && !isInRoom }

    /// Picture, view and lake.
    func adoptPicture() {
        guard let world else { return }
        world.renderer.framePause = framePause
        do {
            // Of two pictures a frame only one is drawn.
            try world.adopt(settings, limit: isSmoothing ? frameRate / 2 : frameRate, headroom: headroom)
        } catch {
            say("The picture stays as it was. \(error.localizedDescription)")
        }
    }

    /// A day chosen while the boat waits on the water comes at once. What was left alone goes on as it is.
    private func changeDay(from before: Outing) {
        // Between trips the page of the menu sets the sky.
        guard let scene, journey != nil else { return }
        let now = settings.outing
        if now.opening != before.opening { scene.weather = now.opening }
        if now.passing != before.passing || now.changing != before.changing { now.apply(to: &scene.days) }
    }

    // MARK: Trying out

    /// Changes one row. A change that could leave the screen black goes back by itself unless the player keeps it.
    func change(_ row: SettingRow, _ edit: (inout Settings) -> Void) {
        let before = settings
        var next = settings
        edit(&next)
        guard next != before else { return }
        if row.risky {
            var trial = trial ?? SettingTrial(before: before, rows: [])
            if !trial.rows.contains(where: { $0.title == row.title }) { trial.rows.append(row) }
            trial.left = SettingTrial.seconds
            self.trial = trial
        }
        settings = next
    }

    func keepTrial() {
        trial = nil
        unsaved.insert(.settings)
    }

    func undoTrial() {
        guard let trial else { return }
        self.trial = nil
        settings = trial.undone(settings)
    }

    func runTrial(_ dt: Float) {
        trial?.left -= dt
        if let trial, trial.left <= 0 { undoTrial() }
        let left = trial.map { Int($0.left.rounded(.up)) }
        if interface.trialLeft != left { interface.trialLeft = left }
    }

    // MARK: Keeping

    /// A slider passes many values on its way. Only the one it rests on goes to the disk.
    func keepFiles(_ dt: Float) {
        guard !unsaved.isEmpty else { return saveWait = 0 }
        saveWait += dt
        if saveWait > 1 { saveNow() }
    }

    func saveNow() {
        saveWait = 0
        if unsaved.contains(.settings) {
            save(trial?.undone(settings) ?? settings, as: SaveFile.settings.rawValue)
        }
        if unsaved.contains(.keys) { save(bindingSets, as: SaveFile.keys.rawValue) }
        if unsaved.contains(.outfits) { save(outfits, as: SaveFile.outfits.rawValue) }
        unsaved = []
    }
}
