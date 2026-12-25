import EngineCore
import simd

/// Finds a way over open water, round every headland, for a boat that goes from one shore to another.
struct WaterWay {
    /// Metres between the places it looks at.
    private static let step: Float = 40
    /// Metres of water a way keeps under the boat, and the least it has between two places.
    private static let depth: (kept: Float, least: Float) = (2, 1)
    /// Costs of a step straight on and across, in fifths of a step.
    private static let costs = (straight: 5, across: 7)

    private let lake: LakeSurvey
    private let low: SIMD2<Int32>
    private let size: SIMD2<Int32>

    /// `from` and `to` are the corners of the water it may use.
    init(_ lake: LakeSurvey, from: SIMD2<Float>, to: SIMD2<Float>) {
        self.lake = lake
        low = SIMD2<Int32>(simd_min(from, to) / Self.step)
        size = SIMD2<Int32>(simd_max(from, to) / Self.step) &- low &+ 1
    }

    /// The corners of the way from `start` to the water nearest to `end`. Empty when the start lies ashore.
    func points(from start: SIMD2<Float>, to end: SIMD2<Float>) -> [SIMD2<Float>] {
        let count = Int(size.x * size.y)
        var cost = [Int](repeating: .max, count: count)
        var before = [Int](repeating: -1, count: count)
        // Every step costs less than a whole ring, so the rings can be used again.
        var rings = [[Int]](repeating: [], count: Self.costs.across + 1)
        let first = simd_clamp(
            SIMD2<Int32>((start / Self.step).rounded(.toNearestOrAwayFromZero)) &- low, .zero, size &- 1)
        let origin = index(first)
        cost[origin] = 0
        rings[0] = [origin]
        var best = (index: origin, away: simd_distance(place(first), end))
        var now = 0
        while rings.contains(where: { !$0.isEmpty }) {
            let ring = rings[now % rings.count]
            rings[now % rings.count] = []
            for index in ring where cost[index] == now {
                let cell = cell(index)
                let away = simd_distance(place(cell), end)
                if away < best.away { best = (index, away) }
                for x in Int32(-1)...1 {
                    for y in Int32(-1)...1 where x != 0 || y != 0 {
                        let next = cell &+ SIMD2(x, y)
                        guard next.x >= 0, next.y >= 0, next.x < size.x, next.y < size.y else { continue }
                        let there = self.index(next)
                        let sum = now + (x == 0 || y == 0 ? Self.costs.straight : Self.costs.across)
                        guard sum < cost[there], isWater(place(next), Self.depth.kept) else { continue }
                        cost[there] = sum
                        before[there] = index
                        rings[sum % rings.count].append(there)
                    }
                }
            }
            now += 1
        }
        guard best.index != origin else { return [] }
        var way: [SIMD2<Float>] = []
        var at = best.index
        while at != origin {
            way.append(place(cell(at)))
            at = before[at]
        }
        return pulledTight([start] + way.reversed())
    }

    /// Leaves out every corner that can be cut over deep water.
    private func pulledTight(_ way: [SIMD2<Float>]) -> [SIMD2<Float>] {
        var tight = [way[0]]
        var at = 0
        while at < way.count - 1 {
            var next = at + 1
            while next + 1 < way.count, isOpen(way[at], way[next + 1]) { next += 1 }
            tight.append(way[next])
            at = next
        }
        return tight
    }

    private func isOpen(_ from: SIMD2<Float>, _ to: SIMD2<Float>) -> Bool {
        let steps = max(1, Int(simd_distance(from, to) / 12))
        return (1...steps).allSatisfy {
            isWater(mix(from, to, t: Float($0) / Float(steps)), Self.depth.least)
        }
    }

    private func isWater(_ place: SIMD2<Float>, _ depth: Float) -> Bool {
        lake.height(place.x, place.y) < -depth
    }

    private func index(_ cell: SIMD2<Int32>) -> Int { Int(cell.y * size.x + cell.x) }
    private func cell(_ index: Int) -> SIMD2<Int32> {
        SIMD2(Int32(index) % size.x, Int32(index) / size.x)
    }
    private func place(_ cell: SIMD2<Int32>) -> SIMD2<Float> { SIMD2<Float>(cell &+ low) * Self.step }
}
