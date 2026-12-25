import EngineCore
import Foundation
import simd

/// The whole sound of the game. Make one, call `start` to hear it, and `update` after every `Scene.update`.
final class SoundStage {
    enum Touch: String { case move = "Move", choose = "Choose", back = "Back", discover = "Discover" }

    var levels = Levels()
    /// 1 closes a room around the listener wherever they are. Boathouses do it by themselves.
    var enclosed: Float = 0
    /// Share of the guided tour that is done.
    var journey: Float = 0
    /// A staged quiet moment. At 1 the far bed falls by 12 dB in six seconds.
    var hush: Float = 0

    let score: Score
    let mixer: Mixer
    private let board: SoundBoard
    private let paddle: PaddleSound
    private let hull: HullSound
    private let paddler: PaddlerSound
    private let bilge: BilgeSound
    private let shore: ShoreSound
    private let falls: Falls
    private let air: AirSound
    private let wildlife: Wildlife
    private let valley: Valley
    private let trains: Trains
    private let steamer: SteamerSound
    private let shelter: Shelter
    private var happenings = Happenings()
    private let deep: Int
    private var output: SoundOutput?
    private var found: Set<String> = []
    private var submerged: Float = 0

    /// Places that wake the music the first time the boat comes near: name, place and reach in metres.
    private static let landmarks: [(String, SIMD2<Float>, Float)] = [
        ("Iseltwald", [-900, 640], 260), ("Giessbach", [3420, -2070], 420), ("Boenigen", [-5900, 3250], 420),
    ]

    init(_ lake: LakeSurvey, assets: URL) throws {
        let folder = assets.appendingPathComponent("Sound")
        board = SoundBoard(try ClipLibrary(folder.appendingPathComponent("Clips")))
        let forest = try ForestMap(assets.appendingPathComponent("Lake/Trees.bin"), lake: lake)
        paddle = try PaddleSound(board)
        hull = try HullSound(board)
        paddler = try PaddlerSound(board)
        bilge = try BilgeSound(board)
        shore = try ShoreSound(board)
        falls = try Falls(board, lake, assets: assets)
        air = try AirSound(board, forest)
        wildlife = try Wildlife(board, lake, forest)
        valley = try Valley(board, lake)
        trains = Trains(board)
        steamer = try SteamerSound(board)
        shelter = try Shelter(assets)
        deep = board.add(Emitter(.water, near: 10, spread: 0.8, seed: 241))
        score = Score(folder.appendingPathComponent("Score"))
        mixer = Mixer(board.emitters)
    }

    /// Opens the speakers. Without it the stage stays silent and can be rendered to a file.
    func start() throws { output = try SoundOutput(mixer) }
    func pause() { output?.pause() }
    func resume() throws { try output?.resume() }

    func touch(_ touch: Touch) {
        guard let clip = try? board.library.first(touch.rawValue) else { return }
        board.play(Shot(clip: clip, group: .interface, gain: touch == .move ? 0.16 : 0.26))
    }

    /// A place found for the first time, by the tour or by distance.
    func discover(_ name: String) {
        guard found.insert(name).inserted else { return }
        touch(.discover)
        score.arrive(grand: name == "Giessbach")
    }

    /// `waiting` lets an offline render wait for the disk.
    func update(_ scene: Scene, eye: Eye, dt: Float, waiting: Bool = false) {
        let kayak = scene.kayak
        paddle.update(kayak, dt)
        hull.update(kayak, scene.swell, dt)
        paddler.update(kayak, dt)
        bilge.update(kayak, dt)
        shore.update(scene.lake, scene.swell, eye: eye.position, dt)
        falls.update(eye: eye.position)
        air.update(scene.weather, eye: eye, path: scene.airPath, rain: scene.weather.rain, dt)
        wildlife.update(
            scene.weather, eye: eye.position, rain: scene.weather.rain, animals: scene.wildlife.animals, dt)
        valley.update(scene.weather, listener: eye.position, dt)
        trains.update(scene.farShore.traffic, listener: eye.position, dt)
        steamer.update(scene.steamer)
        happenings.update(scene, hull: hull, valley: valley, listener: eye.position)
        dive(scene, eye.position)
        for (name, place, reach) in Self.landmarks
        where simd_distance(place, [kayak.position.x, kayak.position.z]) < reach { discover(name) }
        score.update(mood(scene), waiting: waiting, dt)

        let right = cross(eye.forward, eye.up)
        let hearing = Hearing(
            listener: Listener(
                place: eye.position, right: length_squared(right) > 1e-6 ? normalize(right) : [1, 0, 0],
                forward: eye.forward), levels: levels, stems: score.levels, submerged: submerged,
            enclosed: max(enclosed, shelter.cover(eye.position)), hush: hush)
        mixer.post(hearing, board.textures, board.cues, music: score.playing)
        board.clear()
    }

    private func mood(_ scene: Scene) -> Mood {
        let weather = scene.weather
        return Mood(
            hour: weather.hour, sun: weather.sun.y, storm: Storm.anger(weather),
            clear: 1 - simd_smoothstep(0.7, 1.05, weather.clouds), speed: scene.kayak.speed,
            open: min(1, max(0, (shore.distance - 40) / 160)), journey: journey,
            overboard: scene.kayak.capsized || scene.kayak.crew != .aboard)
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
