import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Every tree at every level in one pair of buffers, so that a pass binds them once.
struct TreeMeshes {
    /// Mirrors `Kind` in Shaders/Forest.h.
    struct Kind {
        var height, radius: Float
        var conifer: Float
        var spare: Float = 0
    }

    struct Part {
        let indices, first, base: Int
    }

    /// A wedge of a crown, or its long wood: where it lies in tree axes, and its triangles.
    struct Wedge: Decodable {
        let first, count: Int
        let middle: V3
        let reach: Float
    }

    private struct Head: Decodable {
        let parts: [Wedge]
        let vertices, indices: Int
        let height, radius: Float
    }

    /// Mirrors `TreeVertex` in Shaders/Forest.h.
    private static let stride = 28

    private(set) var kinds: [Kind] = []
    /// Mirror `partLevels` and `partCount` in Shaders/Forest.metal.
    static let wedgeLevels = 2
    static let wedgeCount = 25
    /// Of the finest levels, by kind, then level.
    private(set) var wedges: [Wedge] = []
    /// By kind, then level.
    private(set) var parts: [Part] = []
    let vertices, indices: MTLBuffer

    init(_ device: MTLDevice, _ forest: Forest) throws {
        var points = Data()
        var faces = Data()
        for name in Forest.kinds {
            for level in 0..<Forest.levels {
                let file = "\(name)\(level).tree"
                guard let data = try? Data(contentsOf: forest.folder.appendingPathComponent(file)),
                    data.prefix(4) == Data("ATRE".utf8)
                else { throw BuildError.resource("\(file) is missing. Run make assets.") }
                let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
                let head = try JSONDecoder().decode(Head.self, from: data[8..<(8 + length)])
                let start = 8 + length
                let middle = start + head.vertices * Self.stride
                guard data.count == middle + head.indices * 4 else { throw MetalFailure.invalidMesh(file) }
                parts.append(Part(indices: head.indices, first: faces.count / 4, base: points.count / Self.stride))
                if level < Self.wedgeLevels {
                    guard head.parts.count == Self.wedgeCount else { throw MetalFailure.invalidMesh(file) }
                    wedges += head.parts
                }
                points.append(data[start..<middle])
                faces.append(data[middle...])
                if level == 0 {
                    kinds.append(
                        Kind(height: head.height, radius: head.radius, conifer: name.hasPrefix("Spruce") ? 1 : 0))
                }
            }
        }
        func upload(_ data: Data, _ name: String) throws -> MTLBuffer {
            guard
                let buffer = data.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) })
            else { throw MetalFailure.allocation(name) }
            buffer.label = name
            return buffer
        }
        vertices = try upload(points, "Tree vertices")
        indices = try upload(faces, "Tree triangles")
    }

    func part(_ kind: Int, _ level: Int) -> Part { parts[kind * Forest.levels + level] }
}
