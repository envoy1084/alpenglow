import EngineCore
import Foundation
import simd

/// The line where the mountains meet the sky, seen from one place on the lake.
struct Skyline {
    static let count = 1440
    /// Tangent of the elevation angle for each quarter of a degree of compass bearing.
    let slopes: [Float]
    let centre: SIMD2<Float>

    /// `eye` is the height it is seen from, in metres above the lake.
    init(_ lake: LakeSurvey, from centre: SIMD2<Float>, eye: Float = 1) {
        self.centre = centre
        let edge = lake.basin.width * 0.5 - 20
        slopes = (0..<Self.count).map { index in
            let bearing = Float(index) / Float(Self.count) * 2 * .pi
            let way = SIMD2(sin(bearing), -cos(bearing))
            return Self.slope(lake, from: centre, way, edge, eye)
        }
    }

    /// The same for one bearing in radians.
    static func slope(_ lake: LakeSurvey, from place: SIMD2<Float>, bearing: Float, eye: Float) -> Float {
        slope(lake, from: place, SIMD2(sin(bearing), -cos(bearing)), lake.basin.width * 0.5 - 20, eye)
    }

    private static func slope(
        _ lake: LakeSurvey, from place: SIMD2<Float>, _ way: SIMD2<Float>, _ edge: Float, _ eye: Float
    ) -> Float {
        var highest: Float = 0
        var reach: Float = 60
        while reach < 16000 {
            let spot = place + way * reach
            guard max(abs(spot.x), abs(spot.y)) < edge else { break }
            highest = max(highest, (lake.basin.height(spot.x, spot.y) - eye) / reach)
            reach += max(14, reach * 0.012)
        }
        return highest
    }

    /// `bearing` in radians.
    func slope(_ bearing: Float) -> Float {
        let turn = bearing / (2 * .pi)
        let at = (turn - turn.rounded(.down)) * Float(Self.count)
        let index = Int(at) % Self.count
        return mix(slopes[index], slopes[(index + 1) % Self.count], t: at - at.rounded(.down))
    }
}
