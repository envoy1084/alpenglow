import EngineCore
import Foundation
import simd

/// Waterline sections of stone and dead wood cut by the shore bakes.
struct ShoreRocks {
    private struct Section: Decodable {
        let box: Obstacle

        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            func vector() throws -> V3 {
                try V3(row.decode(Float.self), row.decode(Float.self), row.decode(Float.self))
            }
            box = try Obstacle(position: vector(), halfExtents: vector(), heading: row.decode(Float.self))
        }
    }

    private static let cell: Float = 16
    private var cells: [SIMD2<Int32>: [Obstacle]] = [:]

    static func load(_ assets: URL) throws -> [Obstacle] {
        try ["rocks", "cliff"].flatMap { name in
            let file = assets.appendingPathComponent("Shore/\(name).json")
            return try JSONDecoder().decode([Section].self, from: Data(contentsOf: file)).map(\.box)
        }
    }

    init(assets: URL) throws {
        for box in try Self.load(assets) {
            cells[Self.cell(box.position.x, box.position.z), default: []].append(box)
        }
    }

    /// The largest search is 10 m for the wake. No section reaches another 6 m.
    func obstacles(near point: V3, within reach: Float) -> [Obstacle] {
        let middle = Self.cell(point.x, point.z)
        let here = SIMD2(point.x, point.z)
        var found: [Obstacle] = []
        for x in -1...1 as ClosedRange<Int32> {
            for z in -1...1 as ClosedRange<Int32> {
                guard let boxes = cells[middle &+ SIMD2(x, z)] else { continue }
                for box in boxes where distance(SIMD2(box.position.x, box.position.z), here) < reach + box.reach {
                    if box.nearest(here).distance < reach { found.append(box) }
                }
            }
        }
        return found
    }

    private static func cell(_ x: Float, _ z: Float) -> SIMD2<Int32> {
        SIMD2(Int32((x / cell).rounded(.down)), Int32((z / cell).rounded(.down)))
    }
}
