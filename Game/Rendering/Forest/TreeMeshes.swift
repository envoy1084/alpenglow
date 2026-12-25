import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Every tree at every level in one pair of buffers, so that a pass binds them once.
struct TreeMeshes {
    /// Mirrors `Kind` in Shaders/Forest/Forest.h.
    struct Kind {
        var height, radius: Float
        var conifer: Float
        var start, count: UInt32
        var bottom: Float  // Cards are made from level zero.
        var low, spread: Float  // Culling must cover every level.
    }

    /// All four versions of the same branch, with a sphere enclosing even the coarsest sprays.
    private struct Branch {
        var bounds: V4
        var first = SIMD4<UInt32>.zero
        var count = SIMD4<UInt32>.zero
    }

    struct Part {
        let indices, first, base, wood: Int
    }

    private struct Head: Decodable {
        let vertices, indices, wood: Int
        let clusters: [Int]
        let bounds: [V4]
        let height, radius, bottom: Float
    }

    /// Mirrors `TreeVertex` in Shaders/Forest/Forest.h.
    private static let stride = 28

    private(set) var kinds: [Kind] = []
    /// By kind, then level.
    private(set) var parts: [Part] = []
    let vertices, indices, branches, groups: MTLBuffer

    init(_ device: MTLDevice, _ forest: Forest) throws {
        var points = Data()
        var faces = Data()
        var branches: [Branch] = []
        for name in Forest.kinds {
            let startBranch = branches.count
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
                parts.append(
                    Part(
                        indices: head.indices, first: faces.count / 4, base: points.count / Self.stride,
                        wood: head.wood))
                points.append(data[start..<middle])
                faces.append(data[middle...])
                if level == 0 {
                    kinds.append(
                        Kind(
                            height: head.height, radius: head.radius, conifer: Forest.conifer(name) ? 1 : 0,
                            start: UInt32(startBranch), count: UInt32(head.clusters.count),
                            bottom: head.bottom, low: head.bottom, spread: head.radius))
                    branches += head.bounds.map { Branch(bounds: $0) }
                } else {
                    let i = kinds.count - 1
                    kinds[i].low = min(kinds[i].low, head.bottom)
                    kinds[i].spread = max(kinds[i].spread, head.radius)
                }
                guard head.clusters.count == branches.count - startBranch, head.bounds.count == head.clusters.count
                else { throw MetalFailure.invalidMesh(file) }
                var cursor = points.count / Self.stride - head.clusters.reduce(0, +)
                for (index, count) in head.clusters.enumerated() {
                    let i = startBranch + index
                    let b = head.bounds[index]
                    let spread = distance(simd_make_float3(b), simd_make_float3(branches[i].bounds)) + b.w
                    branches[i].bounds.w = max(branches[i].bounds.w, spread)
                    branches[i].first[level] = UInt32(cursor)
                    branches[i].count[level] = UInt32(count)
                    cursor += count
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
        // Each object group writes the list of meshlets for 32 branches. Include overlap during a fade.
        for kind in kinds {
            for start in Swift.stride(from: Int(kind.start), to: Int(kind.start + kind.count), by: 32) {
                var maximum = 0
                for branch in branches[start..<min(start + 32, Int(kind.start + kind.count))] {
                    // Five curved twigs fit per meshlet up close. All other levels fit 96 source vertices.
                    let sizes = branch.count.indices.map {
                        let batch = $0 == 0 ? 30 : 96
                        return (Int(branch.count[$0]) + batch - 1) / batch
                    }
                    maximum += zip(sizes, sizes.dropFirst()).map(+).max() ?? 0
                }
                guard maximum <= 1024 else { throw MetalFailure.invalidMesh("Too many sprays per branch") }
            }
        }
        self.branches = try upload(branches.withUnsafeBytes { Data($0) }, "Tree branches")
        let bounds = Self.groves(forest, kinds)
        groups = try upload(bounds.withUnsafeBytes { Data($0) }, "Grove bounds")
        vertices = try upload(points, "Tree vertices")
        indices = try upload(faces, "Tree triangles")
    }

    // The planting pass stores neighbours together. Every SIMD group can reject its whole patch
    // before reading individual plants. A group crossing a tile edge simply gets a wider sphere.
    private static func groves(_ forest: Forest, _ kinds: [Kind]) -> [V4] {
        let slopes = kinds.map { V3($0.spread * 1.26, -min(0, $0.low), $0.spread * 1.26) / $0.height }
        let batch = 32
        return forest.plants.withUnsafeBytes { bytes in
            Swift.stride(from: 0, to: forest.count, by: batch).map { first in
                var low = V3(repeating: .infinity), high = -low
                for index in first..<min(first + batch, forest.count) {
                    let at = index * Forest.stride
                    let tree = bytes.loadUnaligned(fromByteOffset: at, as: V4.self)
                    let extent = tree.w * slopes[Int(bytes[at + 16])]
                    let base = simd_make_float3(tree)
                    low = min(low, base - extent)
                    high = max(high, base + V3(extent.x, tree.w, extent.z))
                }
                return V4((low + high) * 0.5, distance(low, high) * 0.505 + 1)
            }
        }
    }

    func part(_ kind: Int, _ level: Int) -> Part { parts[kind * Forest.levels + level] }
}
