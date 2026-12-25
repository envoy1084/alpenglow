import EngineCore
import Foundation
import simd

/// Loud, distant things and the mountain walls that answer them: church bell, steamer and thunder.
final class Valley {
    private struct Church {
        let belfry: V3
        /// A bigger bell is lower and carries further.
        let pitch, near: Float
        /// No two tower clocks agree. Seconds behind the first.
        let late: Float
    }
    /// Iseltwald, Bönigen, Ringgenberg and Brienz, at the height of their belfries.
    private static let churches = [
        Church(belfry: [-764, 33, 807], pitch: 1, near: 38, late: 0),
        Church(belfry: [-6096, 45, 3652], pitch: 0.89, near: 48, late: 6),
        Church(belfry: [-5969, 70, 1810], pitch: 0.94, near: 44, late: 3.5),
        Church(belfry: [3680, 55, -4394], pitch: 0.79, near: 62, late: 11),
    ]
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

    init(_ board: SoundBoard, _ lake: LakeSurvey) throws {
        self.board = board
        self.lake = lake
        bell = try board.library.all("ChurchBell")
        whistle = try board.library.all("Steamer")
        thunder = try board.library.all("Thunder")
    }

    func update(_ weather: Weather, listener: V3, _ dt: Float) { chime(weather, listener, dt) }

    func sail(from place: V3, listener: V3) {
        let long = whistle[0]
        call(Shot(clip: long, group: .event, place: place, gain: 0.9, near: 45), listener: listener, echo: 0.55)
        call(
            Shot(
                clip: whistle.count > 1 ? whistle[1] : long, group: .event, place: place, gain: 0.8, near: 45,
                delay: long.seconds + 0.4), listener: listener, echo: 0.55)
    }

    /// Lightning has struck. The crack arrives when sound has covered the way.
    func strike(at place: V3, power: Float, listener: V3) {
        let distance = simd_distance(place, listener)
        call(
            Shot(
                clip: thunder.any(&board.noise), group: .event, place: place, gain: 0.32 + 0.28 * power,
                pace: board.noise.between(0.86, 1.08), near: 1600, falloff: 0.9, spread: min(0.7, 900 / distance)),
            listener: listener, echo: 0.4)
    }

    private func chime(_ weather: Weather, _ listener: V3, _ dt: Float) {
        // The bells keep real time even while the game holds the hour still for the light.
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
        let now = Int((weather.hour + elapsed / 3600) * 4)
        defer { quarter = now }
        guard let quarter, now != quarter, busy <= 0 else { return }
        let past = now % 4 == 0 ? 4 : now % 4
        if hurried, past < 4 { return }
        busy = hurried ? 34 : 60
        let order = Self.churches.sorted {
            simd_distance($0.belfry, listener) < simd_distance($1.belfry, listener)
        }
        for (rank, church) in order.enumerated() {
            // Far quarters are lost in the air. Of the hours the deep strokes carry down the whole lake.
            if rank > 0, past < 4 || hurried { break }
            let lead = church.late + (hurried ? 0 : 9.5)
            if rank == 0, !hurried {
                for i in 0..<past {
                    toll(church, listener, pace: 1.335, gain: 0.55, delay: church.late + Float(i) * 1.7, echo: 0.3)
                }
            }
            guard past == 4 else { continue }
            for i in 0..<((now / 4 + 11) % 12 + 1) {
                toll(church, listener, pace: 1, gain: 0.8, delay: lead + Float(i) * 2.6, echo: rank == 0 ? 0.3 : 0)
            }
        }
    }

    private func toll(_ church: Church, _ listener: V3, pace: Float, gain: Float, delay: Float, echo: Float) {
        call(
            Shot(
                clip: bell.any(&board.noise), group: .event, place: church.belfry,
                gain: gain * board.noise.between(0.85, 1), pace: pace * church.pitch, near: church.near,
                falloff: 0.85, delay: delay), listener: listener, echo: echo)
    }

    /// The first two distinct returns of a close attack. Leave the direct sound exactly on the stroke.
    func answer(_ listener: V3) {
        for i in board.cues.indices {
            guard case .shot(var shot) = board.cues[i], shot.reflect, let p = shot.place,
                simd_distance_squared(p, listener) < 150 * 150
            else { continue }
            look(from: listener)
            guard let first = walls.first, simd_distance(first, listener) <= 150 else { continue }
            if shot.gain >= 0.15 {
                shot.tail = decay(listener)
                board.cues[i] = .shot(shot)
            }
            reflect(shot, listener, echo: 0.7, nearby: true)
        }
    }

    private func decay(_ listener: V3) -> Float {
        guard let first = walls.first else { return 0 }
        return min(1.8, max(0.25, 2 * simd_distance(first, listener) / Self.soundSpeed))
    }

    /// Plays a loud sound with the time it takes to arrive, then what the walls of the valley send back.
    func call(_ shot: Shot, listener: V3, echo: Float) {
        guard let place = shot.place else { return board.play(shot) }
        var direct = shot
        direct.delay += simd_distance(place, listener) / Self.soundSpeed
        look(from: listener)
        if echo > 0 { direct.tail = decay(listener) }
        board.play(direct)
        if echo > 0 { reflect(shot, listener, echo: echo, nearby: false) }
    }

    private func reflect(_ shot: Shot, _ listener: V3, echo: Float, nearby: Bool) {
        guard let place = shot.place else { return }
        let direct = simd_distance(place, listener)
        func travel(_ wall: V3) -> Float { simd_distance(place, wall) + simd_distance(wall, listener) }
        let ordered = nearby ? walls.sorted { travel($0) < travel($1) } : walls
        var count = 0
        for wall in ordered {
            if nearby && count == 2 { break }
            if nearby && simd_distance(wall, listener) > 150 { continue }
            let path = travel(wall)
            guard path > direct + (nearby ? 8 : 70) else { continue }
            var back = shot
            count += 1
            back.returning = true
            back.reflect = false
            back.tail = 0
            if !nearby { back.group = .nature }
            back.place = wall
            // A nearby shot is already timed to arrive by the direct path.
            back.delay += (path - (nearby ? direct : 0)) / Self.soundSpeed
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
        if let scanned, simd_distance(scanned, place) < 12 { return }
        scanned = place
        walls = []
        for ray in 0..<8 {
            let a = (Float(ray) + 0.3) * .pi / 4
            let way = SIMD2(cos(a), sin(a))
            var reach: Float = 10
            while reach < 4200 {
                let p = SIMD2(place.x, place.z) + way * reach
                let height = lake.height(p.x, p.y)
                if height > (reach <= 150 ? 5 : 25), lake.normal(p.x, p.y).y < 0.80 {
                    walls.append(V3(p.x, height, p.y))
                    break
                }
                reach += (reach < 150 ? 4 : 15) + reach * 0.03
            }
        }
        // More than five answers blur into one.
        walls = Array(walls.sorted { simd_distance($0, place) < simd_distance($1, place) }.prefix(5))
    }
}
