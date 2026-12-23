import EngineCore
import EngineMetal
import Metal
import simd

/// The mountains around the lake out to fifty kilometres. The mesh is fine where a boat can see it. See
/// Art/FarShore/horizon.py.
final class Mountains {
    private let mesh: IndexedMesh
    private let blocks: [SkylineBlock]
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
        guard data.count > 16, data.prefix(4) == Data("AMTN".utf8) else {
            throw BuildError.resource("Mountains.mesh is not a mesh of mountains. Run make assets.")
        }
        (mesh, blocks) = try data.withUnsafeBytes { raw in
            let counts = (1..<4).map { Int(raw.load(fromByteOffset: $0 * 4, as: UInt32.self)) }
            let points = 16 + counts[1] * 28
            let faces = points + counts[0] * 12
            guard raw.count == faces + counts[2] * 12 else {
                throw BuildError.resource("Mountains.mesh is cut short. Run make assets.")
            }
            let blocks = (0..<counts[1]).map { index -> SkylineBlock in
                func number(_ field: Int) -> Float {
                    raw.load(fromByteOffset: 16 + index * 28 + field * 4, as: Float.self)
                }
                func count(_ field: Int) -> Int {
                    Int(raw.load(fromByteOffset: 16 + index * 28 + field * 4, as: UInt32.self))
                }
                return SkylineBlock(
                    middle: SIMD2(number(0), number(1)), reach: number(2), items: count(5)..<count(6))
            }
            let mesh = try IndexedMesh(
                device: device, name: "Mountains", vertices: UnsafeRawBufferPointer(rebasing: raw[points..<faces]),
                stride: 12, triangles: raw[faces...].bindMemory(to: UInt32.self))
            return (mesh, blocks)
        }
    }

    func draw(_ encoder: MTLRenderCommandEncoder, _ frame: Frame) {
        for block in blocks where block.isSeen(frame) { mesh.draw(encoder, triangles: block.items) }
    }
}
