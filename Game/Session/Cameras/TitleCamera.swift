import EngineCore
import Foundation
import simd

/// Slow moves over the lake behind the title. Each shot rises from black and sinks back into it.
struct TitleCamera {
    private struct Move {
        let from, to: V3
        /// Compass degrees and degrees above the horizon at the start and the end.
        let yaw, pitch: SIMD2<Float>
        let fov: Float
    }

    private static let seconds: Float = 34
    private static let fade: Float = 1.6
    private static let moves = [
        Move(from: [-66, 1.05, 41], to: [-59, 1.35, 33.5], yaw: [48, 40], pitch: [3.5, 5], fov: 40),
        Move(from: [-135, 24, 74], to: [-105, 30, 58], yaw: [66, 52], pitch: [-6, -3], fov: 44),
        Move(from: [-52, 0.55, 22], to: [-50, 0.75, 26], yaw: [268, 256], pitch: [2, 4], fov: 36),
    ]

    private var index = 0
    private var age: Float = 0

    var light: Float {
        let edge = min(age, Self.seconds - age) / Self.fade
        return ease(min(1, max(0, edge)))
    }

    mutating func update(_ dt: Float, _ subject: CameraSubject, still: Bool, cut: inout Int) -> Eye {
        // Without motion the first frame of the first move stays.
        if still { age = Self.seconds / 2 } else { age += dt }
        if age >= Self.seconds {
            age = 0
            index = (index + 1) % Self.moves.count
            cut += 1
        }
        let move = Self.moves[index]
        let share = age / Self.seconds
        var spot = move.from + (move.to - move.from) * share
        spot.y = max(spot.y, subject.floor(spot.x, spot.z))
        let yaw = mix(move.yaw.x, move.yaw.y, t: share) * .pi / 180
        let pitch = mix(move.pitch.x, move.pitch.y, t: share) * .pi / 180
        return Eye(position: spot, forward: CameraSubject.direction(yaw, pitch), fov: move.fov)
    }
}
