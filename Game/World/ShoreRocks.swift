import EngineCore
import Foundation
import simd

/// Rocks at the waterline that a boat can touch, from Art/Shore/scatter.py.
struct ShoreRocks {
    struct Rock {
        let centre: V3
        let radius: Float
    }

    private static let cell: Float = 16
    private var cells: [SIMD2<Int32>: [Rock]] = [:]

    init(assets: URL) throws {
        let data = try Data(contentsOf: assets.appendingPathComponent("Shore/rocks.json"))
        for row in try JSONDecoder().decode([SIMD4<Float>].self, from: data) {
            let rock = Rock(centre: simd_make_float3(row), radius: row.w)
            cells[Self.cell(row.x, row.z), default: []].append(rock)
        }
    }

    /// The same rocks as boxes a kayak can bump into.
    func obstacles(near point: V3, within reach: Float) -> [Obstacle] {
        near(point, within: reach).map {
            Obstacle(position: $0.centre, halfExtents: V3(0.7, 0.8, 0.7) * $0.radius, heading: 0)
        }
    }

    /// Rocks whose surface may lie within `reach` metres of a point. `reach` is at most 10.
    func near(_ point: V3, within reach: Float) -> [Rock] {
        let middle = Self.cell(point.x, point.z)
        var found: [Rock] = []
        for x in -1...1 as ClosedRange<Int32> {
            for z in -1...1 as ClosedRange<Int32> {
                found += (cells[middle &+ SIMD2(x, z)] ?? []).filter {
                    distance($0.centre, point) < reach + $0.radius
                }
            }
        }
        return found
    }

    private static func cell(_ x: Float, _ z: Float) -> SIMD2<Int32> {
        SIMD2(Int32((x / cell).rounded(.down)), Int32((z / cell).rounded(.down)))
    }
}
