import EngineCore
import Foundation
import simd

/// Wind in leaves and needles by distance and gust, the mountain above, air past the ears, and rain.
final class AirSound {
    private let board: SoundBoard
    private let forest: ForestMap
    private var leaves: [Int] = []
    private var needles: [Int] = []
    private var ridges: [Int] = []
    private let ears, shower, drops: Int
    private var sectors = [ForestMap.Sector](repeating: ForestMap.Sector(), count: ForestMap.sectors)
    private var around: [ForestMap.Sector] = []
    private var time: Float = 0
    private var next: Float = 0
    private var last = V3.zero

    init(_ board: SoundBoard, _ forest: ForestMap) throws {
        self.board = board
        self.forest = forest
        for i in 0..<UInt32(ForestMap.sectors) {
            // The level already holds the distance, so these emitters only add direction and the dullness of air.
            leaves.append(board.add(Emitter(.nature, near: 400, spread: 0.35, seed: 131 + i)))
            needles.append(board.add(Emitter(.nature, near: 400, spread: 0.35, seed: 151 + i)))
        }
        for i in 0..<UInt32(2) {
            ridges.append(board.add(Emitter(.nature, near: 4000, spread: 0.5, seed: 171 + i)))
        }
        ears = board.add(Emitter(.nature, near: 10, spread: 1, seed: 181))
        shower = board.add(
            Emitter(
                .nature, near: 10, spread: 0.9, recording: try board.library.first("Rain"), grain: 0.8, seed: 191))
        drops = board.add(Emitter(.nature, near: 3, falloff: 0.5, spread: 0.6, seed: 193))
    }

    /// Wind on the ridges, where no gust can be seen.
    private func gust(_ at: Float) -> Float {
        let a =
            sin(at * 0.31) * 0.5 + sin(at * 0.73 + 1.7) * 0.3 + sin(at * 1.9 + 0.4) * 0.14 + sin(at * 4.3) * 0.06
        return max(0.12, 0.8 + a)
    }

    /// `path` is how far the gusts have drifted.
    func update(_ weather: Weather, eye: Eye, path: SIMD2<Float>, rain: Float, _ dt: Float) {
        guard dt > 0 else { return }
        time += dt
        next -= dt
        if next <= 0 {
            next = 0.4
            let first = around.isEmpty
            defer { if first { sectors = around } }
            around = forest.around(eye.position)
        }
        // The map has cells of 24 m. Crossing from one to the next must not be heard.
        let share = 1 - exp(-dt / 1.5)
        for i in sectors.indices {
            sectors[i].place += (around[i].place - sectors[i].place) * share
            sectors[i].broadleaf += (around[i].broadleaf - sectors[i].broadleaf) * share
            sectors[i].conifer += (around[i].conifer - sectors[i].conifer) * share
        }
        let way = weather.windDirection
        // The ripples darken, the trees lean and the leaves rush in the same gust.
        func here(_ place: SIMD2<Float>) -> Float { 0.35 + 1.05 * Gusts.strength(at: place, path: path) }
        // Beech and maple carry leaves from late April to October.
        let leafed =
            max(0, min(1, (weather.dayOfYear - 112) / 20)) * max(0, min(1, (312 - weather.dayOfYear) / 25))
        for (i, sector) in sectors.enumerated() {
            let wind = weather.windSpeed * here([sector.place.x, sector.place.z])
            let force = pow(wind / 5, 1.8)
            var broad = Texture(place: sector.place)
            broad.rush = 0.075 * force * sector.broadleaf * (0.15 + 0.85 * leafed)
            broad.tone = 2300 + 420 * wind
            broad.width = 1.9
            board.textures[leaves[i]] = broad
            var pine = Texture(place: sector.place)
            pine.rush = 0.085 * force * sector.conifer
            pine.tone = 520 + 95 * wind
            pine.width = 1.1
            board.textures[needles[i]] = pine
        }
        for (i, emitter) in ridges.enumerated() {
            let wind = weather.windSpeed * gust(time * 0.4 + Float(i) * 40)
            var texture = Texture(place: [i == 0 ? -1800 : 2600, 1300, i == 0 ? 2600 : 700])
            texture.rush = 0.007 + 0.035 * pow(wind / 7, 2)
            texture.tone = 170 + 22 * wind
            texture.width = 1.2
            board.textures[emitter] = texture
        }
        let motion = (eye.position - last) / dt
        last = eye.position
        let air = min(
            16,
            length(
                V3(way.x, 0, way.y) * weather.windSpeed * 0.7 * here([eye.position.x, eye.position.z])
                    - (length(motion) < 20 ? motion : .zero)
            ))
        board.textures[ears] = Texture(
            place: eye.position, rush: 0.03 * pow(max(0, air - 2) / 6, 2), tone: 110 + 18 * air, width: 1.5)
        pour(rain, eye.position)
    }

    private func pour(_ rain: Float, _ eye: V3) {
        board.textures[shower] = Texture(
            place: eye, rush: 0.05 * rain * rain, tone: 2600, width: 2, grain: 0.085 * pow(rain, 0.8),
            pace: 1.1 - 0.35 * rain)
        // Drops on the lake close by ring one by one.
        board.textures[drops] = Texture(
            place: V3(eye.x, 0, eye.z), bubbles: 240 * rain, radius: 0.8 + 0.5 * rain, ring: 0.02)
    }
}
