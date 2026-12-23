import EngineCore
import Foundation
import simd

/// One square of surveyed heights in metres above the lake, centred on the world origin.
struct HeightGrid {
    let size: Int
    let spacing: Float
    let low: Float
    let range: Float
    let samples: [UInt16]
    var width: Float { Float(size) * spacing }

    init(_ url: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        guard data.count > 20, data.prefix(4) == Data("AHGT".utf8) else {
            throw BuildError.resource("\(url.lastPathComponent) is not a height grid. Run make assets.")
        }
        (size, spacing, low, range) = data.withUnsafeBytes {
            (
                Int($0.loadUnaligned(fromByteOffset: 4, as: UInt32.self)),
                $0.loadUnaligned(fromByteOffset: 8, as: Float.self),
                $0.loadUnaligned(fromByteOffset: 12, as: Float.self),
                $0.loadUnaligned(fromByteOffset: 16, as: Float.self)
            )
        }
        let count = size * size
        guard data.count == 20 + 2 * count else {
            throw BuildError.resource("\(url.lastPathComponent) is cut short. Run make assets.")
        }
        samples = data.withUnsafeBytes { raw in
            [UInt16](unsafeUninitializedCapacity: count) { target, used in
                UnsafeMutableRawBufferPointer(target).copyMemory(
                    from: UnsafeRawBufferPointer(rebasing: raw[20...]))
                used = count
            }
        }
    }

    func covers(_ x: Float, _ z: Float) -> Bool { max(abs(x), abs(z)) < width * 0.5 - 2 * spacing }

    func height(_ x: Float, _ z: Float) -> Float {
        let limit = Float(size) - 1.001
        let u = min(limit, max(0, x / spacing + Float(size) * 0.5 - 0.5))
        let v = min(limit, max(0, z / spacing + Float(size) * 0.5 - 0.5))
        let i = Int(u)
        let j = Int(v)
        let s = u - Float(i)
        let t = v - Float(j)
        func at(_ i: Int, _ j: Int) -> Float { Float(samples[j * size + i]) }
        let near = at(i, j) * (1 - s) + at(i + 1, j) * s
        let far = at(i, j + 1) * (1 - s) + at(i + 1, j + 1) * s
        return low + (near * (1 - t) + far * t) / 65535 * range
    }
}

/// Lake bed, banks and mountains from the swisstopo surveys. See Art/Lake.
final class LakeSurvey: Sendable {
    let folder: URL
    let basin: HeightGrid
    let shore: HeightGrid
    /// The Giessbach ravine and its landing.
    let falls: HeightGrid
    static let fallsCentre = SIMD2<Float>(3650, -2050)

    init(assets: URL) throws {
        folder = assets.appendingPathComponent("Lake")
        basin = try HeightGrid(folder.appendingPathComponent("Basin.height"))
        shore = try HeightGrid(folder.appendingPathComponent("Shore.height"))
        falls = try HeightGrid(folder.appendingPathComponent("Falls.height"))
    }

    func height(_ x: Float, _ z: Float) -> Float {
        if shore.covers(x, z) { return shore.height(x, z) }
        let there = SIMD2(x, z) - Self.fallsCentre
        return falls.covers(there.x, there.y) ? falls.height(there.x, there.y) : basin.height(x, z)
    }

    func normal(_ x: Float, _ z: Float) -> V3 {
        let e: Float = 0.6
        return normalize([
            height(x - e, z) - height(x + e, z), 2 * e, height(x, z - e) - height(x, z + e),
        ])
    }
}
