import EngineCore
import Foundation
import simd

/// Loud, distant things and the mountain walls that answer them: church bell, steamer and thunder.
final class Valley {
    /// Kirche Iseltwald, at the height of its belfry.
    private static let church = V3(-764, 33, 807)
    private static let soundSpeed: Float = 343

    private let board: SoundBoard
    private let lake: LakeSurvey
    private let bell, whistle, thunder: [Clip]
    private var walls: [V3] = []
    private var scanned: V3?
    private var quarter: Int?
    private var shown: Float = -1
    private var elapsed: Float = 0
    private var busy: Float = 0
    private var nextSteamer: Float
    private var nextThunder: Float = 5

    init(_ board: SoundBoard, _ lake: LakeSurvey) throws {
        self.board = board
        self.lake = lake
        bell = try board.library.all("ChurchBell")
        whistle = try board.library.all("Steamer")
        thunder = try board.library.all("Thunder")
        nextSteamer = board.noise.between(150, 500)
    }

    func update(_ weather: Weather, listener: V3, storm: Float, _ dt: Float) {
        chime(weather, listener, dt)
        nextSteamer -= dt
        if nextSteamer <= 0 {
            nextSteamer = board.noise.between(700, 1500)
            // The boats run by day from April to October.
            if (9...18.5).contains(weather.hour), (95...295).contains(weather.dayOfYear) {
                sail(from: Self.landings.any(&board.noise), listener: listener)
            }
        }
        guard storm > 0.01 else { return }
        nextThunder -= dt
        if nextThunder <= 0 {
            nextThunder = board.noise.between(9, 32) / storm
            let turn = board.noise.unit() * 2 * .pi
            let reach = board.noise.between(1500, 9000) * (1.2 - 0.7 * storm)
            strike(at: listener + V3(cos(turn) * reach, 900, sin(turn) * reach), listener: listener)
        }
    }

    /// Boats sound the whistle as they leave Giessbach, Iseltwald and Bönigen.
    private static let landings = [V3(3330, 5, -2080), V3(-900, 5, 560), V3(-5850, 5, 3150), V3(600, 5, -1500)]

    func sail(from place: V3, listener: V3) {
        let long = whistle[0]
        call(Shot(clip: long, group: .nature, place: place, gain: 0.9, near: 45), listener: listener, echo: 0.55)
        call(
            Shot(
                clip: whistle.count > 1 ? whistle[1] : long, group: .nature, place: place, gain: 0.8, near: 45,
                delay: long.seconds + 0.4), listener: listener, echo: 0.55)
    }

    /// Lightning has struck. The crack arrives when sound has covered the way.
    func strike(at place: V3, listener: V3) {
        let distance = simd_distance(place, listener)
        call(
            Shot(
                clip: thunder.any(&board.noise), group: .nature, place: place, gain: 0.7,
                pace: board.noise.between(0.86, 1.08), near: 480, falloff: 0.9, spread: min(0.7, 900 / distance)),
            listener: listener, echo: 0.4)
    }

    private func chime(_ weather: Weather, _ listener: V3, _ dt: Float) {
        // The bell keeps real time even while the game holds the hour still for the light.
        busy -= dt
        // Where a day passes in minutes, only the hours strike, and never over each other.
        var hurried = false
        if weather.hour != shown {
            hurried = weather.hour - shown > dt / 3600 * 3
            if abs(weather.hour - shown) > 0.05 { quarter = nil }
            shown = weather.hour
            elapsed = 0
        }
        elapsed += dt
        let hour = weather.hour + elapsed / 3600
        let now = Int(hour * 4)
        defer { quarter = now }
        guard let quarter, now != quarter, busy <= 0 else { return }
        let past = now % 4 == 0 ? 4 : now % 4
        if hurried, past < 4 { return }
        let lead: Float = hurried ? 0 : 9.5
        busy = lead + 34
        for i in 0..<(hurried ? 0 : past) { toll(listener, pace: 1.335, gain: 0.55, delay: Float(i) * 1.7) }
        if past == 4 {
            let strokes = (now / 4 + 11) % 12 + 1
            for i in 0..<strokes { toll(listener, pace: 1, gain: 0.8, delay: lead + Float(i) * 2.6) }
        }
    }

    private func toll(_ listener: V3, pace: Float, gain: Float, delay: Float) {
        call(
            Shot(
                clip: bell.any(&board.noise), group: .nature, place: Self.church,
                gain: gain * board.noise.between(0.85, 1), pace: pace, near: 38, falloff: 0.85, delay: delay),
            listener: listener, echo: 0.3)
    }

    /// Plays a loud sound with the time it takes to arrive, then what the walls of the valley send back.
    func call(_ shot: Shot, listener: V3, echo: Float) {
        guard let place = shot.place else { return board.play(shot) }
        var direct = shot
        direct.delay += simd_distance(place, listener) / Self.soundSpeed
        board.play(direct)
        look(from: listener)
        for wall in walls {
            let path = simd_distance(place, wall) + simd_distance(wall, listener)
            guard path > simd_distance(place, listener) + 70 else { continue }
            var back = shot
            back.place = wall
            back.delay += path / Self.soundSpeed
            // Level for the whole way, while the direction is that of the wall.
            let travelled = pow(shot.near / max(shot.near, path), shot.falloff)
            back.near = simd_distance(wall, listener)
            back.gain *= echo * travelled
            back.cutoff = min(2600, Ears.airCutoff(path))
            back.spread = 0.35
            board.play(back)
        }
    }

    /// Steep ground that faces the listener in eight directions.
    private func look(from place: V3) {
        if let scanned, simd_distance(scanned, place) < 60 { return }
        scanned = place
        walls = []
        for ray in 0..<8 {
            let a = (Float(ray) + 0.3) * .pi / 4
            let way = SIMD2(cos(a), sin(a))
            var reach: Float = 60
            while reach < 4200 {
                let p = SIMD2(place.x, place.z) + way * reach
                let height = lake.height(p.x, p.y)
                if height > 25, lake.normal(p.x, p.y).y < 0.80 {
                    walls.append(V3(p.x, height, p.y))
                    break
                }
                reach += 15 + reach * 0.03
            }
        }
        // More than five answers blur into one.
        walls = Array(walls.sorted { simd_distance($0, place) < simd_distance($1, place) }.prefix(5))
    }
}
