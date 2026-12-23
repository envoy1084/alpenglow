import EngineCore
import Foundation
import simd

/// Falling water: the surveyed streams of the south bank step by step, and falls further off from OpenStreetMap.
/// Air takes the hiss out with distance. Close by, the weight of the water is felt more than heard.
final class Falls {
    private struct Stream: Decodable {
        let name: String
        let flow: Float
        let line: [[Float]]
    }
    private struct Step {
        var emitter: Int
        var place: V3
        /// 0 for a trickle, 1 for the whole Giessbach over a high step.
        var weight: Float
    }

    private let board: SoundBoard
    private var steps: [Step] = []
    private let rumble: Int

    /// East and south of the origin, and the height of each fall in metres.
    private static let sites: [(SIMD2<Float>, Float)] = [
        ([-774, 1164], 9), ([-3483, 3060], 30), ([3409, -5624], 60),
    ]
    /// Metres of descent that make one voice.
    private static let part: Float = 40

    init(_ board: SoundBoard, _ lake: LakeSurvey, assets: URL) throws {
        self.board = board
        rumble = board.add(Emitter(.nature, near: 16, falloff: 1.7, spread: 0.7, seed: 127))
        let stream = try board.library.first("Stream")
        func add(_ place: V3, _ weight: Float) {
            let emitter = board.add(
                Emitter(
                    .nature, near: 3 + 25 * weight, falloff: 0.62, spread: 0.15, recording: stream, grain: 0.9,
                    seed: 101 + UInt32(steps.count)))
            steps.append(Step(emitter: emitter, place: place, weight: weight))
        }
        let file = assets.appendingPathComponent("Lake/Streams.json")
        for course in try JSONDecoder().decode([Stream].self, from: Data(contentsOf: file)) {
            let points = course.line.map { V3($0[0], $0[1], $0[2]) }
            guard var top = points.first, let mouth = points.last else { continue }
            for point in points where top.y - point.y > Self.part || point == mouth {
                let drop = top.y - point.y
                // Sound comes from the foot of each step, where the water lands.
                if drop > 1 { add(point + V3(0, 1, 0), course.flow * sqrt(drop / Self.part)) }
                top = point
            }
        }
        for (at, height) in Self.sites {
            add(V3(at.x, lake.height(at.x, at.y) + height * 0.3, at.y), min(1, height / 60))
        }
    }

    func update(eye: V3) {
        var nearest: (weight: Float, place: V3, level: Float) = (0, .zero, 0)
        for step in steps {
            let distance = simd_distance(eye, step.place)
            var texture = Texture(place: step.place)
            // Beyond a kilometre or two the valley swallows it.
            let left = 1 / (1 + pow(distance / 1300, 2))
            if distance < 900 + 4500 * step.weight {
                texture.rush = (0.025 + 0.135 * step.weight) * left
                texture.tone = 1500 - 1150 * step.weight
                texture.width = 1.9
                texture.grain = (0.02 + 0.07 * step.weight) * left
                texture.pace = 0.85 - 0.4 * step.weight
            }
            board.textures[step.emitter] = texture
            let level = step.weight / max(8, distance)
            if level > nearest.level { nearest = (step.weight, step.place, level) }
        }
        board.textures[rumble] = Texture(
            place: nearest.place, rush: 0.75 * nearest.weight * nearest.weight, tone: 52, width: 1.3)
    }
}
