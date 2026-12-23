import EngineCore
import Foundation
import simd

/// Waterfalls where OpenStreetMap has them, heard as far as the air carries them.
final class Falls {
    private struct Drop {
        var emitter: Int
        var place: V3
        /// Metres of free fall.
        var height: Float
    }

    private let board: SoundBoard
    private var drops: [Drop] = []

    /// East and south of the origin, and the height of each fall in metres. The Giessbach comes down in fourteen steps.
    private static let sites: [(SIMD2<Float>, Float)] = [
        ([3490, -2057], 24), ([3610, -2004], 38), ([3718, -1955], 55), ([3760, -1770], 70),
        ([-774, 1164], 9), ([-3483, 3060], 30), ([3409, -5624], 60),
    ]

    init(_ board: SoundBoard, _ lake: LakeSurvey) throws {
        self.board = board
        let stream = try board.library.first("Stream")
        for (i, site) in Self.sites.enumerated() {
            let emitter = board.add(
                Emitter(
                    .nature, near: 9 + site.1 * 0.3, falloff: 0.95, spread: 0.12, recording: stream, grain: 0.9,
                    seed: 101 + UInt32(i)))
            drops.append(
                Drop(
                    emitter: emitter,
                    place: V3(site.0.x, lake.height(site.0.x, site.0.y) + site.1 * 0.3, site.0.y),
                    height: site.1))
        }
    }

    func update(eye: V3) {
        for drop in drops {
            let near = simd_distance(eye, drop.place) < 5200
            let size = min(1, drop.height / 60)
            board.textures[drop.emitter] =
                near
                ? Texture(
                    place: drop.place, rush: 0.20 + 0.12 * size, tone: 520 - 260 * size, width: 1.9, grain: 0.16,
                    pace: 0.62 - 0.2 * size)
                : Texture(place: drop.place)
        }
    }
}
