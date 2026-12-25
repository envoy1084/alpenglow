import EngineCore
import EngineMetal
import Foundation
import simd

/// One rock wall as Art/Shore/cliffs.py cut it: a grid along the wall and up it, and tiles over that grid at four
/// levels.
struct CliffWall {
    struct Head: Decodable {
        let rows, columns: Int
        let counts: [Int]
        let origin, low, high: V3
        /// The way along the wall, east and south.
        let along: SIMD2<Float>
    }

    static let grid = SIMD2(1025, 385)
    static let counts = [1, 4, 16, 64].map { (grid.x - 1) * (grid.y - 1) / (32 * $0) }
    static let pointBytes = grid.x * grid.y * 16
    static let tileBytes = counts.reduce(0, +) * 32

    let head: Head
    let points, tiles: Data
    /// The upright box round it, from its origin.
    let low, high: V3

    init(_ file: URL) throws {
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        guard bytes.count >= 8, bytes.prefix(4) == Data("ACLF".utf8) else {
            throw MetalFailure.invalidMesh(file.lastPathComponent)
        }
        let start = 8 + Int(bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        guard start <= bytes.count else { throw MetalFailure.invalidMesh(file.lastPathComponent) }
        let head = try JSONDecoder().decode(Head.self, from: bytes[8..<start])
        let middle = start + Self.pointBytes
        guard head.columns == Self.grid.x, head.rows == Self.grid.y, head.counts == Self.counts,
            bytes.count == middle + Self.tileBytes
        else { throw MetalFailure.invalidMesh(file.lastPathComponent) }
        self.head = head
        points = bytes[start..<middle]
        tiles = bytes[middle...]
        let corners = [head.low.x, head.high.x].flatMap { along in
            [head.low.z, head.high.z].map { inward in
                SIMD2(head.along.x * along - head.along.y * inward, head.along.y * along + head.along.x * inward)
            }
        }
        let least = corners.reduce(corners[0], simd_min), most = corners.reduce(corners[0], simd_max)
        low = V3(least.x, head.low.y, least.y)
        high = V3(most.x, head.high.y, most.y)
    }
}
