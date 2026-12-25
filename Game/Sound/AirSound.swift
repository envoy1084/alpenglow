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
    private let ears: [Int]
    private let shower, drops, deck, cap, canopy: Int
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
            leaves.append(board.add(Emitter(.place, near: 400, spread: 0.35, seed: 131 + i)))
            needles.append(board.add(Emitter(.place, near: 400, spread: 0.35, seed: 151 + i)))
        }
        for i in 0..<UInt32(2) {
            ridges.append(board.add(Emitter(.nature, near: 4000, spread: 0.5, seed: 171 + i)))
        }
        ears = Side.allCases.map { board.add(Emitter(.place, near: 1, ear: $0, seed: 181 + UInt32($0.rawValue))) }
        deck = board.add(Emitter(.place, near: 1.6, recording: try board.library.first("RainDeck"), seed: 184))
        cap = board.add(
            Emitter(.place, near: 0.5, spread: 0.8, recording: try board.library.first("RainCap"), seed: 185))
        canopy = board.add(
            Emitter(
                .place, near: 90, spread: 0.35, recording: try board.library.first("RainLeaves"), grain: 0.8,
                seed: 186))
        shower = board.add(
            Emitter(
                .nature, near: 10, spread: 0.9, recording: try board.library.first("Rain"), grain: 0.8, seed: 191))
        drops = board.add(Emitter(.place, near: 3, falloff: 0.5, spread: 0.6, seed: 193))
    }

    /// Wind on the ridges, where no gust can be seen.
    private func gust(_ at: Float) -> Float {
        let a =
            sin(at * 0.31) * 0.5 + sin(at * 0.73 + 1.7) * 0.3 + sin(at * 1.9 + 0.4) * 0.14 + sin(at * 4.3) * 0.06
        return max(0.12, 0.8 + a)
    }

    /// `path` is how far the gusts have drifted.
    func update(_ weather: Weather, listener: Listener, kayak: Kayak, path: SIMD2<Float>, _ dt: Float) {
        guard dt > 0 else { return }
        let eye = listener.place
        time += dt
        next -= dt
        if next <= 0 {
            next = 0.4
            let first = around.isEmpty
            defer { if first { sectors = around } }
            around = forest.around(eye)
        }
        // The map has cells of 48 m. Crossing from one to the next must not be heard.
        let share = 1 - exp(-dt / 1.5)
        for i in sectors.indices {
            if around[i].place != .zero {
                if sectors[i].place == .zero { sectors[i].place = around[i].place }
                sectors[i].place += (around[i].place - sectors[i].place) * share
            }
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
            // Project the upwind edge into the moving field. We hear it a few seconds before the gust reaches us.
            let at = SIMD2(eye.x, eye.z)
            let drift = weather.windSpeed * 0.6
            let distance = dot(SIMD2(sector.place.x, sector.place.z) - at, way)
            let reach = min(5 * drift, max(-5 * drift, distance))
            let wind = weather.windSpeed * here(at + way * reach)
            let force = simd_smoothstep(3, 4, min(weather.windSpeed, wind)) * pow(wind / 5, 1.8)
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
        let motion = (eye - last) / dt
        last = eye
        let wind = V3(way.x, 0, way.y) * weather.windSpeed * 0.7 * here([eye.x, eye.z])
        let relative = wind - (length(motion) < 20 ? motion : .zero)
        for side in Side.allCases {
            board.textures[ears[side.rawValue]] = Texture(
                place: eye, rush: Self.turbulence(relative, right: listener.right, side: side), tone: 220,
                width: 1.5)
        }
        pour(weather.rain, eye, kayak, leafed)
    }

    /// The downwind ear catches the wake of the head. Doubling air speed quadruples pressure.
    static func turbulence(_ wind: V3, right: V3, side: Side) -> Float {
        let speed = length(wind)
        let across = dot(wind, right) / max(0.01, speed)
        let pressure = min(16, speed) * min(16, speed)
        return 0.00029 * pressure * (1 + 0.54 * across * side.sign)
    }

    private func pour(_ rain: Float, _ eye: V3, _ kayak: Kayak, _ leafed: Float) {
        let lake = 1 - 0.499 * simd_smoothstep(0.55, 1, rain)
        board.textures[shower] = Texture(
            place: eye, rush: 0.04 * rain * rain * lake, tone: 2600, width: 2,
            grain: 0.068 * pow(rain, 0.8) * lake,
            pace: 1.1 - 0.35 * rain)
        board.textures[drops] = Texture(
            place: V3(eye.x, 0, eye.z), bubbles: 240 * rain, radius: 0.8 + 0.5 * rain, ring: 0.02 * lake)
        let exposed = kayak.unmanned || kayak.capsized ? 0 : rain
        board.textures[deck] = Texture(place: kayak.point([0, 0.22, -0.98]), grain: 0.029 * exposed)
        board.textures[cap] = Texture(place: kayak.point([0, 0.94, 0]), grain: 0.017 * exposed)
        func cover(_ sector: ForestMap.Sector) -> Float { sector.broadleaf * leafed + sector.conifer }
        if let trees = sectors.max(by: { cover($0) < cover($1) }) {
            board.textures[canopy] = Texture(place: trees.place, grain: 0.036 * rain * min(1, cover(trees)))
        }
    }
}
