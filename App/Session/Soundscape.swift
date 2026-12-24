import EngineCore
import Foundation

/// Plays the world at the loudness the player chose, and hushes the lake while it stands still.
@MainActor
final class Soundscape {
    private let stage: SoundStage
    private var hush: Float = 1
    var volumes = Settings.Volumes()
    /// Rehearsals play to a closed door.
    var muted = false

    init(_ stage: SoundStage) { self.stage = stage }

    func start() throws { try stage.start() }

    /// Follows the window: silent while another app is in front, unless the player wants to go on listening.
    func setPaused(_ paused: Bool) throws {
        if paused { if volumes.silentInBackground { stage.pause() } } else { try stage.resume() }
    }

    func touch(_ touch: SoundStage.Touch) { stage.touch(touch) }
    func discover(_ place: String) { stage.discover(place) }

    /// `progress` is the share of the tour that is done.
    func update(_ dt: Float, _ scene: Scene, progress: Float) {
        hush += ((scene.frozen ? 0 : 1) - hush) * (1 - exp(-dt * 4))
        stage.journey = progress
        // The boat keeps its speed while the world is held, so its water would go on rushing.
        stage.levels = Levels(
            master: muted ? 0 : volumes.master, water: volumes.water * hush, paddle: volumes.paddle * hush,
            voice: volumes.voice * hush, wildlife: volumes.wildlife * (0.3 + 0.7 * hush),
            nature: volumes.nature * (0.3 + 0.7 * hush), music: volumes.music, interface: volumes.interface,
            press: volumes.range.press, mono: volumes.mono)
        stage.update(scene, eye: scene.eye, dt: dt)
        scene.camera.beat = stage.score.bar.map { FilmCamera.Beat(bar: $0.length, left: $0.left) }
    }
}
