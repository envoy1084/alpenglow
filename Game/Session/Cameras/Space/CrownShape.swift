import EngineCore
import Foundation
import simd

/// The outline of one kind of tree: how far leaves and wood reach from the trunk, by height and direction.
struct CrownShape {
    private static let bands = 12
    private static let sectors = 8

    let height: Float
    let conifer: Bool
    /// The farthest leaf from the trunk.
    let radius: Float
    /// Metres from the trunk for each band and sector, bands upwards.
    private let reach: [Float]

    private struct Head: Decodable {
        let vertices: Int
        let height: Float
    }

    init(_ folder: URL, _ name: String) throws {
        let file = folder.appendingPathComponent("\(name)1.tree")
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped), data.prefix(4) == Data("ATRE".utf8)
        else { throw BuildError.resource("\(file.lastPathComponent) is missing. Run make assets.") }
        let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        let head = try JSONDecoder().decode(Head.self, from: data[8..<(8 + length)])
        height = head.height
        conifer = name.hasPrefix("Spruce")
        var found = [[Float]](repeating: [], count: Self.bands * Self.sectors)
        data.withUnsafeBytes { raw in
            for vertex in 0..<head.vertices {
                let at = 8 + length + vertex * 28
                let p = V3(
                    raw.loadUnaligned(fromByteOffset: at, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self))
                let band = min(Self.bands - 1, max(0, Int(p.y / head.height * Float(Self.bands))))
                let sector = Int((atan2(p.z, p.x) / (2 * .pi) + 1) * Float(Self.sectors) + 0.5) % Self.sectors
                found[band * Self.sectors + sector].append(length2(p.x, p.z))
            }
        }
        // A few twigs stand out of every crown. They bend out of the way of a lens.
        reach = found.map { $0.isEmpty ? 0 : $0.sorted()[$0.count * 97 / 100] }
        radius = reach.max() ?? 0
    }

    /// Metres to the outline, negative inside. `place` is from the foot of the trunk in the tree's own axes, stretched
    /// by `wide` and `tall`.
    func distance(_ place: V3, wide: Float, tall: Float) -> Float {
        let out = length2(place.x, place.z)
        let turn = (atan2(place.z, place.x) / (2 * .pi) + 1) * Float(Self.sectors)
        let sector = Int(turn)
        let share = turn - Float(sector)
        let left = sector % Self.sectors
        let right = (sector + 1) % Self.sectors
        let half = height * tall / Float(Self.bands) / 2
        var nearest = Float.infinity
        for band in 0..<Self.bands {
            let row = band * Self.sectors
            let radius = mix(reach[row + left], reach[row + right], t: share) * wide
            guard radius > 0 else { continue }
            let over = max(0, abs(place.y - half * Float(2 * band + 1)) - half)
            let beside = out - radius
            nearest = min(nearest, over == 0 ? beside : length2(max(0, beside), over))
        }
        return nearest
    }
}

@inline(__always)
func length2(_ x: Float, _ y: Float) -> Float { (x * x + y * y).squareRoot() }
