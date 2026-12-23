import EngineCore
import Foundation
import simd

/// Where the trees stand, for birds that perch and herds that keep to open ground.
struct Woods {
    private static let cell: Float = 16
    private let cells: [SIMD2<Int32>: [V4]]
    /// Shrubs and boughs that hang over the water.
    private let low: [SIMD2<Int32>: [V4]]

    init(_ forest: Forest) {
        let shrubs = Forest.kinds.firstIndex(of: "HazelA") ?? Forest.kinds.count
        var cells: [SIMD2<Int32>: [V4]] = [:]
        var low: [SIMD2<Int32>: [V4]] = [:]
        forest.plants.withUnsafeBytes { raw in
            for start in stride(from: 0, to: raw.count, by: Forest.stride) {
                func value(_ index: Int) -> Float {
                    raw.loadUnaligned(fromByteOffset: start + index * 4, as: Float.self)
                }
                let plant = V4(value(0), value(1), value(2), value(3))
                let key = Self.key(plant.x, plant.z)
                if raw[start + 16] < shrubs {
                    cells[key, default: []].append(plant)
                } else {
                    low[key, default: []].append(plant)
                }
            }
        }
        self.cells = cells
        self.low = low
    }

    private static func key(_ x: Float, _ z: Float) -> SIMD2<Int32> {
        SIMD2(Int32((x / cell).rounded(.down)), Int32((z / cell).rounded(.down)))
    }

    /// Trees within `radius` metres, each as place and height.
    func trees(near place: SIMD2<Float>, _ radius: Float) -> [V4] { find(cells, place, radius) }

    /// Nothing but short grass within `radius` metres.
    func open(_ place: SIMD2<Float>, _ radius: Float) -> Bool {
        find(low, place, radius).isEmpty && find(cells, place, radius).isEmpty
    }

    private func find(_ cells: [SIMD2<Int32>: [V4]], _ place: SIMD2<Float>, _ radius: Float) -> [V4] {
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
