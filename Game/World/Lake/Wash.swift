import EngineCore
import Foundation
import simd

/// Waves a ship leaves behind. They stand still as seen from her, so her place and way give the whole pattern
/// (Kelvin 1887). Shaders/Water/Wash.h draws the same sum.
struct Wash {
    /// Her stem on the water, and the way she is heading.
    var stem = SIMD2<Float>.zero
    var ahead = SIMD2<Float>(0, -1)
    var speed: Float = 0
    /// Radians turned to starboard for each metre sailed.
    var bend: Float = 0

    static let reach: Float = 700

    /// Metres until the first high wave comes by. Below zero it has passed. Nil when she makes none.
    func gap(_ place: SIMD2<Float>) -> Float? {
        let away = place - stem
        let astern = -dot(away, ahead)
        guard speed > 1.5, astern < Self.reach else { return nil }
        let side = dot(away, SIMD2(-ahead.y, ahead.x)) - (astern > 0 ? bend * astern * astern / 2 : 0)
        // The edge of the wedge, 19.5 degrees off her track.
        return (abs(side) - 0.3536 * astern - 2) * 0.943
    }

    func add(to surface: inout Swell.Surface, _ x: Float, _ z: Float) {
        let away = SIMD2(x, z) - stem
        let astern = -dot(away, ahead)
        guard speed > 1.5, astern > 0, astern < Self.reach else { return }
        let right = SIMD2(-ahead.y, ahead.x)
        let side = dot(away, right) - bend * astern * astern / 2
        let out = abs(side)
        guard out < astern * 0.6 + 14 else { return }
        let strength = (speed / 5.6) * (speed / 5.6) * (1 - astern / Self.reach)
        let number = 9.81 / (speed * speed)
        // The high waves run along the edge of the wedge, 19.5 degrees off her track.
        let gap = (out - 0.3536 * astern - 2) / (3 + 0.05 * astern)
        let edge = 0.17 * strength * exp(-gap * gap) * min(1, astern / 12) * pow(1 + astern / 25, -1 / 3)
        add(
            to: &surface, amplitude: edge, number: 1.5 * number,
            way: ahead * 0.8165 + right * (side < 0 ? -0.5774 : 0.5774),
            phase: 1.5 * number * (0.5774 * out - 0.8165 * astern))
        let inside = min(1, max(0, (0.3536 * astern + 4 - out) / 8))
        add(
            to: &surface, amplitude: 0.05 * strength * inside * pow(1 + astern / 30, -0.5), number: number,
            way: ahead,
            phase: -number * astern)
    }

    private func add(
        to surface: inout Swell.Surface, amplitude: Float, number: Float, way: SIMD2<Float>, phase: Float
    ) {
        let c = amplitude * cos(phase)
        let s = amplitude * sin(phase)
        let pulse = number * speed * dot(way, ahead)
        surface.height += c
        surface.slope -= way * number * s
        surface.flow += V3(way.x * c, s, way.y * c) * pulse
    }
}
