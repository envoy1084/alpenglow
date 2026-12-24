import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// A baked animal: skin, feathers or fins, its skeleton at rest and its measurements. See Art/Wildlife/atlas.py.
struct AnimalModel {
    struct Bone: Decodable {
        let name: String
        let parent: Int
        let head: V3
    }

    private struct Head: Decodable {
        let vertices, indices: Int
        let reach: Float
        let bones: [Bone]
        let facts: [String: Float]
    }

    let mesh: IndexedMesh
    let color, surface: MTLTexture
    let bones: [Bone]
    let reach: Float
    let facts: [String: Float]

    init(_ textures: TextureLibrary, folder: URL, name: String) throws {
        let (head, geometry) = try Self.read(textures.device, folder: folder, name: name)
        mesh = geometry
        color = try textures.load(folder.appendingPathComponent(name + ".color.ktx"), color: true)
        surface = try textures.load(folder.appendingPathComponent(name + ".surface.ktx"), color: false)
        bones = head.bones
        reach = head.reach
        facts = head.facts
    }

    static func outline(_ device: MTLDevice, folder: URL, name: String) throws -> IndexedMesh {
        try read(device, folder: folder, name: name + "Outline").1
    }

    private static func read(_ device: MTLDevice, folder: URL, name: String) throws -> (Head, IndexedMesh) {
        let url = folder.appendingPathComponent(name + ".animal")
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), data.prefix(4) == Data("ANML".utf8)
        else { throw BuildError.resource("\(url.lastPathComponent) is missing. Run Art/Wildlife.") }
        let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        let head = try JSONDecoder().decode(Head.self, from: data[8..<(8 + length)])
        let start = 8 + length
        let middle = start + head.vertices * 32
        let mesh = try data.withUnsafeBytes { raw in
            try IndexedMesh(
                device: device, name: name,
                vertices: UnsafeRawBufferPointer(rebasing: raw[start..<middle]),
                stride: 32,
                triangles: UnsafeRawBufferPointer(rebasing: raw[middle..<(middle + head.indices * 4)]).bindMemory(
                    to: UInt32.self))
        }
        return (head, mesh)
    }
}
