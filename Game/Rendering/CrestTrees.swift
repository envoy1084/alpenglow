import EngineCore
import EngineMetal
import Metal
import simd

/// Spruces along the ridges, where the distant ground is too coarse to show single trees against the sky.
final class CrestTrees {
    private let spots: MTLBuffer
    private let blocks: [SkylineBlock]
    private let paint: MTLRenderPipelineState

    init(_ device: MTLDevice, _ library: MTLLibrary, lake: LakeSurvey) throws {
        let (places, blocks) = Self.blocks(Self.crests(lake.basin))
        guard let spots = device.makeBuffer(bytes: places, length: places.count * MemoryLayout<V4>.stride) else {
            throw MetalFailure.allocation("trees on ridges")
        }
        (self.spots, self.blocks) = (spots, blocks)
        paint = try library.pipeline("raiseSpire", "paintSpire") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
    }

    /// Brings neighbours together, a square of 1.5 km after another.
    private static func blocks(_ places: [V4]) -> ([V4], [SkylineBlock]) {
        let side: Float = 1536
        let squares = Dictionary(grouping: places) { (SIMD2($0.x, $0.z) / side).rounded(.down) }
        var sorted: [V4] = []
        let blocks = squares.map { square, trees in
            let start = sorted.count
            sorted += trees
            return SkylineBlock(
                middle: (square + 0.5) * side, reach: side * 0.75, items: start..<sorted.count)
        }
        return (sorted, blocks)
    }

    /// Places below the tree line that stand out of their surroundings, with a number from 0 to 1 each.
    private static func crests(_ ground: HeightGrid) -> [V4] {
        let around = 9
        let step = 2
        // Metres above the ground sixty metres away on all sides.
        let rise: Float = 4
        var seed = Seed(value: 5150)
        var found: [V4] = []
        ground.samples.withUnsafeBufferPointer { samples in
            for row in stride(from: around, to: ground.size - around, by: step) {
                for column in stride(from: around, to: ground.size - around, by: step) {
                    let index = row * ground.size + column
                    let here = Float(samples[index])
                    let sides =
                        Float(samples[index - around]) + Float(samples[index + around])
                        + Float(samples[index - around * ground.size])
                        + Float(samples[index + around * ground.size])
                    guard (here - sides / 4) / 65535 * ground.range > rise else { continue }
                    let x = (Float(column) + 2 * seed.next() - Float(ground.size) / 2) * ground.spacing
                    let z = (Float(row) + 2 * seed.next() - Float(ground.size) / 2) * ground.spacing
                    let height = ground.height(x, z)
                    if height > 20, height < 1400 { found.append(V4(x, height, z, seed.next())) }
                }
            }
        }
        return found
    }

    /// The caller has bound what the far shore needs.
    func draw(_ encoder: MTLRenderCommandEncoder, _ frame: Frame, terrain: TerrainRenderer) {
        encoder.setRenderPipelineState(paint)
        encoder.setVertexTexture(terrain.woods, index: 5)
        for block in blocks where block.isSeen(frame) {
            encoder.setVertexBuffer(spots, offset: block.items.lowerBound * MemoryLayout<V4>.stride, index: 5)
            encoder.drawPrimitives(
                type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: block.items.count)
        }
    }
}
