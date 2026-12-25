import EngineCore
import Foundation

/// Plays the world at the loudness the player chose, and hushes the lake while it stands still.
@MainActor
final class Soundscape {
    private let stage: SoundStage
    private var hush: Float = 1
    private var tied = false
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

    func update(_ dt: Float, _ scene: Scene, guide: TripGuide?, opening: Bool = false) {
        hush += ((scene.frozen ? 0 : 1) - hush) * (1 - exp(-dt * 4))
        // Leaving for a settings preview also unties the boat, but it never goes through the doors.
        if tied, !scene.boathouse.tied, scene.camera.view == .seated,
            abs(Boathouse.local(scene.kayak.position).y) < 2.5
        {
            stage.castOff(music: !muted && firstDeparture())
        }
        tied = scene.boathouse.tied
        stage.journey = guide?.progress ?? 0
        stage.programme = guide.flatMap { $0.isFree ? nil : Score.Programme(piece: $0.music) }
        if opening {
            // Water and birds first. The music comes with the sun.
            stage.programme = Score.Programme(piece: scene.camera.opening.age > 10 ? "Daybreak" : nil)
        }
        stage.hush = guide?.isHushed == true ? 1 : 0
        // The boat keeps its speed while the world is held, so its water would go on rushing.
        stage.levels = Levels(
            master: muted ? 0 : volumes.master, water: volumes.water * hush,
            paddle: tied ? 0 : volumes.paddle * hush,
            voice: tied ? 0 : volumes.voice * hush, wildlife: volumes.wildlife * (0.3 + 0.7 * hush),
            nature: volumes.nature * (0.3 + 0.7 * hush), music: volumes.music, interface: volumes.interface,
            press: volumes.range.press, mono: volumes.mono)
        stage.update(scene, eye: scene.eye, dt: dt)
        scene.camera.beat = stage.score.bar.map { FilmCamera.Beat(bar: $0.length, left: $0.left) }
    }

    /// A local calendar day, even after a relaunch or a change in the lake's clock.
    private func firstDeparture() -> Bool {
        let key = "lastBoathouseDeparture"
        let defaults = UserDefaults.standard
        if let last = defaults.object(forKey: key) as? Date, Calendar.current.isDateInToday(last) { return false }
        defaults.set(Date(), forKey: key)
        return true
    }
}
