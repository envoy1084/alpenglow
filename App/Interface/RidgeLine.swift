import SwiftUI

/// The mountains of the picture as a line, or the part of it between two shares of the width.
struct RidgeLine: Shape {
    /// Shares of the width and height, from left to right.
    let points: [SIMD2<Float>]
    var from = 0.0
    var to = 1.0

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(from, to) }
        set { (from, to) = (newValue.first, newValue.second) }
    }

    func path(in space: CGRect) -> Path {
        var path = Path()
        for point in points where (from...max(from, to)).contains(Double(point.x)) {
            let place = CGPoint(x: space.width * Double(point.x), y: space.height * Double(point.y))
            if path.isEmpty { path.move(to: place) } else { path.addLine(to: place) }
        }
        return path
    }

    /// Height of the line at a share of the width.
    static func height(_ points: [SIMD2<Float>], at x: Double) -> Double? {
        guard let after = points.firstIndex(where: { Double($0.x) >= x }), after > 0 else { return nil }
        let (a, b) = (points[after - 1], points[after])
        let share = b.x > a.x ? (Float(x) - a.x) / (b.x - a.x) : 0
        return Double(a.y + (b.y - a.y) * share)
    }
}
