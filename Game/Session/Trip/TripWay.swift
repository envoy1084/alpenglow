import EngineCore
import simd

/// The line along the shore from one chapter to the next, measured in metres from its beginning.
struct TripWay {
    private let points: [SIMD2<Float>]
    private let marks: [Float]

    var total: Float { marks.last ?? 0 }

    init(_ points: [SIMD2<Float>]) {
        self.points = points
        var marks: [Float] = [0]
        for (from, to) in zip(points, points.dropFirst()) {
            marks.append((marks.last ?? 0) + simd_distance(from, to))
        }
        self.marks = marks
    }

    /// Metres along the line, and metres beside it.
    func locate(_ place: SIMD2<Float>) -> (along: Float, off: Float) {
        var best = (along: Float(0), off: simd_distance(place, points[0]))
        for index in 1..<max(1, points.count) {
            let leg = points[index] - points[index - 1]
            let share = min(1, max(0, dot(place - points[index - 1], leg) / max(1, length_squared(leg))))
            let off = simd_distance(place, points[index - 1] + leg * share)
            if off < best.off { best = (marks[index - 1] + share * length(leg), off) }
        }
        return best
    }

    func point(_ along: Float) -> SIMD2<Float> {
        guard let index = marks.firstIndex(where: { $0 > along }), index > 0 else {
            return along > 0 ? points.last! : points[0]
        }
        let share = (along - marks[index - 1]) / (marks[index] - marks[index - 1])
        return mix(points[index - 1], points[index], t: max(0, share))
    }
}
