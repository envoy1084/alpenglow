import EngineCore
import Foundation
import ImageIO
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
    private static let spacing: Float = 48
    private static let size = 512
    private struct Cell {
        var broadleaf: Float = 0
        var conifer: Float = 0
        var height: Float = 0
    }

    private var cells = [Cell](repeating: Cell(), count: ForestMap.size * ForestMap.size)
    /// Tops of tall trees near the water, where birds sing.
    private(set) var perches: [V3] = []

    init(_ lake: LakeSurvey) throws {
        for file in ["Trees.bin", "Falls.trees"] {
            try survey(lake.folder.appendingPathComponent(file))
        }
        try fill(lake)
    }

    private func survey(_ url: URL) throws {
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

    /// Fill unsurveyed cells with the same canopy heights the distant terrain uses.
    private func fill(_ lake: LakeSurvey) throws {
        let file = lake.folder.appendingPathComponent("Woods.png")
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.bitsPerPixel == 8,
            let texels = image.dataProvider?.data as Data?
        else { throw BuildError.resource("Woods.png is missing or not grey. Run make assets.") }
        let side = image.width / Self.size
        for index in cells.indices where cells[index].height == 0 {
            let i = index % Self.size
            let j = index / Self.size
            let x = (Float(i - Self.size / 2) + 0.5) * Self.spacing
            let z = (Float(j - Self.size / 2) + 0.5) * Self.spacing
            let ground = lake.height(x, z)
            guard ground > -30, ground < 520 else { continue }
            var tallest: Float = 0
            var crown = V3.zero
            var leaves: Float = 0
            for y in stride(from: 1, to: side, by: 2) {
                for u in stride(from: 1, to: side, by: 2) {
                    let tall = Float(texels[(j * side + y) * image.bytesPerRow + i * side + u]) * (40 / 255)
                    guard tall > 4 else { continue }
                    leaves += tall * tall / 900
                    if tall > tallest {
                        let step = Self.spacing / Float(side)
                        let px = x + (Float(u - side / 2) + 0.5) * step
                        let pz = z + (Float(y - side / 2) + 0.5) * step
                        let root = lake.height(px, pz)
                        if root <= 0 { continue }
                        crown = V3(px, root + tall * 0.85, pz)
                        tallest = tall
                    }
                }
            }
            guard tallest > 0 else { continue }
            let pine = 0.2 + 0.7 * simd_smoothstep(50, 500, ground)
            cells[index] = Cell(broadleaf: leaves * (1 - pine), conifer: leaves * pine, height: crown.y)
            if tallest > 9, crown.y < 100 { perches.append(crown) }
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
        for dj in -5...5 {
            for di in -5...5 {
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
