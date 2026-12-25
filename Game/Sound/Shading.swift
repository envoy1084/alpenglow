import EngineCore
import simd

/// A land mask for sound. Test one path per frame, giving a new call priority over the steady sources.
struct Shading {
    private struct Path {
        var blocked = false
        var shade: Float = 0
    }

    private let lake: LakeSurvey
    private var paths: [Path]
    private var turn = 0
    private var waiting: [Shot] = []

    init(_ lake: LakeSurvey, count: Int) {
        self.lake = lake
        paths = Array(repeating: Path(), count: count)
    }

    func blocked(_ eye: V3, _ place: V3) -> Bool {
        // Leave both ends out. A source on the bank often lies right on the survey.
        let step = (place - eye) / 25
        for i in 1...24 {
            let p = eye + step * Float(i)
            if lake.height(p.x, p.z) > p.y { return true }
        }
        return false
    }

    mutating func update(_ board: SoundBoard, listener: V3, _ dt: Float) {
        for i in waiting.indices { waiting[i].delay = max(0, waiting[i].delay - dt) }
        // A clock can schedule a whole hour of strikes together. They share a single ray.
        board.cues.removeAll {
            guard case .shot(let shot) = $0, let p = shot.place, !shot.returning,
                simd_distance_squared(p, listener) > 30 * 30
            else { return false }
            waiting.append(shot)
            return true
        }
        if let place = waiting.first?.place {
            let shade: Float = blocked(listener, place) ? 1 : 0
            waiting.removeAll { shot in
                guard shot.place == place else { return false }
                var heard = shot
                heard.shade = shade
                board.play(heard)
                return true
            }
        } else {
            for _ in paths.indices {
                let i = turn
                turn = (turn + 1) % paths.count
                let source = board.textures[i]
                guard source.rush + source.grain + source.bubbles > 0,
                    simd_distance_squared(listener, source.place) > 30 * 30
                else {
                    paths[i].blocked = false
                    continue
                }
                paths[i].blocked = blocked(listener, source.place)
                break
            }
        }
        for i in paths.indices {
            let step = dt / 3
            paths[i].shade = min(1, max(0, paths[i].shade + (paths[i].blocked ? step : -step)))
            board.textures[i].shade = simd_smoothstep(0, 1, paths[i].shade)
        }
    }
}

/// A shelf centred on 1 kHz. At full shade the bass loses 5 dB and the treble 14 dB.
struct SoundShadow {
    private var low = Smooth()

    mutating func apply(_ input: Samples, _ shade: Float, _ count: Int) {
        guard shade > 0 else { return }
        // The zero of the shelf is above the pole. Their geometric mean is the crossover.
        let share = Smooth.share(596)
        for n in 0..<count {
            let x = input[n]
            let bass = low.pass(x, share)
            input[n] = x + shade * (0.3775 * bass - 0.8152 * x)
        }
    }
}
