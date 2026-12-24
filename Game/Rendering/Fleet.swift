import EngineCore
import EngineMetal
import Foundation
import simd

/// Draws what floats: moored boats and their lines, buoys, the raft and the steamer.
final class Fleet {
    private struct Pair {
        let name: String
        let far: Model
    }

    private var pairs: [String: Pair] = [:]
    private let ropes: [(sag: Float, pair: Pair)]
    private let steamer: Pair
    private let shelf: ModelShelf
    private var lastEye: V3?
    private var last: (places: [Matrix], wheel: Matrix)?

    init(_ models: ModelRenderer) throws {
        shelf = ModelShelf(models)
        func pair(_ name: String) throws -> Pair {
            Pair(name: name, far: try models.load(name + "Far", distant: true))
        }
        for name in Moorings.Hull.known.keys { pairs[name] = try pair(name) }
        ropes = [
            (0.03, try pair("MooringLineTaut")), (0.10, try pair("MooringLineEasy")),
            (0.28, try pair("MooringLineSlack")),
        ]
        steamer = try pair("Lotschberg")
    }

    func objects(_ scene: Scene, sides: ViewSides, moved: Bool, detail: Float) throws -> [ModelRenderer.Placed] {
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
        let jumped = lastEye.map { distance($0, eye) > 60 } ?? true
        lastEye = eye
        var wanted: Set<String> = []
        var result: [ModelRenderer.Placed] = []
        for (index, item) in items.enumerated() {
            let far = item.pair.far
            let middle = simd_make_float3(item.place * V4(far.middle, 1))
            let range = length(middle - eye)
            guard far.reach / max(range, 1) > 0.0012 else { continue }
            let relative = simd_make_float3((shift * item.place).inverse.columns.3)
            let gap = far.bounds.distance(to: relative)
            let isShip = index == items.count - 1
            var model = far
            if isShip && gap < 190 * detail {
                // Keep the silhouette of the paddle boxes at middle distance without loading the full deck skins.
                let key = "LotschbergMid"
                wanted.insert(key)
                if let mid = try shelf.model(
                    key, waiting: jumped && gap < 150 * detail, distant: true, source: steamer.name),
                    gap < 150 * detail
                {
                    model = mid
                }
            }
            var partner: Model?
            if gap < 42 * detail, sides.sees(middle - eye, reach: far.reach + 4 + range * 0.35) {
                wanted.insert(item.pair.name)
                if let near = try shelf.model(item.pair.name, waiting: jumped && gap < 30 * detail),
                    gap < 30 * detail
                {
                    if gap > 24 * detail { partner = model }
                    model = near
                }
            }
            var placed = ModelRenderer.Placed(
                model: model, far: far,
                now: shift * item.place, before: shift * before.places[index], wetLine: item.wet)
            if isShip {
                placed.moves["Wheel"] = spun
                placed.movesBefore["Wheel"] = before.wheel
            }
            if let partner { result.append(placed.blend(with: partner, gap: gap / detail)) }
            result.append(placed)
        }
        // The rivet rows, deck seams and wheelhouse fittings do not affect the steamer's silhouette.
        let aboard = simd_make_float3((shift * course).inverse.columns.3)
        let away = length(aboard - simd_clamp(aboard, [-6, 0, -28], [6, 9, 28]))
        if away < 42 * detail,
            sides.sees(simd_make_float3((shift * course).columns.3), reach: steamer.far.reach + 14)
        {
            let name = "LotschbergDetail"
            wanted.insert(name)
            if let fittings = try shelf.model(name, waiting: jumped && away < 30 * detail), away < 30 * detail {
                result.append(
                    .init(
                        model: fittings, far: steamer.far, now: shift * course,
                        before: shift * before.places[items.count - 1], moves: ["Wheel": spun],
                        movesBefore: ["Wheel": before.wheel], wetLine: 0.25, relief: true,
                        coverage: ModelRenderer.Placed.closeCoverage(away / detail)))
            }
        }
        shelf.turn(keeping: wanted)
        return result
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
