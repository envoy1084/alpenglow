import EngineCore
import Foundation
import simd

/// Where the trees stand, for birds that perch and herds that keep to open ground.
struct Woods {
    private static let cell: Float = 16
    private let cells: [SIMD2<Int32>: [V4]]
    /// Shrubs and boughs that hang over the water, each as place and how far it spreads.
    private let low: [SIMD2<Int32>: [V4]]

    /// How far a plant spreads from its foot, as a share of its height. An overhanging one leans out over the water.
    private static let spread: [String: Float] = [
        "HazelA": 0.5, "HazelB": 0.6, "HazelC": 0.6, "Overhang": 1.3, "Thicket": 1,
        "BankAlder": 0.8, "BankBeech": 1.1, "BankAsh": 0.8, "BankHazel": 1, "BankSpruce": 0.75,
    ]
    private static let crown: Float = 0.27
    private static let widest: Float = 10

    init(_ forest: Forest) {
        let spreads =
            (Forest.pictured + Forest.bank.map(\.species) + Forest.gardenTrees).map { Self.spread[$0] }
            + Forest.gardenPlants.map { _ in 1 }
        var cells: [SIMD2<Int32>: [V4]] = [:]
        var low: [SIMD2<Int32>: [V4]] = [:]
        forest.plants.withUnsafeBytes { raw in
            for start in stride(from: 0, to: raw.count, by: Forest.stride) {
                func value(_ index: Int) -> Float {
                    raw.loadUnaligned(fromByteOffset: start + index * 4, as: Float.self)
                }
                if raw[start + 22] == 1 { continue }
                let plant = V4(value(0), value(1), value(2), value(3))
                let key = Self.key(plant.x, plant.z)
                if let spread = spreads[Int(raw[start + 16])] {
                    low[key, default: []].append(V4(plant.x, plant.y, plant.z, plant.w * spread))
                } else {
                    cells[key, default: []].append(plant)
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

    /// Nothing but short grass and clear air within `room` metres, counting how far each plant spreads.
    func open(_ place: SIMD2<Float>, _ room: Float) -> Bool {
        func clear(_ plant: V4, _ spread: Float) -> Bool {
            distance(SIMD2(plant.x, plant.z), place) > spread + room
        }
        let search = room + Self.widest
        return find(low, place, search).allSatisfy { clear($0, $0.w) }
            && find(cells, place, search).allSatisfy { clear($0, $0.w * Self.crown) }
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
