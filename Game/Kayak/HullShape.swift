import EngineCore
import Foundation
import simd

/// Closed outline of the hull and deck, for water pressure. Baked by Art/Models/export_proxy.py.
struct HullShape {
    let points: [V3]
    let faces: [SIMD3<Int32>]

    static let water: Float = 999.7
    static let gravity: Float = 9.81

    init(_ url: URL) throws {
        let data = try Data(contentsOf: url)
        let (count, triangles) = data.withUnsafeBytes {
            (Int($0.load(as: UInt32.self)), Int($0.load(fromByteOffset: 4, as: UInt32.self)))
        }
        guard data.count == 8 + count * 12 + triangles * 12 else {
            throw BuildError.resource("\(url.lastPathComponent) is damaged. Run make assets.")
        }
        points = data.withUnsafeBytes { raw in
            (0..<count).map { i in
                let at = 8 + i * 12
                return V3(
                    raw.loadUnaligned(fromByteOffset: at, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                    raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self))
            }
        }
        faces = data.withUnsafeBytes { raw in
            (0..<triangles).map { i in
                let at = 8 + count * 12 + i * 12
                return SIMD3(
                    raw.loadUnaligned(fromByteOffset: at, as: Int32.self),
                    raw.loadUnaligned(fromByteOffset: at + 4, as: Int32.self),
                    raw.loadUnaligned(fromByteOffset: at + 8, as: Int32.self))
            }
        }
    }

    struct Pressure {
        /// World axes, newtons, and moment about the hull origin.
        var force = V3.zero
        var moment = V3.zero
        /// Wetted skin in square metres.
        var wetted: Float = 0
    }

    /// Water pressure over every wetted triangle. `depth` gives metres below the surface for each corner.
    func pressure(rotation: simd_float3x3, depth: (V3) -> Float) -> Pressure {
        var result = Pressure()
        let world = points.map { rotation * $0 }
        let depths = world.map(depth)
        for face in faces {
            let index = [Int(face.x), Int(face.y), Int(face.z)]
            let p = index.map { world[$0] }
            let d = index.map { depths[$0] }
            let under = d.filter { $0 > 0 }.count
            if under == 0 { continue }
            if under == 3 {
                Self.add(p[0], p[1], p[2], d[0], d[1], d[2], &result)
                continue
            }
            // Cut at the waterline. The lone corner is the one on its own side of it.
            let lone = (0..<3).first { (d[$0] > 0) == (under == 1) } ?? 0
            let b = (lone + 1) % 3
            let c = (lone + 2) % 3
            let u = d[lone] / (d[lone] - d[b])
            let v = d[lone] / (d[lone] - d[c])
            let pb = p[lone] + (p[b] - p[lone]) * u
            let pc = p[lone] + (p[c] - p[lone]) * v
            if under == 1 {
                Self.add(p[lone], pb, pc, d[lone], 0, 0, &result)
            } else {
                Self.add(pb, p[b], p[c], 0, d[b], d[c], &result)
                Self.add(pb, p[c], pc, 0, d[c], 0, &result)
            }
        }
        return result
    }

    private static func add(
        _ a: V3, _ b: V3, _ c: V3, _ da: Float, _ db: Float, _ dc: Float, _ result: inout Pressure
    ) {
        let area = cross(b - a, c - a) * 0.5
        let mean = (da + db + dc) / 3
        let push = area * (-water * gravity * mean)
        // Pressure grows with depth, so it acts below the middle of the triangle.
        let sum = da + db + dc
        let at =
            sum > 1e-6
            ? (a * (da * 2 + db + dc) + b * (da + db * 2 + dc) + c * (da + db + dc * 2)) / (4 * sum)
            : (a + b + c) / 3
        result.force += push
        result.moment += cross(at, push)
        result.wetted += length(area)
    }
}
