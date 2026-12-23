import EngineCore
import SwiftUI

/// The mountains around the boat as one line, over `span` radians of compass bearing.
struct Ridge: Shape {
    let skyline: Skyline
    var centre: Float
    let span: Float
    /// Slope that reaches the top of the frame.
    let rise: Float

    func path(in space: CGRect) -> Path {
        var path = Path()
        let steps = max(24, Int(space.width / 2.5))
        for index in 0...steps {
            let share = Float(index) / Float(steps)
            let slope = skyline.slope(centre + (share - 0.5) * span)
            let point = CGPoint(
                x: space.minX + space.width * Double(share),
                y: space.maxY - space.height * Double(min(1, slope / rise)))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
