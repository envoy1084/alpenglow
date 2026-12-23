import EngineCore
import EngineMetal
import Foundation
import simd

/// Draws what floats: moored boats and their lines, buoys, the raft and the steamer.
final class Fleet {
    private struct Pair {
        let near, far: Model
    }

    private var pairs: [String: Pair] = [:]
    private let ropes: [(sag: Float, pair: Pair)]
    private let steamer: Pair
    private var last: (places: [Matrix], wheel: Matrix)?

    init(_ models: ModelRenderer) throws {
        func pair(_ name: String) throws -> Pair {
            Pair(near: try models.load(name), far: try models.load(name + "Far"))
        }
        for name in Moorings.Hull.known.keys { pairs[name] = try pair(name) }
        ropes = [
            (0.03, try pair("MooringLineTaut")), (0.10, try pair("MooringLineEasy")),
            (0.28, try pair("MooringLineSlack")),
        ]
        steamer = try pair("Lotschberg")
    }

    func objects(_ scene: Scene, moved: Bool, detail: Float) -> [ModelRenderer.Placed] {
        let eye = scene.eye.position
        var items: [(pair: Pair, place: Matrix, wet: Float)] = []
        for body in scene.moorings.bodies {
            guard let pair = pairs[body.model] else { continue }
            items.append((pair, translation(body.position) * Matrix(body.attitude), body.position.y + 0.05))
        }
        for line in scene.moorings.lines { items.append(rope(scene.moorings.ends(line), line.length)) }
        let ship = scene.steamer
        let course = translation([ship.place.x, 0, ship.place.y]) * rotation(-ship.heading, [0, 1, 0])
        items.append((steamer, course, 0.25))
        let spun = rotation(-ship.wheelAngle, [1, 0, 0])
        let present = items.map(\.place)
        let now = (places: present, wheel: spun)
        let before = moved ? last ?? now : now
        last = now
        let shift = translation(-eye)
        return items.enumerated().compactMap { index, item -> ModelRenderer.Placed? in
            let middle = simd_make_float3(item.place * V4(item.pair.near.middle, 1))
            let range = length(middle - eye)
            guard item.pair.near.reach / max(range, 1) > 0.0012 else { return nil }
            var placed = ModelRenderer.Placed(
                model: range > (item.pair.near.reach * 14 + 12) * detail ? item.pair.far : item.pair.near,
                far: item.pair.far,
                now: shift * item.place, before: shift * before.places[index], wetLine: item.wet)
            if index == items.count - 1 {
                placed.moves["Wheel"] = spun
                placed.movesBefore["Wheel"] = before.wheel
            }
            return placed
        }
    }

    /// A line hangs in a shallow curve. The nearest of three curves is stretched between its ends.
    private func rope(_ ends: (from: V3, to: V3), _ length: Float) -> (pair: Pair, place: Matrix, wet: Float) {
        let along = ends.to - ends.from
        let span = max(0.05, simd_length(along))
        let sag = max(0.02, sqrt(max(0, 0.375 * span * (length - span))))
        let choice = ropes.min { abs(log($0.sag / sag)) < abs(log($1.sag / sag)) } ?? ropes[0]
        let side = normalize(cross(V3(0, 1, 0), along) + V3(1e-5, 0, 0))
        let scale = min(1.8, max(0.55, sag / choice.sag))
        return (
            choice.pair, Matrix(V4(side, 0), V4(0, scale, 0, 0), V4(-along, 0), V4(ends.from, 1)), 0.05
        )
    }
}
