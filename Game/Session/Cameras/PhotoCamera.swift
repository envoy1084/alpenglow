import EngineCore
import Foundation
import simd

/// A camera the player carries around the stopped scene.
struct PhotoCamera {
    static let angles: ClosedRange<Float> = 8...90
    /// How far it may leave the boat, in metres.
    private static let leash: Float = 70

    private(set) var place = V3(0, 1, 0)
    private(set) var yaw: Float = 0
    private(set) var pitch: Float = 0
    /// Tilt of the horizon in radians.
    var roll: Float = 0
    var fov: Float = 40

    /// Picks up the view that was on screen.
    mutating func take(over eye: Eye) {
        place = eye.position
        yaw = atan2(eye.forward.x, -eye.forward.z)
        pitch = asin(min(1, max(-1, eye.forward.y)))
        roll = 0
        fov = min(Self.angles.upperBound, max(Self.angles.lowerBound, eye.fov))
    }

    mutating func turn(_ change: SIMD2<Float>) {
        // A long lens turns more slowly, so framing stays easy.
        let share = min(1, fov / 50)
        yaw += change.x * share
        pitch = min(1.5, max(-1.5, pitch + change.y * share))
    }

    /// `step` is in metres: right, up and ahead.
    mutating func move(_ step: V3, _ subject: CameraSubject) {
        let ahead = CameraSubject.direction(yaw, pitch)
        let right = CameraSubject.direction(yaw + .pi / 2, 0)
        var spot = place + right * step.x + V3(0, step.y, 0) + ahead * step.z
        let away = spot - subject.kayak.position
        if length(away) > Self.leash { spot = subject.kayak.position + normalize(away) * Self.leash }
        spot.y = max(spot.y, subject.floor(spot.x, spot.z, water: 0.08, ground: 0.2))
        place = spot
    }

    func eye(_ subject: CameraSubject) -> Eye {
        let forward = CameraSubject.direction(yaw, pitch)
        let right = CameraSubject.direction(yaw + .pi / 2, 0)
        let up = cross(right, forward)
        var spot = place
        spot.y = max(spot.y, subject.floor(spot.x, spot.z, water: 0.08, ground: 0.2))
        return Eye(position: spot, forward: forward, up: up * cos(roll) + right * sin(roll), fov: fov)
    }
}
