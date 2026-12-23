import Foundation

/// Lists what may lie near each square of the lake, so that a question about one place looks at few things.
struct CellIndex {
    static let cell: Float = 12
    /// Things are listed in every square they come this close to, in metres.
    static let margin: Float = 3
    static let half: Float = 6600
    private static let width = Int(2 * half / cell)

    struct Item {
        let x, z, radius: Float
    }

    private var starts: [Int32]
    private var entries: [Int32]
    /// Squares to the nearest one that lists anything.
    private var gap: [UInt8]

    init(_ items: [Item]) {
        let width = Self.width
        var counts = [Int32](repeating: 0, count: width * width + 1)
        func each(_ item: Item, _ visit: (Int) -> Void) {
            let reach = item.radius + Self.margin
            func at(_ v: Float) -> Int { min(width - 1, max(0, Int((v + Self.half) / Self.cell))) }
            guard max(abs(item.x), abs(item.z)) + reach < Self.half else { return }
            for j in at(item.z - reach)...at(item.z + reach) {
                for i in at(item.x - reach)...at(item.x + reach) { visit(j * width + i) }
            }
        }
        for item in items { each(item) { counts[$0 + 1] += 1 } }
        var gap = [UInt8](repeating: 0, count: width * width)
        for index in gap.indices {
            gap[index] = counts[index + 1] > 0 ? 0 : 20
            counts[index + 1] += counts[index]
        }
        var next = counts
        var entries = [Int32](repeating: 0, count: Int(counts[width * width]))
        for (number, item) in items.enumerated() {
            each(item) {
                entries[Int(next[$0])] = Int32(number)
                next[$0] += 1
            }
        }
        for forward in [true, false] {
            let step = forward ? -1 : 1
            for k in 0..<(width * width) {
                let index = forward ? k : width * width - 1 - k
                let (i, j) = (index % width, index / width)
                guard i > 0, j > 0, i < width - 1, j < width - 1 else { continue }
                let row = index + step * width
                let least = min(gap[index + step], gap[row - 1], gap[row], gap[row + 1])
                gap[index] = min(gap[index], least + 1)
            }
        }
        starts = counts
        self.entries = entries
        self.gap = gap
    }

    /// What may be within the margin of a place, or how far away everything surely is.
    @inline(__always)
    func near(_ x: Float, _ z: Float) -> (entries: ArraySlice<Int32>, free: Float) {
        let i = Int((x + Self.half) / Self.cell)
        let j = Int((z + Self.half) / Self.cell)
        guard x > -Self.half, z > -Self.half, i < Self.width, j < Self.width else { return ([], Self.margin) }
        let index = j * Self.width + i
        let free = Self.margin + Float(max(0, Int(gap[index]) - 1)) * Self.cell
        return (entries[Int(starts[index])..<Int(starts[index + 1])], free)
    }
}
