import EngineCore
import Foundation
import simd

/// Holds a camera at a distance from the boat and swings round whatever comes between them, before it does.
struct Boom {
    /// Ways to give way: turns to the side and up in radians. The first is where the view wants to be.
    private static let ways: [SIMD2<Float>] = [
        [0, 0], [0.3, 0], [-0.3, 0], [0.65, 0], [-0.65, 0], [1.1, -0.05], [-1.1, -0.05], [0, -0.28], [0.4, -0.28],
        [-0.4, -0.28], [0, -0.6], [0.8, -0.45], [-0.8, -0.45], [1.7, -0.15], [-1.7, -0.15], [2.6, -0.1],
    ]
    /// Looked at each frame. The others keep what was last seen.
    private static let fresh = 3
    private static let radius: Float = 0.75

    private var open = [Float](repeating: 1, count: Boom.ways.count)
    private var next = 0
    private var chosen = 0
    /// Turn, rise and share of the full length.
    private var arm: Glide<V3>?
    private var footing = Footing()

    /// `yaw` and `pitch` are where the camera looks when nothing is in the way.
    mutating func swing(
        _ dt: Float, _ subject: CameraSubject, about pivot: V3, yaw: Float, pitch: Float, length: Float,
        water: Float = 0.3
    ) -> V3 {
        let velocity = subject.kayak.attitude.act(subject.kayak.velocity)
        let ahead = pivot + V3(velocity.x, 0, velocity.z) * 0.7
        for _ in 0..<(arm == nil ? Self.ways.count : Self.fresh) {
            let way = Self.ways[next]
            let back = -CameraSubject.direction(yaw + way.x, Self.held(pitch + way.y))
            open[next] = Self.share(subject, ahead, back, length)
            next = (next + 1) % Self.ways.count
        }
        choose()
        let share = open[chosen]
        let goal = V3(Self.ways[chosen].x, Self.ways[chosen].y, share > 0.96 ? 1 : max(0.3, share))
        var arm = self.arm ?? Glide(goal)
        arm.pull(to: goal, speed: V3(1.9, 1.9, goal.z < arm.value.z ? 4.5 : 1.1), dt)
        self.arm = arm
        let back = -CameraSubject.direction(yaw + arm.value.x, Self.held(pitch + arm.value.y))
        return footing.move(dt, to: pivot + back * (length * arm.value.z), subject, water: water)
    }

    /// Never quite overhead, where a view would spin.
    private static func held(_ pitch: Float) -> Float { min(0.35, max(-1.35, pitch)) }

    private static func share(_ subject: CameraSubject, _ from: V3, _ way: V3, _ length: Float) -> Float {
        // Under a branch or beside a jetty the boat itself has little room.
        let room = min(radius, max(0.12, subject.around.clearance(from) * 0.7))
        return subject.around.reach(from, way, limit: length + 0.4, radius: room) / (length + 0.4)
    }

    private mutating func choose() {
        func cost(_ index: Int) -> Float {
            let way = Self.ways[index]
            let change = way - Self.ways[chosen]
            return abs(way.x) * 0.45 + abs(way.y) * 0.6 + (1 - open[index]) * 2.6
                + (abs(change.x) + abs(change.y)) * 0.12
        }
        chosen = Self.ways.indices.min { cost($0) < cost($1) } ?? 0
    }
}
