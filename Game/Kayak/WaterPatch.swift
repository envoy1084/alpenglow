import EngineCore
import simd

/// The water around the hull, sampled once per step on a small grid and read back smoothly.
struct WaterPatch {
    private static let rows = 7
    private static let spacing: Float = 0.72
    private static let width: Float = 0.44
    /// The keel feels the pressure at its own depth, which leaves out ripples much shorter than the boat is deep.
    private static let draft: Float = 0.11
    private var heights: [Float] = []
    private var flows: [V3] = []
    private var slopes: [SIMD2<Float>] = []
    private let axis: V3
    private let side: V3

    init(_ swell: Swell, around kayak: Kayak) {
        let ahead = kayak.forward
        axis = normalize(V3(ahead.x, 0, ahead.z) + V3(0, 0, 1e-5))
        side = V3(-axis.z, 0, axis.x)
        for i in 0..<Self.rows {
            for j in 0..<2 {
                let p =
                    kayak.position + axis * (Float(i) - 3) * Self.spacing + side * (Float(j) - 0.5) * Self.width
                let surface = swell.surface(p.x, p.z, below: Self.draft)
                heights.append(surface.height)
                flows.append(surface.flow)
                slopes.append(surface.slope)
            }
        }
    }

    private func spot(_ offset: V3) -> (Int, Float, Float) {
        let u = min(5.999, max(0, dot(offset, axis) / Self.spacing + 3))
        return (Int(u), u - Float(Int(u)), min(1.8, max(-0.8, dot(offset, side) / Self.width + 0.5)))
    }

    /// `offset` is from the kayak's origin in world axes.
    func height(_ offset: V3) -> Float {
        let (i, s, t) = spot(offset)
        let near = heights[i * 2] * (1 - s) + heights[i * 2 + 2] * s
        let far = heights[i * 2 + 1] * (1 - s) + heights[i * 2 + 3] * s
        return near + (far - near) * t
    }

    func flow(_ offset: V3) -> V3 {
        let (i, s, _) = spot(offset)
        return ((flows[i * 2] + flows[i * 2 + 1]) * (1 - s) + (flows[i * 2 + 2] + flows[i * 2 + 3]) * s) * 0.5
    }

    /// Water on a slope speeds up downhill.
    func acceleration(_ offset: V3) -> V3 {
        let (i, s, _) = spot(offset)
        let slope =
            ((slopes[i * 2] + slopes[i * 2 + 1]) * (1 - s) + (slopes[i * 2 + 2] + slopes[i * 2 + 3]) * s) * 0.5
        return V3(slope.x, 0, slope.y) * -HullShape.gravity
    }
}
