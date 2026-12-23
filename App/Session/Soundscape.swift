import EngineCore
import Foundation

/// Plays the world at the loudness the player chose, and hushes the lake while it stands still.
@MainActor
final class Soundscape {
    private let stage: SoundStage
    private var hush: Float = 1
    /// When the last lightning flashed.
    private var flashed: Float?
    private var whistled = false
    private var knocked = 0
    var volumes = Settings.Volumes()
    /// Rehearsals play to a closed door.
    var muted = false

    init(_ stage: SoundStage) { self.stage = stage }

    func start() throws { try stage.start() }

    /// Follows the window: silent while another app is in front.
    func setPaused(_ paused: Bool) throws { if paused { stage.pause() } else { try stage.resume() } }

    func touch(_ touch: SoundStage.Touch) { stage.touch(touch) }
    func discover(_ place: String) { stage.discover(place) }

    /// `progress` is the share of the tour that is done.
    func update(_ dt: Float, _ scene: Scene, progress: Float) {
        hush += ((scene.frozen ? 0 : 1) - hush) * (1 - exp(-dt * 4))
        stage.journey = progress
        // The boat keeps its speed while the world is held, so its water would go on rushing.
        stage.levels = Levels(
            master: muted ? 0 : volumes.master, water: volumes.water * hush,
            nature: volumes.nature * (0.3 + 0.7 * hush), music: volumes.music)
        if let strike = scene.farShore.storm.strike, strike.time != flashed {
            flashed = strike.time
            stage.lightning(at: strike.place)
        }
        let steamer = scene.steamer
        if steamer.whistling, !whistled { stage.whistle(at: V3(steamer.place.x, 9, steamer.place.y)) }
        whistled = steamer.whistling
        if let knock = scene.moorings.knock, knock.count != knocked {
            knocked = knock.count
            stage.knock(knock.rock ? .rock : .wood, at: knock.place, speed: knock.speed)
        }
        stage.update(scene, eye: scene.eye, dt: dt)
        scene.camera.beat = stage.score.bar.map { FilmCamera.Beat(bar: $0.length, left: $0.left) }
    }
}
