import simd

/// The three families of paddles. Each has its own model and its own way in the water.
enum PaddleKind: String, Codable, CaseIterable {
    case touring, wing, greenland

    /// Metres from tip to tip of the paddle the strokes were tuned with.
    static let usualLength: Float = 2.2
    static let lengths: ClosedRange<Float> = 2.0...2.4

    var title: String {
        switch self {
        case .touring: "Touring blade"
        case .wing: "Wing blade"
        case .greenland: "Greenland paddle"
        }
    }

    var note: String {
        switch self {
        case .touring: "Glass fibre, 46 cm. Good at everything"
        case .wing: "Carbon, scooped like a spoon. More drive forward, weak in reverse and in a brace"
        case .greenland:
            "Carved from one piece of cedar, long and narrow. Soft at the catch, strong when it slices"
        }
    }

    var blade: BladeShape {
        switch self {
        case .touring: .touring
        case .wing: .wing
        case .greenland: .greenland
        }
    }
}

/// What the water feels of a blade.
struct BladeShape: Equatable {
    /// Square metres.
    var area: Float
    /// Kilograms of water that a square blade takes along.
    var carriedMass: Float
    /// Metres along the shaft and across it.
    var span: Float
    var width: Float
    /// Every ten degrees from edge on to square on.
    var lift: [Float]
    var drag: [Float]
    /// Share of the force that is left when the back of the blade does the work.
    var back: Float = 1
    /// Metres from the middle of the shaft to the middle of the blade, at the usual length.
    var reach: Float = 0.89

    func coefficients(sine: Float) -> (lift: Float, drag: Float) {
        let t = asin(min(1, max(0, sine))) * 180 / .pi / 10
        let i = min(8, Int(t))
        let s = t - Float(i)
        return (lift[i] + (lift[i + 1] - lift[i]) * s, drag[i] + (drag[i + 1] - drag[i]) * s)
    }

    /// European blade below 70 degrees, wind tunnel, Hémon 2018, figure 10 (https://arxiv.org/abs/2312.08035).
    /// Area and carried mass from its tables 1 and 2.
    static let touring = BladeShape(
        area: 0.0597, carriedMass: 8.49, span: 0.46, width: 0.17,
        lift: [0, 0.55, 0.76, 0.83, 0.86, 0.84, 0.70, 0.50, 0.26, 0],
        drag: [0.06, 0.09, 0.28, 0.50, 0.73, 1.00, 1.26, 1.50, 1.67, 1.70])

    /// Scooped, so it lifts like a cambered foil and holds more water square on. Its back spills.
    static let wing = BladeShape(
        area: 0.0640, carriedMass: 8.9, span: 0.48, width: 0.165,
        lift: [0.10, 0.80, 1.10, 1.20, 1.18, 1.08, 0.90, 0.64, 0.33, 0],
        drag: [0.07, 0.11, 0.30, 0.53, 0.78, 1.08, 1.38, 1.65, 1.86, 1.92], back: 0.5)

    /// Eight times longer than wide: lift grows faster with the angle, and it takes along far less water.
    /// Aleutian blade of the same study for the drag, slender wing theory for the lift below stall.
    static let greenland = BladeShape(
        area: 0.0600, carriedMass: 3.4, span: 0.70, width: 0.086,
        lift: [0, 0.72, 0.98, 0.96, 0.92, 0.86, 0.70, 0.49, 0.25, 0],
        drag: [0.04, 0.07, 0.24, 0.45, 0.68, 0.95, 1.19, 1.40, 1.55, 1.58], reach: 0.75)
}
