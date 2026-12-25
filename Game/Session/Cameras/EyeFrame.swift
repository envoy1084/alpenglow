import EngineCore
import Foundation
import simd

/// Where things in the world appear on a flat picture, so that the interface can point at them.
struct EyeFrame: Equatable {
    let position: V3
    private let ahead: V3
    private let right: V3
    private let up: V3
    /// Tangents of half the angle of view.
    private let half: SIMD2<Float>
    /// How far the lens slides the picture, right and up, as shares of its half width and height.
    private let slide: SIMD2<Float>

    init(_ eye: Eye, aspect: Float) {
        position = eye.position
        ahead = normalize(eye.forward)
        right = normalize(cross(ahead, eye.up))
        up = cross(right, ahead)
        let tall = tan(eye.fov * .pi / 360)
        half = SIMD2(tall * aspect, tall)
        slide = SIMD2(-2 * eye.shift.x / aspect, -2 * eye.shift.y)
    }

    /// Shares of the width and height from the top left. Nil behind the eye.
    func spot(towards way: V3) -> SIMD2<Float>? {
        let depth = dot(way, ahead)
        guard depth > 1e-3 * length(way) else { return nil }
        let flat = SIMD2(dot(way, right), dot(way, up)) / (depth * half) + slide
        return SIMD2(0.5 + flat.x / 2, 0.5 - flat.y / 2)
    }

    func spot(_ place: V3) -> SIMD2<Float>? { spot(towards: place - position) }

    /// Compass bearing in the middle of the picture.
    var bearing: Float { atan2(ahead.x, -ahead.z) }

    /// The mountains as they stand in the picture, from its left edge to its right.
    func ridge(_ skyline: Skyline) -> [SIMD2<Float>] {
        let reach = min(1.3, atan(half.x) * 1.35)
        let steps = 260
        return (0...steps).compactMap { index in
            let bearing = bearing + (Float(index) / Float(steps) * 2 - 1) * reach
            return spot(towards: V3(sin(bearing), skyline.slope(bearing), -cos(bearing)))
        }
    }
}
