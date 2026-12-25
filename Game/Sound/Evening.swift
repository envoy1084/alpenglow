import EngineCore
import simd

/// Brief sounds carried across the water from inhabited banks.
final class Evening {
    private let board: SoundBoard
    private let laugh, bark, oar, door: [Clip]
    private var noise = Noise(337)
    private var wait: Float = 24
    private var turn = 0

    init(_ board: SoundBoard) throws {
        self.board = board
        laugh = try board.library.all("Crowd")
        bark = try board.library.all("Bark")
        oar = try board.library.all("Blade1")
        door = try board.library.all("Hinge")
    }

    func update(_ scene: Scene, listener: V3, _ dt: Float) {
        let dusk = scene.weather.hour(like: 18.5)...scene.weather.hour(like: 22)
        guard dt > 0, dusk.contains(scene.weather.hour), scene.weather.rain < 0.5 else { return }
        wait -= dt
        guard wait <= 0 else { return }
        wait = noise.between(32, 66)
        let villages: [V3] = [[-900, 5, 640], [-6100, 5, 3600], [3690, 10, -4340], [3480, 4, -2110]]
        let people = scene.crowd.members.filter { $0.shown && $0.mount == .ground && $0.pose != .swim }.map {
            simd_make_float3($0.place.columns.3)
        }
        let boats = scene.crowd.afloat.map { scene.crowd.boats[$0].spot }.map { V3($0.x, 0, $0.y) }
        let bank = (people + villages).filter { (45...650).contains(distance($0, listener)) }
        guard !bank.isEmpty else { return }
        let voice = turn % 4
        turn += 1
        var place = bank.any(&noise)
        if voice == 1 {
            let near = boats.filter { (35...300).contains(distance($0, listener)) }
            guard !near.isEmpty else { return }
            place = near.any(&noise)
        }
        let clip = [laugh, oar, bark, door][voice].any(&noise)
        board.play(
            Shot(
                clip: clip, group: .nature, place: place, gain: voice == 0 ? 0.052 : 0.034,
                pace: noise.between(0.93, 1.02), near: 16, delay: distance(place, listener) / 343, reflect: true))
    }
}
