import EngineCore
import Foundation
import simd

/// Waves on the nearest banks, one stretch of shore in each quarter of the compass.
final class ShoreSound {
    private struct Bank {
        var emitter: Int
        var place: V3?
        /// 0 for a shelving beach, 1 for rock or a wall.
        var steep: Float = 0
        var wash: Float = 0
        /// Where it is heard. It follows `place` slowly, because the nearest stone can jump as the boat drifts.
        var heard: V3?
    }

    private static let reach: Float = 240
    private let board: SoundBoard
    private var banks: [Bank]
    private var turn = 0

    init(_ board: SoundBoard) throws {
        self.board = board
        let wash = try board.library.first("LakeWash")
        banks = (0..<4).map {
            Bank(
                emitter: board.add(
                    Emitter(
                        .water, near: 5, falloff: 1.05, spread: 0.25, recording: wash, grain: 1.7,
                        seed: 61 + UInt32($0))))
        }
    }

    /// Metres from the listener to the nearest bank, for others who need it.
    private(set) var distance: Float = ShoreSound.reach

    func update(_ lake: LakeSurvey, _ swell: Swell, eye: V3, _ dt: Float) {
        guard dt > 0 else { return }
        // One quarter each frame: the lake does not move.
        look(lake, from: eye, quarter: turn % 4)
        turn += 1
        distance = banks.compactMap { $0.place.map { simd_distance($0, eye) } }.min() ?? Self.reach
        // Close under a bank or between the walls of a boathouse the same ripple would be heard four times over.
        let shares = banks.map { bank in bank.place.map { 5 / max(5, simd_distance($0, eye)) } ?? 0 }
        let crowd = max(1, sqrt(shares.reduce(0) { $0 + $1 * $1 }))
        let soft = (0.5 + 0.5 * min(1, distance / 9)) / crowd
        for i in banks.indices {
            var texture = board.textures[banks[i].emitter]
            guard let place = banks[i].place else {
                banks[i].heard = nil
                texture.grain = 0
                texture.ring = 0
                board.textures[banks[i].emitter] = texture
                continue
            }
            let water = swell.surface(place.x, place.z)
            // A crest arriving pushes the wash up. It hisses back over the stones for a second.
            let push = min(1.6, max(0, water.flow.y) * 7)
            banks[i].wash = max(push, banks[i].wash * exp(-dt / 0.9))
            let wash = banks[i].wash
            let steep = banks[i].steep
            let from = banks[i].heard ?? place
            banks[i].heard = from + (place - from) * (1 - exp(-dt / 1.2))
            texture.place = banks[i].heard ?? place
            texture.grain = (0.06 + 0.38 * wash * wash) * (1 - 0.45 * steep) * soft
            texture.pace = 1.05 - 0.2 * min(1, wash) + 0.1 * steep
            texture.bubbles = (4 + 60 * wash) * (0.4 + 0.6 * steep)
            texture.radius = 3 + 4.5 * steep
            texture.ring = (0.05 + 0.18 * wash * (0.4 + 0.6 * steep)) * soft
            board.textures[banks[i].emitter] = texture
        }
    }

    private func look(_ lake: LakeSurvey, from eye: V3, quarter: Int) {
        var best = Self.reach
        banks[quarter].place = nil
        for ray in 0..<5 {
            let a = (Float(quarter) + (Float(ray) + 0.5) / 5) * .pi / 2
            let way = SIMD2(cos(a), sin(a))
            var reach: Float = 1
            while reach < best {
                let p = SIMD2(eye.x, eye.z) + way * reach
                if lake.height(p.x, p.y) > -0.02 {
                    best = reach
                    banks[quarter].place = V3(p.x, 0, p.y)
                    banks[quarter].steep = min(1, max(0, (1 - lake.normal(p.x, p.y).y) * 3.2))
                    break
                }
                reach += max(1, reach * 0.05)
            }
        }
    }
}
