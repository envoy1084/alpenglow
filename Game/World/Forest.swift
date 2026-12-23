import Foundation

/// What grows on the shore and the slopes. See Art/Forest/plant.py.
struct Forest {
    /// Names in Assets/Forest, in the order of `KINDS` in Art/Forest/grow.py. Each has levels 0, 1 and 2.
    static let kinds = [
        "SpruceA", "SpruceB", "SpruceC", "SpruceYoung", "BeechA", "BeechB", "BeechC", "BeechYoung", "MapleA",
        "MapleB",
        "AshA", "AshB", "HazelA", "HazelB", "Overhang", "Thicket",
    ]
    static let levels = 3
    /// Bytes per plant. Mirrors `Plant` in Shaders/Forest.h.
    static let stride = 24

    let folder: URL
    let plants: Data
    var count: Int { plants.count / Self.stride }
    /// How many of each kind there are.
    let tally: [Int]

    init(assets: URL) throws {
        folder = assets.appendingPathComponent("Forest")
        let file = folder.appendingPathComponent("Plants.bin")
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped), !data.isEmpty,
            data.count.isMultiple(of: Self.stride)
        else { throw BuildError.resource("Plants.bin is missing. Run make assets.") }
        plants = data
        var tally = [Int](repeating: 0, count: Self.kinds.count)
        data.withUnsafeBytes { raw in
            for start in Swift.stride(from: 16, to: raw.count, by: Self.stride) { tally[Int(raw[start])] += 1 }
        }
        self.tally = tally
    }
}
