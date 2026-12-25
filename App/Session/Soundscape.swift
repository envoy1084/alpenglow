import CoreMotion
import EngineCore
import Foundation

/// Plays the world at the loudness the player chose, and hushes the lake while it stands still.
@MainActor
final class Soundscape {
    private let stage: SoundStage
    private var hush: Float = 1
    private var tied = false
    private var headphones: CMHeadphoneMotionManager?
    private var centre: Double?
    var volumes = Settings.Volumes()
    /// Rehearsals play to a closed door.
    var muted = false
    /// A recording runs quicker than the disk.
    var waitsForDisk = false

    init(_ stage: SoundStage) { self.stage = stage }

    func start() throws { try stage.start() }

    /// Follows the window: silent while another app is in front, unless the player wants to go on listening.
    func setPaused(_ paused: Bool) throws {
        if paused { if volumes.silentInBackground { stage.pause() } } else { try stage.resume() }
    }

    func touch(_ touch: SoundStage.Touch) { stage.touch(touch) }
    func discover(_ place: String) { stage.discover(place) }

    func update(_ dt: Float, _ scene: Scene, guide: TripGuide?, opening: Bool = false, indoors: String? = nil) {
        hush += ((scene.frozen ? 0 : 1) - hush) * (1 - exp(-dt * 4))
        // Leaving for a settings preview also unties the boat, but it never goes through the doors.
        if tied, !scene.boathouse.tied, scene.camera.view == .seated,
            abs(Boathouse.local(scene.kayak.position).y) < 2.5
        {
            stage.castOff(music: !muted && firstDeparture())
        }
        tied = scene.boathouse.tied
        stage.line = guide?.line
        stage.journey = guide?.progress ?? 0
        stage.programme = guide.flatMap(Score.Programme.init(guide:))
        if opening {
            // Water and birds first. The music comes with the sun.
            stage.programme = Score.Programme(piece: scene.camera.opening.age > 3 ? "Daybreak" : nil)
        }
        // The boathouse has one piece, once the water under the floor has been heard.
        if let indoors { stage.programme = Score.Programme(piece: indoors) }
        stage.hush = guide?.isSilent == true ? 1 : scene.staging.director.hush
        // The boat keeps its speed while the world is held, so its water would go on rushing.
        stage.levels = Levels(
            master: muted ? 0 : volumes.master, water: volumes.water * hush,
            paddle: tied ? 0 : volumes.paddle * hush,
            voice: tied ? 0 : volumes.voice * hush, speech: tied ? 0 : volumes.speech * hush,
            wildlife: volumes.wildlife * (0.3 + 0.7 * hush),
            nature: volumes.nature * (0.3 + 0.7 * hush), music: volumes.music, interface: volumes.interface,
            press: volumes.range.press, mono: volumes.mono)
        stage.headTurn = turn(enabled: volumes.headTracking && !volumes.mono && !muted)
        stage.update(scene, eye: scene.eye, dt: dt, waiting: waitsForDisk)
        scene.lead?.speaking = stage.openness
        scene.camera.beat = stage.score.bar.map { FilmCamera.Beat(bar: $0.length, left: $0.left) }
    }

    /// Read the latest attitude on the game thread. Reconnect with the new direction as straight ahead.
    private func turn(enabled: Bool) -> Float {
        guard enabled else {
            headphones?.stopDeviceMotionUpdates()
            headphones = nil
            centre = nil
            return 0
        }
        if headphones == nil { headphones = CMHeadphoneMotionManager() }
        guard let headphones, headphones.isDeviceMotionAvailable else {
            headphones?.stopDeviceMotionUpdates()
            centre = nil
            return 0
        }
        if !headphones.isDeviceMotionActive {
            let access = CMHeadphoneMotionManager.authorizationStatus()
            guard access == .authorized || access == .notDetermined else { return 0 }
            headphones.startDeviceMotionUpdates()
        }
        guard let yaw = headphones.deviceMotion?.attitude.yaw, yaw.isFinite else { return 0 }
        if centre == nil { centre = yaw }
        return Float(yaw - (centre ?? yaw))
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

extension Score.Programme {
    init?(guide: TripGuide) {
        guard !guide.isFree else { return nil }
        self.init(piece: guide.music)
        guard let mark = guide.marks[guide.chapter + 1] else { return }
        let next = guide.trip.chapters[guide.chapter + 1]
        guard next.music != piece else { return }
        // A downbeat and two full bars can take fifteen seconds. Start leaving before the lantern.
        let remaining = mark - guide.along - (next.from ?? next.radius)
        ending = remaining <= 16 * max(1.8, guide.facts.speed)
    }
}
