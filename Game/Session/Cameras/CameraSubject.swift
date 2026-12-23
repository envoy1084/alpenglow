import EngineCore
import Foundation
import simd

/// What the cameras look at, and what they must stay clear of.
struct CameraSubject {
    let kayak: Kayak
    let swell: Swell
    let lake: LakeSurvey
    let around: Surroundings
    let steamer: Steamer
    /// Metres per second, blowing this way.
    let wind: SIMD2<Float>
    let time: Float
    /// Midway between the paddler's eyes, in kayak axes. Without a body it is where a seated person's are.
    var eyes = V3(0, 0.79, -0.02)

    /// Compass course of the boat in radians.
    var course: Float { atan2(kayak.forward.x, -kayak.forward.z) }

    static func direction(_ yaw: Float, _ pitch: Float) -> V3 {
        [sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)]
    }

    /// Lowest height a lens may have here.
    func floor(_ x: Float, _ z: Float, water: Float = 0.25, ground: Float = 0.6) -> Float {
        max(swell.surface(x, z).height + water, lake.height(x, z) + ground)
    }
}
