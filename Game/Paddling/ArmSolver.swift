import EngineCore
import Foundation
import simd

/// Finds where the elbow goes when the hand is held in place. The shoulder and the wrist leave it one circle to
/// move on. Of that circle it takes the place that strains the joints least, as an arm does.
struct ArmSolver {
    let side: Side
    let upper: Float
    let lower: Float

    /// One arm as it could be.
    struct Answer {
        var elbow: V3
        var wrist: V3
        /// How uneasy the joints are. About 1 is the edge of comfort.
        var strain: Float
    }

    /// What the arm hangs from and holds.
    struct Task {
        var shoulder: V3
        var wrist: V3
        /// Along the shaft, where the thumb closes on it.
        var thumb: V3
        var chest: simd_quatf
        /// On the trunk's long axis at the ribs.
        var ribs: V3
    }

    /// Joint ranges a relaxed arm keeps to, in radians, and how sharply it resists beyond them.
    private struct Range {
        let low: Float
        let high: Float
        let give: Float

        init(_ low: Float, _ high: Float, give: Float) {
            (self.low, self.high, self.give) = (low * .pi / 180, high * .pi / 180, give * .pi / 180)
        }

        func strain(_ x: Float) -> Float {
            let past = max(0, x - high, low - x) / give
            return past * past
        }
    }

    private static let lift = Range(0, 105, give: 18)
    private static let behind = Range(-180, 22, give: 12)
    private static let spin = Range(-55, 60, give: 14)
    private static let twist = Range(-30, 84, give: 9)
    private static let tilt = Range(-22, 32, give: 11)
    /// Half width and half depth of the ribs with a vest on, and the elbow's own thickness.
    private static let trunk = SIMD2<Float>(0.215, 0.175)

    private static let steps = 24

    /// The elbow turned by `angle` about the line from shoulder to wrist, from the direction `from`.
    func place(_ task: Task, from: V3, _ angle: Float) -> Answer {
        let line = task.wrist - task.shoulder
        let far = min(length(line), (upper + lower) * 0.9995)
        let way = normalize(line)
        let start = square(from, to: way)
        let bend = start * cos(angle) + cross(way, start) * sin(angle)
        let along = (upper * upper - lower * lower + far * far) / (2 * far)
        let out = max(0, upper * upper - along * along).squareRoot()
        let elbow = task.shoulder + way * along + bend * out
        return Answer(elbow: elbow, wrist: task.wrist, strain: strain(task, elbow))
    }

    private func strain(_ task: Task, _ elbow: V3) -> Float {
        let up = elbow - task.shoulder
        let angles = ArmAngles(
            side, chest: task.chest, upper: up, lower: task.wrist - elbow, thumb: task.thumb)
        // An arm that is nearly straight has no spin to speak of, and one held high counts from another zero.
        let bent = min(1, angles.bend / 0.5) * min(1, max(0, 2.6 - angles.lift))
        var sum = Self.lift.strain(angles.lift) + Self.behind.strain(angles.behind)
        sum += Self.spin.strain(angles.spin) * bent
        sum += Self.twist.strain(angles.twist) * min(1, angles.bend / 0.35) + Self.tilt.strain(angles.tilt)
        let inside = task.chest.inverse.act(elbow - task.ribs)
        let depth = 1 - length(SIMD2(inside.x, inside.z) / Self.trunk)
        if depth > 0, abs(inside.y) < 0.40 { sum += 160 * depth * depth }
        // Weight pulls the elbow down while the hands are low. A hand at the chin or above carries its elbow up with it:
        // paddlers on film have the elbow over the shoulder for more than a third of each stroke.
        let raised = task.wrist.y - task.shoulder.y
        let hang = mix(Float(-0.16), 0.02, t: ease(min(1, max(0, (raised + 0.10) / 0.18))))
        let off = (elbow.y - (task.shoulder.y + task.wrist.y) / 2 - hang) / 0.11
        return sum + 0.8 * off * off
    }

    /// The easiest elbow, as an angle from `from`. The arm prefers to stay where it is over a gain it would not feel.
    func best(_ task: Task, from: V3) -> (angle: Float, strain: Float) {
        let size = 2 * Float.pi / Float(Self.steps)
        func cost(_ angle: Float) -> Float { place(task, from: from, angle).strain + 0.35 * (1 - cos(angle)) }
        var chosen: Float = 0
        var least = Float.infinity
        for i in 0..<Self.steps {
            let angle = (Float(i) - Float(Self.steps / 2)) * size
            let here = cost(angle)
            if here < least { (chosen, least) = (angle, here) }
        }
        return refined(cost, chosen, least, step: size / 2)
    }

    /// The same, looking only near `from`.
    func near(_ task: Task, from: V3) -> (angle: Float, strain: Float) {
        func cost(_ angle: Float) -> Float { place(task, from: from, angle).strain }
        return refined(cost, 0, cost(0), step: 0.24)
    }

    private func refined(
        _ cost: (Float) -> Float, _ start: Float, _ value: Float, step: Float
    ) -> (angle: Float, strain: Float) {
        var (at, least, step) = (start, value, step)
        for _ in 0..<4 {
            for next in [at - step, at + step] {
                let here = cost(next)
                if here < least { (at, least) = (next, here) }
            }
            step *= 0.5
        }
        return (at, least)
    }
}

/// `v` without its part along `axis`, unit length.
func square(_ v: V3, to axis: V3) -> V3 {
    let flat = v - axis * dot(v, axis)
    return length_squared(flat) > 1e-8 ? normalize(flat) : normalize(cross(axis, [0.3, 0.1, 0.95]))
}
