import EngineCore
import Foundation
import simd

/// The line where the mountains meet the sky, seen from one place on the lake.
struct Skyline {
    static let count = 720
    /// Tangent of the elevation angle for each half degree of compass bearing.
    let slopes: [Float]
    let centre: SIMD2<Float>

    init(_ lake: LakeSurvey, from centre: SIMD2<Float>) {
        self.centre = centre
        let edge = lake.basin.width * 0.5 - 20
        slopes = (0..<Self.count).map { index in
            let bearing = Float(index) / Float(Self.count) * 2 * .pi
            let way = SIMD2(sin(bearing), -cos(bearing))
            var highest: Float = 0
            var reach: Float = 60
            while reach < 16000 {
                let spot = centre + way * reach
                guard max(abs(spot.x), abs(spot.y)) < edge else { break }
                highest = max(highest, (lake.basin.height(spot.x, spot.y) - 1) / reach)
                reach += max(14, reach * 0.012)
            }
            return highest
        }
    }

    /// `bearing` in radians.
    func slope(_ bearing: Float) -> Float {
        let turn = bearing / (2 * .pi)
        let at = (turn - turn.rounded(.down)) * Float(Self.count)
        let index = Int(at) % Self.count
        return mix(slopes[index], slopes[(index + 1) % Self.count], t: at - at.rounded(.down))
    }
}
