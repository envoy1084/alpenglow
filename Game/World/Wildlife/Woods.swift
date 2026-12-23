import EngineCore
import Foundation
import simd

/// Where the trees stand, for birds that perch and herds that keep to open ground.
struct Woods {
    private static let cell: Float = 16
    private let cells: [SIMD2<Int32>: [V4]]

    init(_ forest: Forest) {
        let shrubs = Forest.kinds.firstIndex(of: "HazelA") ?? Forest.kinds.count
        var cells: [SIMD2<Int32>: [V4]] = [:]
        forest.plants.withUnsafeBytes { raw in
            for start in stride(from: 0, to: raw.count, by: Forest.stride) where raw[start + 16] < shrubs {
                func value(_ index: Int) -> Float {
                    raw.loadUnaligned(fromByteOffset: start + index * 4, as: Float.self)
                }
                let tree = V4(value(0), value(1), value(2), value(3))
                cells[Self.key(tree.x, tree.z), default: []].append(tree)
            }
        }
        self.cells = cells
    }

    private static func key(_ x: Float, _ z: Float) -> SIMD2<Int32> {
        SIMD2(Int32((x / cell).rounded(.down)), Int32((z / cell).rounded(.down)))
    }

    /// Trees within `radius` metres, each as place and height.
    func trees(near place: SIMD2<Float>, _ radius: Float) -> [V4] {
        let low = Self.key(place.x - radius, place.y - radius)
        let high = Self.key(place.x + radius, place.y + radius)
        var found: [V4] = []
        for i in low.x...high.x {
            for j in low.y...high.y {
                found += (cells[SIMD2(i, j)] ?? []).filter { distance(SIMD2($0.x, $0.z), place) < radius }
            }
        }
        return found
    }
}
