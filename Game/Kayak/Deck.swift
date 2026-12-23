import EngineCore
import Foundation
import simd

/// What the paddle must stay clear of: deck, coaming and the bags under the bungees, in kayak axes.
struct Deck {
    /// Tops in metres at every 0.2 m from the bow (-2) to the stern (2), and every 0.08 m out from the middle.
    /// Measured from the models of the kayak and its gear. A fall to `edge` is where the gunwale ends.
    private static let edge: Float = -0.15
    private static let tops: [[Float]] = [
        [0.32, 0.32, edge, edge, edge, edge], [0.31, 0.35, 0.20, edge, edge, edge],
        [0.34, 0.35, 0.28, edge, edge, edge], [0.32, 0.34, 0.27, 0.12, edge, edge],
        [0.26, 0.27, 0.27, 0.17, edge, edge], [0.39, 0.39, 0.38, 0.21, edge, edge],
        [0.43, 0.43, 0.42, 0.27, 0.12, edge], [0.43, 0.43, 0.42, 0.27, 0.16, edge],
        [0.34, 0.34, 0.32, 0.26, 0.18, edge], [0.32, 0.32, 0.31, 0.30, 0.29, edge],
        [0.30, 0.30, 0.30, 0.29, 0.29, edge], [0.28, 0.28, 0.28, 0.28, 0.28, edge],
        [0.26, 0.25, 0.22, 0.22, 0.13, edge], [0.34, 0.34, 0.35, 0.34, 0.12, edge],
        [0.35, 0.36, 0.35, 0.31, 0.11, edge], [0.33, 0.34, 0.34, 0.29, edge, edge],
        [0.28, 0.28, 0.17, 0.14, edge, edge], [0.22, 0.21, 0.15, 0.11, edge, edge],
        [0.22, 0.22, 0.15, edge, edge, edge], [0.22, 0.21, edge, edge, edge, edge],
        [0.22, 0.22, edge, edge, edge, edge],
    ]
    private static let shaft: Float = 0.015
    /// Knuckles and thumb round the shaft.
    private static let hand: Float = 0.045
    /// Where the shaft becomes the blade.
    private static let neck: Float = 0.66

    static func top(_ x: Float, _ z: Float) -> Float {
        let across = abs(x) / 0.08
        let along = (z + 2) / 0.2
        guard across < 5, along >= 0, along < 20 else { return edge }
        let i = Int(along)
        let j = Int(across)
        func row(_ r: [Float]) -> Float { mix(r[j], r[j + 1], t: across - Float(j)) }
        return mix(row(tops[i]), row(tops[i + 1]), t: along - Float(i))
    }

    /// Metres between the shaft or the hands on it and what lies below. Negative is inside.
    static func clearance(_ pose: PaddlePose) -> Float { gaps(pose).min() ?? 0 }

    /// The pose lifted just enough to pass over, blended in from `margin` metres above.
    static func over(_ pose: PaddlePose, margin: Float = 0.02) -> PaddlePose {
        let nearest = -margin * log(gaps(pose).reduce(0) { $0 + exp(-$1 / margin) })
        let rise = margin * log(1 + exp(-nearest / margin))
        return pose.moved([0, rise, 0])
    }

    private static func gaps(_ pose: PaddlePose) -> [Float] {
        stride(from: -neck, through: neck, by: 0.06).map { s -> Float in
            let p = pose.centre + pose.axis * s
            return p.y - top(p.x, p.z) - shaft
        }
            + Side.allCases.map { side -> Float in
                let p = pose.grip(side)
                return p.y - top(p.x, p.z) - hand
            }
    }
}
