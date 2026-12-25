import EngineCore
import EngineMetal
import Metal
import simd

/// The mountains around the lake out to fifty kilometres. The mesh is fine where a boat can see it. See
/// Art/FarShore/horizon.py.
final class Mountains {
    /// A piece of the mesh that is drawn or left out as a whole.
    private struct Block {
        let low, high: V3
        /// Those of each level, finest first.
        let triangles: [Range<Int>]
    }

    /// Rings of ground take over nearer to the eye than this along X and Z. Mirrors Shaders/Land/Mountains.h.
    private static let ringReach: Float = 6100
    /// Metres that woods can add to the ground.
    private static let woods: Float = 40

    private let mesh: IndexedMesh
    private let blocks: [Block]
    /// Radians by which each level strays from the survey, finest first.
    private let strays: [Float]
    private static let levels = 3
    let photo, normals, heights: MTLTexture
    /// Like the mountain shade of the basin, over the whole survey.
    let shade: MTLTexture
    /// Lowest height, range, width and texel.
    let extent: V4

    init(_ device: MTLDevice, folder: URL, queue: MTLCommandQueue) throws {
        let textures = TextureLibrary(device)
        let grid = try HeightGrid(folder.appendingPathComponent("Mountains.height"))
        extent = V4(grid.low, grid.range, grid.width, grid.spacing)
        heights = try textures.heights(grid, float: false, queue: queue)
        photo = try textures.load(folder.appendingPathComponent("MountainPhoto.ktx"), color: true)
        normals = try textures.load(folder.appendingPathComponent("MountainNormals.ktx"), color: false)
        shade = try device.computeTarget(.rgba16Float, 1024, 1024, label: "Wide mountain shade")
        let data = try Data(contentsOf: folder.appendingPathComponent("Mountains.mesh"), options: .alwaysMapped)
        let head = 16 + Self.levels * 4
        guard data.count > head, data.prefix(4) == Data("AMT2".utf8) else {
            throw BuildError.resource("Mountains.mesh is not a mesh of mountains. Run make assets.")
        }
        (mesh, blocks, strays) = try data.withUnsafeBytes { raw in
            func number(_ offset: Int) -> Float { raw.load(fromByteOffset: offset, as: Float.self) }
            func count(_ offset: Int) -> Int { Int(raw.load(fromByteOffset: offset, as: UInt32.self)) }
            let stride = 24 + Self.levels * 8
            let points = head + count(8) * stride
            let faces = points + count(4) * 12
            guard raw.count == faces + count(12) * 12 else {
                throw BuildError.resource("Mountains.mesh is cut short. Run make assets.")
            }
            let blocks = (0..<count(8)).map { index -> Block in
                let at = head + index * stride
                return Block(
                    low: V3(number(at), number(at + 4), number(at + 8)),
                    high: V3(number(at + 12), number(at + 16), number(at + 20)),
                    triangles: (0..<Self.levels).map { count(at + 24 + $0 * 8)..<count(at + 28 + $0 * 8) })
            }
            let mesh = try IndexedMesh(
                device: device, name: "Mountains", vertices: UnsafeRawBufferPointer(rebasing: raw[points..<faces]),
                stride: 12, triangles: raw[faces...].bindMemory(to: UInt32.self))
            return (mesh, blocks, (0..<Self.levels).map { number(16 + $0 * 4) })
        }
    }

    /// The mesh may be off by `stray` radians.
    func draw(
        _ encoder: MTLRenderCommandEncoder, _ frame: Frame, stray: Float, through opening: BoathouseOpening?
    ) {
        let eye = simd_make_float3(frame.eye)
        let sides = ViewSides(frame.clip, through: opening)
        let level = strays.lastIndex { $0 <= stray } ?? 0
        for block in blocks {
            let (low, high) = (block.low - eye, block.high - eye)
            let far = simd_max(abs(low), abs(high))
            guard max(far.x, far.z) > Self.ringReach else { continue }
            // The Earth curves away, see Shaders/Land/Terrain.metal.
            let drop = (far.x * far.x + far.z * far.z) / 1.272e7
            guard sides.sees(low: low - V3(0, drop, 0), high: high + V3(0, Self.woods, 0)) else { continue }
            mesh.draw(encoder, triangles: block.triangles[level])
        }
    }
}
