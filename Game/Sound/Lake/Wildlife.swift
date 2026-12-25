import EngineCore
import Foundation
import simd

/// Birds one by one from real perches, each keeping its own rhythm, with long gaps. Cattle and crickets on the meadows.
final class Wildlife {
    private struct Singer {
        var species: Species
        var place: V3
        var left: Int
        var wait: Float
        var pace: Float
        var drift = V3.zero
    }
    private struct Cow {
        var bell: [Clip]
        var place: V3
        var wait: Float
        var chewing: Float
    }

    private let board: SoundBoard
    private let lake: LakeSurvey
    private let forest: ForestMap
    private let clips: [String: [Clip]]
    private let herd: Int
    private var crickets: [Int] = []
    private var singers: [Singer] = []
    private var cows: [Cow] = []
    private var meadows: [V3] = []
    private var bank: V3?
    private var nextSinger: Float = 1.5
    private var seen: [AnimalKind: [Animal]] = [:]

    init(_ board: SoundBoard, _ lake: LakeSurvey, _ forest: ForestMap) throws {
        self.board = board
        self.lake = lake
        self.forest = forest
        clips = try Dictionary(uniqueKeysWithValues: Species.all.map { ($0.clip, try board.library.all($0.clip)) })
        herd = board.add(
            Emitter(
                .wildlife, near: 60, spread: 0.3, recording: try board.library.first("Herd"), grain: 2.4, seed: 211
            ))
        for (i, name) in ["Cricket", "MeadowCricket", "BushCricket"].enumerated() {
            crickets.append(
                board.add(
                    Emitter(
                        .wildlife, near: 9, spread: 0.2, recording: try board.library.first(name), grain: 1.6,
                        seed: 221 + UInt32(i))))
        }
        findMeadows()
        let bells = try board.library.all("CowBell")
        for i in 0..<7 {
            let first = i % 6 * 3
            cows.append(
                Cow(
                    bell: Array(bells[first..<min(bells.count, first + 3)]), place: .zero,
                    wait: board.noise.between(0, 6), chewing: 1))
        }
    }

    /// Open, gentle ground above the lake that no surveyed tree covers.
    private func findMeadows() {
        var dice = Noise(77)
        for _ in 0..<16000 where meadows.count < 240 {
            let radius: Float = meadows.count < 40 ? 1500 : 7600
            let x = dice.between(-radius, radius)
            let z = dice.between(-radius, radius)
            let height = lake.height(x, z)
            guard height > 12, height < 420, lake.normal(x, z).y > 0.87 else { continue }
            let trees = forest.around([x, height, z]).reduce(0) { $0 + $1.broadleaf + $1.conifer }
            if trees < 1.3 { meadows.append([x, height + 1, z]) }
        }
    }

    /// `animals` are those in sight, so that a voice comes from the bird or the cow you can see.
    func update(_ weather: Weather, eye: V3, rain: Float, animals: [Animal], _ dt: Float) {
        guard dt > 0 else { return }
        seen = Dictionary(grouping: animals, by: \.kind)
        let sun = weather.sun.y
        let morning = weather.hour < 13
        birds(weather, sun: sun, morning: morning, eye: eye, rain: rain, dt)
        cattle(weather, eye, dt)
        insects(weather, sun: sun, eye: eye, rain: rain)
    }

    private func activity(_ species: Species, sun: Float, morning: Bool) -> Float {
        // The chorus wakes an hour before sunrise, is fullest as the sun comes up and thins out by mid-morning.
        // At dusk it is shorter.
        let low =
            morning
            ? simd_smoothstep(-0.2, -0.03, sun) * (1 - simd_smoothstep(0.06, 0.5, sun))
            : max(0, 1 - abs(sun - 0.06) / 0.24)
        let light = min(1, max(0, (sun - 0.12) / 0.2))
        let dark = min(1, max(0, (-sun - 0.05) / 0.1))
        return low * (morning ? species.dawn : species.dusk) + light * species.day + dark * species.night
    }

    private func birds(_ weather: Weather, sun: Float, morning: Bool, eye: V3, rain: Float, _ dt: Float) {
        nextSinger -= dt
        if nextSinger <= 0 {
            let choices = Species.all.map {
                $0.days.contains(weather.dayOfYear) ? activity($0, sun: sun, morning: morning) : 0
            }
            let total = choices.reduce(0, +) * (1 - 0.8 * min(1, rain))
            // A busy dawn brings a new voice every few seconds. A hot afternoon leaves half a minute empty.
            nextSinger = board.noise.between(12, 32) / max(0.4, total * (1 + 0.4 * max(0, total - 1.5)))
            if singers.count < (total > 2 ? min(16, Int(total * 2.6)) : 4), total > 0.1 {
                var pick = board.noise.unit() * choices.reduce(0, +)
                for (species, weight) in zip(Species.all, choices) {
                    pick -= weight
                    if pick <= 0 {
                        invite(species, eye)
                        break
                    }
                }
            }
        }
        for i in singers.indices.reversed() {
            singers[i].wait -= dt
            singers[i].place += singers[i].drift * dt
            guard singers[i].wait <= 0 else { continue }
            sing(singers[i], eye)
            singers[i].left -= 1
            let pause = singers[i].species.pause
            singers[i].wait = board.noise.between(pause.lowerBound, pause.upperBound)
            if singers[i].left <= 0 || simd_distance(singers[i].place, eye) > 900 { singers.remove(at: i) }
        }
    }

    private func sing(_ singer: Singer, _ eye: V3) {
        guard let list = clips[singer.species.clip] else { return }
        var dice = board.noise
        // A bird on the next branch would drown the paddle. The ear turns it down, so does this.
        let close = min(1, simd_distance(singer.place, eye) / 16)
        board.play(
            Shot(
                clip: list.any(&dice), group: .wildlife, place: singer.place,
                gain: dice.between(0.38, 0.6) * close,
                pace: singer.pace * dice.between(0.99, 1.01), near: singer.species.near, spread: 0.05,
                reflect: ["Raven", "Coot"].contains(singer.species.clip)))
        board.noise = dice
    }

    private func invite(_ species: Species, _ eye: V3) {
        guard let place = visible(species, eye) ?? spot(species.place, eye) else { return }
        let count = board.noise.between(species.bout.lowerBound, species.bout.upperBound)
        var singer = Singer(
            species: species, place: place, left: Int(count.rounded()), wait: board.noise.between(0, 2),
            pace: board.noise.between(0.95, 1.05))
        if species.place == .sky {
            let turn = board.noise.unit() * 2 * .pi
            singer.drift = V3(cos(turn), 0, sin(turn)) * 7
        }
        singers.append(singer)
    }

    /// One of the birds of this kind that are near enough to hear.
    private func visible(_ species: Species, _ eye: V3) -> V3? {
        guard let kind = AnimalKind(rawValue: species.clip == "Chaffinch" ? "finch" : species.clip.lowercased())
        else { return nil }
        let near = seen[kind, default: []].map(\.position).filter { simd_distance($0, eye) < 320 }
        return near.isEmpty ? nil : near.any(&board.noise)
    }

    private func spot(_ place: Species.Place, _ eye: V3) -> V3? {
        var dice = board.noise
        defer { board.noise = dice }
        if place == .tree {
            let near = forest.perches.filter { (144...22500).contains(simd_distance_squared($0, eye)) }
            return near.isEmpty ? nil : near.any(&dice)
        }
        for _ in 0..<60 {
            let turn = dice.unit() * 2 * .pi
            let way = V3(cos(turn), 0, sin(turn))
            switch place {
            case .tree: return nil
            case .rocks:
                let p = eye + way * dice.between(12, 130)
                let height = lake.height(p.x, p.z)
                if height > 0.1, height < 9 { return V3(p.x, height + 0.6, p.z) }
            case .shallows:
                let p = eye + way * dice.between(30, 220)
                let depth = lake.height(p.x, p.z)
                if depth < -0.4, depth > -14 { return V3(p.x, 0.1, p.z) }
            case .sky:
                return eye + way * dice.between(60, 320) + V3(0, dice.between(45, 170), 0)
            }
        }
        return nil
    }

    private func cattle(_ weather: Weather, _ eye: V3, _ dt: Float) {
        // Cows graze by the lake from May to mid October, and lie down at night.
        let out = (125...290).contains(weather.dayOfYear) && (5.5...21.5).contains(weather.hour)
        guard out, let near = meadows.min(by: { simd_distance($0, eye) < simd_distance($1, eye) }) else {
            board.textures[herd].grain = 0
            return
        }
        if bank != near {
            bank = near
            for i in cows.indices {
                cows[i].place = near + V3(board.noise.between(-45, 45), 0, board.noise.between(-45, 45))
            }
        }
        // A second herd further up blurs into one soft shimmer.
        let far = meadows.max { $0.y < $1.y } ?? near
        board.textures[herd] = Texture(place: far, grain: 0.10, pace: 0.97)
        let grazing = seen[.cow, default: []].map(\.position)
        for i in cows.indices {
            if !grazing.isEmpty { cows[i].place = grazing[i % grazing.count] }
            cows[i].wait -= dt
            guard cows[i].wait <= 0 else { continue }
            var dice = board.noise
            // A few steps or a shake of the head, then half a minute of quiet grazing.
            cows[i].chewing -= 1
            if cows[i].chewing <= 0 {
                cows[i].chewing = dice.between(3, 16).rounded()
                cows[i].wait = dice.between(3, 26)
            } else {
                cows[i].wait = dice.between(0.22, 0.95)
            }
            board.play(
                Shot(
                    clip: cows[i].bell.any(&dice), group: .wildlife, place: cows[i].place,
                    gain: 0.10 + 0.34 * dice.unit() * dice.unit(), pace: dice.between(0.995, 1.005), near: 34,
                    spread: 0.1))
            board.noise = dice
        }
    }

    private func insects(_ weather: Weather, sun: Float, eye: V3, rain: Float) {
        guard let near = meadows.min(by: { simd_distance($0, eye) < simd_distance($1, eye) }) else { return }
        let dry = 1 - min(1, rain * 2)
        let warm = max(0, 1 - max(0, sun - 0.15) * 2.4)
        // Field crickets from May to July, bush crickets in the trees from July to September.
        let field = (120...215).contains(weather.dayOfYear) ? warm * dry : 0
        let bush = (185...280).contains(weather.dayOfYear) ? min(1, max(0, 0.18 - sun) * 6) * dry : 0
        let shore = V3(near.x, near.y, near.z) + normalize(eye - near + V3(0, 0, 0.01)) * 25
        board.textures[crickets[0]] = Texture(place: shore, grain: 0.10 * field)
        board.textures[crickets[1]] = Texture(place: near, grain: 0.10 * field, pace: 0.985)
        let tree = forest.perches.isEmpty ? shore : nearestPerch(eye)
        board.textures[crickets[2]] = Texture(place: tree, grain: 0.05 * bush, pace: 1.02)
    }

    private var perch = (from: V3(repeating: 1e6), at: V3.zero)
    private func nearestPerch(_ eye: V3) -> V3 {
        if simd_distance(perch.from, eye) > 12 {
            let at = forest.perches.min { simd_distance_squared($0, eye) < simd_distance_squared($1, eye) }
            perch = (eye, at ?? eye)
        }
        return perch.at
    }
}
