import SwiftUI

/// A line that ends on something in the picture and carries its name, as on the boards at a mountain lookout.
struct Callout: View {
    let name: String
    /// Points of the window.
    let spot: CGPoint
    /// Length of the line above it.
    let rise: Double
    var lit = false
    /// Radians that the names rise.
    static let slant = 38 * Double.pi / 180
    @Environment(\.textScale) private var scale

    var body: some View {
        let colour = lit ? Palette.glow : Palette.snow
        let top = CGPoint(x: spot.x, y: spot.y - rise)
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: top)
                path.addLine(to: spot)
            }
            .stroke(colour.opacity(lit ? 1 : 0.8), lineWidth: (lit ? 2 : 1.2) * scale)
            Circle().fill(colour).frame(width: (lit ? 8 : 5) * scale, height: (lit ? 8 : 5) * scale)
                .position(spot)
            Text(name).font(Typeface.plain((lit ? 23 : 19) * scale, lit ? .medium : .regular)).fixedSize()
                .foregroundStyle(colour)
                .frame(width: 0, height: 0, alignment: .bottomLeading)
                .rotationEffect(.radians(-Self.slant), anchor: .bottomLeading)
                .position(x: top.x + 3 * scale, y: top.y - 4 * scale)
        }
        .shadow(color: Palette.ink.opacity(0.75), radius: 1.5).shadow(color: Palette.ink.opacity(0.5), radius: 9)
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
    }
}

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
