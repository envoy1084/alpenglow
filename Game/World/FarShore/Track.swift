import EngineCore
import Foundation
import simd

/// A surveyed line on the ground that things travel along. See Art/FarShore/bake.py.
struct Track: Decodable {
    private let points: [V3]
    /// Metres from the start to each station.
    let stops: [Float]
    /// Every step along the line is this long over the ground.
    private static let step: Float = 10

    private enum Key: CodingKey { case points, stops }

    init(from decoder: Decoder) throws {
        let source = try decoder.container(keyedBy: Key.self)
        points = try source.decode([[Float]].self, forKey: .points).map { V3($0[0], $0[1], $0[2]) }
        stops = try source.decode([Float].self, forKey: .stops)
    }

    var length: Float { Float(points.count - 1) * Self.step }

    func place(_ distance: Float) -> V3 {
        let at = min(max(0, distance / Self.step), Float(points.count) - 1.001)
        let index = Int(at)
        return simd_mix(points[index], points[index + 1], V3(repeating: at - Float(index)))
    }

    /// Stands a vehicle on the line with its nose ahead: +X right, +Y up, -Z forward.
    func pose(_ distance: Float, length: Float, backwards: Bool = false, aside: Float = 0) -> Matrix {
        let front = place(distance + length * 0.36)
        let back = place(distance - length * 0.36)
        let ahead = normalize(front - back) * (backwards ? -1 : 1)
        let right = normalize(cross(ahead, V3(0, 1, 0)))
        let middle = (front + back) / 2 + right * aside
        return Matrix(V4(right, 0), V4(cross(right, ahead), 0), V4(-ahead, 0), V4(middle, 1))
    }
}

/// How far a train has come after some seconds of a trip that calls at every station.
struct Haul {
    private let stops: [Float]
    private let speed, pull, wait: Float

    init(stops: [Float], speed: Float, pull: Float, wait: Float) {
        (self.stops, self.speed, self.pull, self.wait) = (stops, speed, pull, wait)
    }

    private func seconds(_ span: Float) -> Float { span / speed + speed / pull }

    var duration: Float { zip(stops, stops.dropFirst()).reduce(0) { $0 + seconds($1.1 - $1.0) + wait } }

    func distance(after time: Float) -> Float {
        var left = time
        for (from, to) in zip(stops, stops.dropFirst()) {
            let run = seconds(to - from)
            if left < run {
                let ramp = speed / pull
                let gone: Float
                if left < ramp {
                    gone = pull * left * left / 2
                } else if left > run - ramp {
                    gone = to - from - pull * (run - left) * (run - left) / 2
                } else {
                    gone = speed * (left - ramp / 2)
                }
                return from + gone
            }
            left -= run + wait
            if left < 0 { return to }
        }
        return stops.last ?? 0
    }
}
