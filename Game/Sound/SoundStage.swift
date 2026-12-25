import EngineCore
import Foundation
import simd

/// The whole sound of the game. Make one, call `start` to hear it, and `update` after every `Scene.update`.
final class SoundStage {
    enum Touch: String, CaseIterable {
        case move = "Move", choose = "Choose", back = "Back", discover = "Discover"
    }

    var levels = Levels()
    /// Headphone yaw relative to the last connection. Does not move the camera.
    var headTurn: Float = 0
    /// 1 closes a room around the listener wherever they are. Boathouses do it by themselves.
    var enclosed: Float = 0
    /// Share of the guided tour that is done.
    var journey: Float = 0
    /// The guided day calls its own pieces, and nothing else plays: nil is silence.
    var programme: Score.Programme?
    /// A staged quiet moment. At 1 the far bed falls by 12 dB in six seconds.
    var hush: Float = 0
    /// What Lena says at this moment.
    var line: String?
    /// How far Lena's mouth stands open while she says it.
    var openness: Float { speech.openness }

    let score: Score
    let mixer: Mixer
    private let board: SoundBoard
    private var shading: Shading
    private let paddle: PaddleSound
    private let hull: HullSound
    private let paddler: PaddlerSound
    private let bilge: BilgeSound
    private let shore: ShoreSound
    private let falls: Falls
    private let air: AirSound
    private let wildlife: Wildlife
    private let animals: AnimalVoices
    private let evening: Evening
    private let companion: LeadSound
    private let speech: LeadVoice
    private let lanterns: LanternSound
    private let valley: Valley
    private let trains: Trains
    private let steamer: SteamerSound
    private let shelter: Shelter
    private let room: BoathouseSound
    private var happenings = Happenings()
    private let deep: Int
    private var output: SoundOutput?
    private var found: Set<String> = []
    private var submerged: Float = 0
    private var inMenu = false

    /// Places that wake the music the first time the boat comes near: name, place and reach in metres.
    private static let landmarks: [(String, SIMD2<Float>, Float)] = [
        ("Iseltwald", [-900, 640], 260), ("Giessbach", [3420, -2070], 420), ("Boenigen", [-5900, 3250], 420),
    ]

    init(_ lake: LakeSurvey, assets: URL) throws {
        let folder = assets.appendingPathComponent("Sound")
        board = SoundBoard(try ClipLibrary(folder.appendingPathComponent("Clips")))
        let forest = try ForestMap(lake)
        paddle = try PaddleSound(board)
        hull = try HullSound(board)
        paddler = try PaddlerSound(board)
        bilge = try BilgeSound(board)
        shore = try ShoreSound(board)
        falls = try Falls(board, lake, assets: assets)
        air = try AirSound(board, forest)
        wildlife = try Wildlife(board, lake, forest)
        animals = try AnimalVoices(board)
        evening = try Evening(board)
        companion = try LeadSound(board)
        speech = try LeadVoice(board, folder.appendingPathComponent("Voice"))
        lanterns = try LanternSound(board)
        valley = try Valley(board, lake)
        trains = Trains(board)
        steamer = try SteamerSound(board)
        shelter = try Shelter(assets)
        room = try BoathouseSound(board)
        deep = board.add(Emitter(.water, near: 10, spread: 0.8, seed: 241))
        score = Score(folder.appendingPathComponent("Score"))
        mixer = Mixer(board.emitters)
        shading = Shading(lake, count: board.emitters.count)
    }

    /// Opens the speakers. Without it the stage stays silent and can be rendered to a file.
    func start() throws { output = try SoundOutput(mixer) }
    func pause() { output?.pause() }
    func resume() throws { try output?.resume() }

    func touch(_ touch: Touch) { room.press(touch) }
    func castOff(music: Bool) { room.castOff(music: music) }

    /// A place found for the first time, by the tour or by distance.
    func discover(_ name: String) {
        guard found.insert(name).inserted else { return }
        if score.canAnswer, hush == 0 { touch(.discover) }
    }

    /// `waiting` lets an offline render wait for the disk.
    func update(_ scene: Scene, eye: Eye, dt: Float, waiting: Bool = false) {
        let kayak = scene.kayak
        let listener = Listener(eye, turn: headTurn)
        paddle.update(kayak, dt)
        hull.update(kayak, scene.swell, dt)
        paddler.update(kayak, dt)
        bilge.update(kayak, dt)
        shore.update(scene.lake, scene.swell, eye: eye.position, dt)
        falls.update(eye: eye.position)
        air.update(scene.weather, listener: listener, kayak: kayak, path: scene.airPath, dt)
        wildlife.update(
            scene.weather, eye: eye.position, rain: scene.weather.rain, animals: scene.wildlife.animals, dt)
        let night = scene.weather.night * (1 - simd_smoothstep(0, 3, scene.weather.windSpeed))
        if !scene.frozen && !scene.boathouse.tied {
            animals.update(
                scene.wildlife.creatures, scene.wildlife.pushes, listener: eye.position, night: night, dt)
            if hush == 0 { evening.update(scene, listener: eye.position, dt) }
        }
        valley.update(scene.weather, listener: eye.position, dt)
        trains.update(scene.farShore.traffic, listener: eye.position, dt)
        steamer.update(scene.steamer)
        happenings.update(scene, hull: hull, valley: valley, listener: eye.position)
        dive(scene, eye.position)
        let menu = scene.boathouse.tied || (scene.camera.view == .menu && !scene.frozen)
        if menu && !inMenu {
            found.removeAll()
            score.endTrip()
        }
        inMenu = menu
        if !menu {
            score.update(mood(scene), waiting: waiting, dt)
        }

        let aboard = !menu && !scene.frozen
        companion.update(aboard ? scene.lead : nil, listener: eye.position, dt)
        speech.update(aboard ? line : nil, scene.lead, listener: eye.position, dt)
        if aboard {
            lanterns.update(scene.beacons, scene.swell, listener: eye.position, piece: score.name, dt)
        }
        room.update(scene, dt)
        var levels = levels
        // The ear turns to a voice. Without this the water beside the seat covers somebody fifteen metres off.
        let heed = speech.presence * min(1, levels.speech * 4)
        levels.music *= 1 - 0.45 * heed
        levels.water *= 1 - 0.35 * heed
        levels.paddle *= 1 - 0.35 * heed
        levels.nature *= 1 - 0.3 * heed
        levels.wildlife *= 1 - 0.3 * heed
        let hearing = Hearing(
            listener: listener, levels: levels, stems: score.levels, submerged: submerged,
            enclosed: max(enclosed, scene.boathouse.tied ? 1 : shelter.cover(eye.position)), hush: max(hush, night)
        )
        valley.answer(eye.position)
        shading.update(board, listener: eye.position, dt)
        mixer.post(hearing, board.textures, board.cues, music: score.playing)
        board.clear()
    }

    private func mood(_ scene: Scene) -> Mood {
        let weather = scene.weather
        return Mood(
            hour: weather.hour, sun: weather.sun.y, storm: Storm.anger(weather),
            clear: 1 - simd_smoothstep(0.7, 1.05, weather.clouds), speed: scene.kayak.speed,
            open: min(1, max(0, (shore.distance - 40) / 160)), journey: journey,
            overboard: scene.kayak.capsized || scene.kayak.crew != .aboard,
            goal: goal(scene), flash: scene.farShore.storm.strike?.time, hush: hush, programme: programme)
    }

    /// A lantern takes precedence over a free trip's nearest landmark.
    private func goal(_ scene: Scene) -> Mood.Goal? {
        let boat = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
        var target = scene.beacons.first?.spot
        for (name, place, reach) in Self.landmarks {
            let distance = simd_distance(place, boat)
            if distance < reach { discover(name) }
            if target == nil, distance < 350 { target = place }
        }
        guard let target else { return nil }
        let distance = simd_distance(target, boat)
        let falls = simd_distance(target, [3420, -2070]) < 200
        let point = V3(target.x, 1.5, target.y)
        let revealed = distance <= 100 && scene.around.sees(scene.eye.position, point)
        return Mood.Goal(spot: target, distance: distance, revealed: revealed, falls: falls)
    }

    private func dive(_ scene: Scene, _ eye: V3) {
        let depth = scene.swell.surface(eye.x, eye.z).height - eye.y
        let under = min(1, max(0, depth / 0.05 + 0.5))
        if (under > 0.5) != (submerged > 0.5) {
            board.splash(deep, Splash(strength: 0.8, length: 0.3, tone: 900, cavity: 22, spray: 40), delay: 0)
        }
        submerged = under
        // Bubbles past the ears and the slow boom of the lake.
        board.textures[deep] = Texture(
            place: eye, rush: 0.10 * under, tone: 120, width: 1.3, bubbles: 14 * under, radius: 6,
            ring: 0.08 * under)
    }
}
