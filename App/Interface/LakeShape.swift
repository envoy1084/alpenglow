import EngineCore
import SwiftUI
import simd

/// The shore of the lake as short lines, for a map.
struct LakeShape {
    /// Pairs of ends in metres east and south of the world's middle.
    let shore: [SIMD2<Float>]
    let low: SIMD2<Float>
    let high: SIMD2<Float>

    /// Marching squares over the surveyed heights. Takes some milliseconds.
    init(_ lake: LakeSurvey) {
        let cell: Float = 45
        let west = SIMD2<Float>(-7600, -5200)
        let count = SIMD2(Int(14400 / cell), Int(9600 / cell))
        var heights: [[Float]] = []
        for row in 0...count.y {
            heights.append(
                (0...count.x).map { lake.height(west.x + Float($0) * cell, west.y + Float(row) * cell) - 0.05 })
        }
        var lines: [SIMD2<Float>] = []
        for row in 0..<count.y {
            for column in 0..<count.x {
                let corners: [(at: SIMD2<Float>, height: Float)] = [(0, 0), (1, 0), (1, 1), (0, 1)].map { x, y in
                    (west + SIMD2(Float(column + x), Float(row + y)) * cell, heights[row + y][column + x])
                }
                var cuts: [SIMD2<Float>] = []
                for side in 0..<4 {
                    let (a, b) = (corners[side], corners[(side + 1) % 4])
                    if (a.height < 0) != (b.height < 0) {
                        cuts.append(a.at + (b.at - a.at) * (a.height / (a.height - b.height)))
                    }
                }
                if cuts.count >= 2 { lines += cuts.prefix(cuts.count / 2 * 2) }
            }
        }
        shore = lines
        low = lines.reduce(SIMD2(repeating: .infinity), pointwiseMin)
        high = lines.reduce(SIMD2(repeating: -.infinity), pointwiseMax)
    }
}
