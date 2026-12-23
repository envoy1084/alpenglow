import EngineCore
import Foundation
import simd

/// Upright posts of space, that houses, jetties and walls fill.
struct BuiltSpace {
    static let width: Float = 0.8

    struct Post {
        let x, z: Float
        var low, high: Float
    }

    private(set) var posts: [Post] = []
    private var found: [SIMD2<Int32>: Int] = [:]
    /// Points come in rows, so the next one mostly falls into the same post.
    private var last: (cell: SIMD2<Int32>, index: Int)?

    private struct Place: Decodable {
        let model: String
        let position: [Float]
        let heading: Float
        var pitch: Float?
    }

    /// The coarse version of a model as loose triangles.
    private struct Shape {
        private struct Head: Decodable { let vertices, indices: Int }
        var corners: [V3] = []
        var low = V3(repeating: .infinity)

        init(_ url: URL) throws {
            guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
                data.prefix(4) == Data("AMDL".utf8)
            else { throw BuildError.resource("\(url.lastPathComponent) is missing. Run make assets.") }
            let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
            let head = try JSONDecoder().decode(Head.self, from: data[8..<(8 + length)])
            let start = 8 + length
            corners.reserveCapacity(head.indices)
            data.withUnsafeBytes { raw in
                for index in 0..<head.indices {
                    let vertex = raw.loadUnaligned(
                        fromByteOffset: start + head.vertices * 24 + index * 4, as: UInt32.self)
                    let at = start + Int(vertex) * 24
                    let p = V3(
                        raw.loadUnaligned(fromByteOffset: at, as: Float.self),
                        raw.loadUnaligned(fromByteOffset: at + 4, as: Float.self),
                        raw.loadUnaligned(fromByteOffset: at + 8, as: Float.self))
                    corners.append(p)
                    low = simd_min(low, p)
                }
            }
        }
    }

    /// Everything listed in Assets/Structures whose foot is below `ceiling`, and the houses of the far villages.
    init(_ assets: URL, below ceiling: Float) throws {
        let files = FileManager.default
        let folder = assets.appendingPathComponent("Structures")
        let lists = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var shapes: [String: Shape] = [:]
        for list in lists.filter({ $0.pathExtension == "json" }).sorted(by: { $0.path < $1.path }) {
            for place in try JSONDecoder().decode([Place].self, from: Data(contentsOf: list)) {
                let shape =
                    try shapes[place.model]
                    ?? Shape(assets.appendingPathComponent("Models/\(place.model)Far.model"))
                shapes[place.model] = shape
                guard place.position[1] + shape.low.y < ceiling else { continue }
                fill(
                    shape,
                    translation(V3(place.position[0], place.position[1], place.position[2]))
                        * rotation(-place.heading * .pi / 180, [0, 1, 0])
                        * rotation((place.pitch ?? 0) * .pi / 180, [1, 0, 0]))
            }
        }
        try fillHouses(assets.appendingPathComponent("FarShore/Houses.bin"), below: ceiling)
        found = [:]
    }

    private mutating func fill(_ shape: Shape, _ place: Matrix) {
        for index in stride(from: 0, to: shape.corners.count, by: 3) {
            let a = simd_make_float3(place * V4(shape.corners[index], 1))
            let b = simd_make_float3(place * V4(shape.corners[index + 1], 1)) - a
            let c = simd_make_float3(place * V4(shape.corners[index + 2], 1)) - a
            let steps = max(1, Int(max(length(b), length(c), length(b - c)) / (Self.width * 0.8)) + 1)
            for i in 0...steps {
                for j in 0...(steps - i) {
                    let p = a + b * (Float(i) / Float(steps)) + c * (Float(j) / Float(steps))
                    fill(p.x, p.z, p.y...p.y)
                }
            }
        }
    }

    private mutating func fill(_ x: Float, _ z: Float, _ span: ClosedRange<Float>) {
        let cell = SIMD2(Int32((x / Self.width).rounded(.down)), Int32((z / Self.width).rounded(.down)))
        if let index = last?.cell == cell ? last?.index : found[cell] {
            last = (cell, index)
            posts[index].low = min(posts[index].low, span.lowerBound)
            posts[index].high = max(posts[index].high, span.upperBound)
        } else {
            found[cell] = posts.count
            last = (cell, posts.count)
            posts.append(
                Post(
                    x: (Float(cell.x) + 0.5) * Self.width, z: (Float(cell.y) + 0.5) * Self.width,
                    low: span.lowerBound, high: span.upperBound))
        }
    }

    /// Twelve floats a house: place, turn, width, length, eaves, ridge, then its colours. See Art/FarShore/bake.py.
    private mutating func fillHouses(_ url: URL, below ceiling: Float) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        let record = 12
        data.withUnsafeBytes { raw in
            for start in stride(from: 0, to: raw.count - record * 4 + 1, by: record * 4) {
                func value(_ index: Int) -> Float {
                    raw.loadUnaligned(fromByteOffset: start + index * 4, as: Float.self)
                }
                guard value(1) < ceiling else { continue }
                let (wide, long) = (value(4) / 2, value(5) / 2)
                let along = SIMD2(cos(value(3)), sin(value(3)))
                let across = SIMD2(-along.y, along.x)
                for u in stride(from: -long, through: long, by: 0.7) {
                    for v in stride(from: -wide, through: wide, by: 0.7) {
                        let spot = SIMD2(value(0), value(2)) + along * u + across * v
                        fill(spot.x, spot.y, (value(1) - 2)...(value(1) + value(7)))
                    }
                }
            }
        }
    }
}
