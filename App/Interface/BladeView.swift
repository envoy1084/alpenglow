import EngineCore
import SwiftUI

/// The boat and the paddle seen from above, for the advanced controls: where both blades are, how the
/// blade in the water stands, how steep the shaft is and how hard the pull will be.
struct BladeView: View {
    let blade: Interface.Blade
    let stroke: String?
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(alignment: .bottom, spacing: 14 * scale) {
            VStack(alignment: .trailing, spacing: 2 * scale) {
                Text(stroke ?? "").font(Typeface.words(22 * scale, 620))
                Text(blade.steepness > 0.5 ? "High shaft" : "Low shaft")
                Text(facing)
            }
            .font(Typeface.words(18 * scale)).foregroundStyle(Palette.words.opacity(0.9))
            Canvas { draw(&$0, $1) }.frame(width: 128 * scale, height: 128 * scale)
        }
        .legible()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stroke ?? "Paddle")
    }

    private var facing: String {
        blade.pitch > 0.2 ? "Blade open" : blade.pitch < -0.2 ? "Blade closed" : "Blade square"
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        // The ring is the effort. 3.1 metres of boat and paddle fit inside it.
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let ring = size.width / 2 - 3 * scale
        let unit = (ring - 6 * scale) / 1.75
        func spot(_ place: SIMD2<Float>) -> CGPoint {
            CGPoint(x: middle.x + Double(place.x) * unit, y: middle.y - Double(place.y) * unit)
        }
        var full = Path()
        full.addArc(
            center: middle, radius: ring, startAngle: .degrees(-90), endAngle: .degrees(270), clockwise: false)
        context.stroke(full, with: .color(Palette.words.opacity(0.28)), lineWidth: 1.5 * scale)
        var effort = Path()
        effort.addArc(
            center: middle, radius: ring, startAngle: .degrees(-90),
            endAngle: .degrees(-90 + 360 * Double(max(0.001, blade.effort))), clockwise: false)
        context.stroke(
            effort, with: .color(Palette.warm), style: StrokeStyle(lineWidth: 3 * scale, lineCap: .round))
        var hull = Path()
        hull.move(to: spot([0, 1.55]))
        hull.addQuadCurve(to: spot([0, -1.55]), control: spot([0.5, 0]))
        hull.addQuadCurve(to: spot([0, 1.55]), control: spot([-0.5, 0]))
        context.stroke(hull, with: .color(Palette.words.opacity(0.7)), lineWidth: 1.2 * scale)
        var shaft = Path()
        shaft.move(to: spot(blade.left))
        shaft.addLine(to: spot(blade.right))
        context.stroke(shaft, with: .color(Palette.words), lineWidth: 1.6 * scale)
        for (end, isWet) in [(blade.left, blade.isLeftWet), (blade.right, blade.isRightWet)] {
            let place = spot(end)
            let radius = (isWet ? 5.5 : 3.5) * scale
            context.fill(
                Path(
                    ellipseIn: CGRect(
                        x: place.x - radius, y: place.y - radius, width: 2 * radius, height: 2 * radius)),
                with: .color(isWet ? Palette.warm : Palette.words))
        }
    }
}
