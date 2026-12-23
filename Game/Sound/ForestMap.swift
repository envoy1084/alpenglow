import EngineCore
import Foundation
import simd

/// Which way the woods lie and how thick they are, from the surveyed trees.
final class ForestMap {
    struct Sector {
        /// Middle of the trees heard from here.
        var place = V3.zero
        /// 0 for open ground or water, about 1 inside the wood.
        var broadleaf: Float = 0
        var conifer: Float = 0
    }

    static let sectors = 4
    private static let spacing: Float = 24
    private static let size = 128
    private struct Cell {
        var broadleaf: Float = 0
        var conifer: Float = 0
        var height: Float = 0
    }

    private var cells = [Cell](repeating: Cell(), count: ForestMap.size * ForestMap.size)
    /// Tops of tall trees near the water, where birds sing.
    private(set) var perches: [V3] = []

    init(_ url: URL, lake: LakeSurvey) throws {
        let data = try Data(contentsOf: url)
        let stride = 32
        data.withUnsafeBytes { raw in
            for i in 0..<raw.count / stride {
                func value(_ k: Int) -> Float {
                    raw.loadUnaligned(fromByteOffset: i * stride + k * 4, as: Float.self)
                }
                let place = V3(value(0), value(1), value(2))
                let tall = value(3)
                guard let cell = Self.cell(place.x, place.z) else { continue }
                // Leaves grow with the square of the height.
                let leaves = tall * tall / 900
                if value(4) > 0.5 { cells[cell].conifer += leaves } else { cells[cell].broadleaf += leaves }
                cells[cell].height = max(cells[cell].height, place.y + tall * 0.7)
                if tall > 9, place.y < 60, i % 5 == 0 { perches.append(place + V3(0, tall * 0.85, 0)) }
            }
        }
    }

    private static func cell(_ x: Float, _ z: Float) -> Int? {
        let i = Int((x / spacing + Float(size) / 2).rounded(.down))
        let j = Int((z / spacing + Float(size) / 2).rounded(.down))
        return (0..<size).contains(i) && (0..<size).contains(j) ? j * size + i : nil
    }

    /// Leaves around the listener, by quarter of the compass, each fading with distance.
    func around(_ eye: V3) -> [Sector] {
        var result = [Sector](repeating: Sector(), count: Self.sectors)
        var weights = [Float](repeating: 0, count: Self.sectors)
        for dj in -10...10 {
            for di in -10...10 {
                let offset = SIMD2(Float(di), Float(dj)) * Self.spacing
                guard let index = Self.cell(eye.x + offset.x, eye.z + offset.y) else { continue }
                let cell = cells[index]
                let leaves = cell.broadleaf + cell.conifer
                guard leaves > 0 else { continue }
                let middle =
                    SIMD2(
                        (eye.x / Self.spacing).rounded(.down) + Float(di) + 0.5,
                        (eye.z / Self.spacing).rounded(.down) + Float(dj) + 0.5) * Self.spacing
                let distance = max(14, simd_distance(middle, [eye.x, eye.z]))
                let share = 1 / (distance * distance)
                let turn = atan2(middle.y - eye.z, middle.x - eye.x) / (2 * .pi) + 1
                let k = Int(turn * Float(Self.sectors)) % Self.sectors
                result[k].place += V3(middle.x, cell.height, middle.y) * leaves * share
                weights[k] += leaves * share
                result[k].broadleaf += cell.broadleaf * share
                result[k].conifer += cell.conifer * share
            }
        }
        for k in result.indices where weights[k] > 0 {
            result[k].place /= weights[k]
            // Power adds up over trees, so level goes with the root. 20 makes a full wood close to 1.
            result[k].broadleaf = min(1.3, sqrt(result[k].broadleaf * 20))
            result[k].conifer = min(1.3, sqrt(result[k].conifer * 20))
        }
        return result
    }
}
