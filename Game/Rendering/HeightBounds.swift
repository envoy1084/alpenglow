import simd

/// Lowest and highest ground of the surveyed square, by blocks of growing size.
struct HeightBounds {
    /// Cells along the finest level. The basin's survey has sixteen samples to a cell.
    private static let cells = 256
    private let width: Float
    /// Low and high of each cell, finest level first.
    private var levels: [[SIMD2<Float>]] = []

    init(_ lake: LakeSurvey) {
        width = lake.basin.width
        var finest = Self.bounds(lake.basin, cells: Self.cells)
        for (grid, centre) in [(lake.shore, .zero), (lake.falls, LakeSurvey.fallsCentre)] {
            let cell = width / Float(Self.cells)
            let count = Int(grid.width / 32)
            let fine = Self.bounds(grid, cells: count)
            for z in 0..<count {
                for x in 0..<count {
                    let place = centre + (SIMD2(Float(x), Float(z)) + 0.5) * 32 - grid.width / 2
                    let at = ((place + width / 2) / cell).rounded(.down)
                    let index = Int(at.y) * Self.cells + Int(at.x)
                    finest[index] = Self.union(finest[index], fine[z * count + x])
                }
            }
        }
        levels = [finest]
        var side = Self.cells
        while side > 1 {
            let last = levels.last!
            side /= 2
            levels.append(
                (0..<side * side).map { index in
                    let at = index / side * 2 * side * 2 + index % side * 2
                    return Self.union(
                        Self.union(last[at], last[at + 1]),
                        Self.union(last[at + side * 2], last[at + side * 2 + 1])
                    )
                })
        }
    }

    private static func union(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> {
        [min(a.x, b.x), max(a.y, b.y)]
    }

    private static func bounds(_ grid: HeightGrid, cells: Int) -> [SIMD2<Float>] {
        let step = grid.size / cells
        return grid.samples.withUnsafeBufferPointer { samples in
            (0..<cells * cells).map { index in
                var (low, high) = (UInt16.max, UInt16.min)
                for z in 0..<step {
                    let row = (index / cells * step + z) * grid.size + index % cells * step
                    for x in row..<row + step {
                        low = min(low, samples[x])
                        high = max(high, samples[x])
                    }
                }
                return SIMD2(Float(low), Float(high)) / 65535 * grid.range + grid.low
            }
        }
    }

    /// Lowest and highest ground in a rectangle on XZ. Nil where part of it lies outside the survey.
    func callAsFunction(_ low: SIMD2<Float>, _ high: SIMD2<Float>) -> SIMD2<Float>? {
        guard min(low.x, low.y) > -width / 2, max(high.x, high.y) < width / 2 else { return nil }
        let span = max(high.x - low.x, high.y - low.y)
        var level = 0
        var cell = width / Float(Self.cells)
        while cell < span, level < levels.count - 1 {
            level += 1
            cell *= 2
        }
        let side = Self.cells >> level
        let (a, b) = ((low + width / 2) / cell, (high + width / 2) / cell)
        var found = SIMD2<Float>(.infinity, -.infinity)
        for z in Int(a.y)...min(side - 1, Int(b.y)) {
            for x in Int(a.x)...min(side - 1, Int(b.x)) { found = Self.union(found, levels[level][z * side + x]) }
        }
        return found
    }
}
