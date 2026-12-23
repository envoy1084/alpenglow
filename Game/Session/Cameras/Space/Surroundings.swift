import EngineCore
import Foundation
import simd

/// Everything a camera must stay out of: ground, trees, rocks, buildings, moored boats and the steamer.
/// Asks how far away the nearest of them is, some hundred times a frame at most.
final class Surroundings {
    private struct Tree {
        let foot: V3
        let kind: Int
        let c, s: Float
        let wide, tall: Float
    }

    /// Feet above this height stand too far up the slope for any camera, but for the ravine of the Giessbach.
    private static let ceiling: Float = 70
    /// A rock's own share of the ball around it.
    private static let rockShare: Float = 0.85

    /// The course of the Giessbach from the top down to the lake.
    let falls: [V3]
    private let lake: LakeSurvey
    private let shapes: [CrownShape]
    private let trees: [Tree]
    private let posts: [BuiltSpace.Post]
    private let rocks: [ShoreRocks.Rock]
    private let treeCells, postCells, rockCells: CellIndex
    /// Boats near the kayak, as they lie now.
    private var boats: [Obstacle] = []

    private struct Stream: Decodable {
        let name: String
        let line: [V3]
    }

    init(_ lake: LakeSurvey, assets: URL) throws {
        self.lake = lake
        let streams = try JSONDecoder().decode(
            [Stream].self, from: Data(contentsOf: assets.appendingPathComponent("Lake/Streams.json")))
        falls = streams.first { $0.name == "Giessbach" }?.line ?? []
        let forest = try Forest(assets: assets)
        let shapes = try Forest.kinds.map { try CrownShape(forest.folder, $0) }
        self.shapes = shapes
        trees = Self.trees(forest, shapes)
        posts = try BuiltSpace(assets, below: Self.ceiling).posts
        rocks = try JSONDecoder().decode(
            [SIMD4<Float>].self, from: Data(contentsOf: assets.appendingPathComponent("Shore/rocks.json"))
        ).map { ShoreRocks.Rock(centre: simd_make_float3($0), radius: $0.w * Self.rockShare) }
        treeCells = CellIndex(
            trees.map { .init(x: $0.foot.x, z: $0.foot.z, radius: shapes[$0.kind].radius * $0.wide) })
        postCells = CellIndex(posts.map { .init(x: $0.x, z: $0.z, radius: BuiltSpace.width) })
        rockCells = CellIndex(rocks.map { .init(x: $0.centre.x, z: $0.centre.z, radius: $0.radius) })
    }

    /// Stands every plant up as Shaders/Forest.h does.
    private static func trees(_ forest: Forest, _ shapes: [CrownShape]) -> [Tree] {
        var trees: [Tree] = []
        forest.plants.withUnsafeBytes { raw in
            for start in stride(from: 0, to: raw.count, by: Forest.stride) {
                func value(_ index: Int) -> Float {
                    raw.loadUnaligned(fromByteOffset: start + index * 4, as: Float.self)
                }
                let ravine = simd_distance(SIMD2(value(0), value(2)), LakeSurvey.fallsCentre) < 560
                guard value(1) < (ravine ? 330 : ceiling) else { continue }
                let kind = Int(raw[start + 16])
                let turn = Float(raw[start + 17]) / 255 * 2 * .pi
                let tall = value(3) / shapes[kind].height
                let width = Float(raw[start + 21]) / 255
                let wide = tall * (shapes[kind].conifer ? mix(0.86, 1.26, t: width) : mix(0.95, 1.60, t: width))
                trees.append(
                    Tree(
                        foot: V3(value(0), value(1), value(2)), kind: kind, c: cos(turn), s: sin(turn),
                        wide: wide, tall: tall))
            }
        }
        return trees
    }

    /// Notes where the boats are now.
    func update(_ moorings: Moorings, _ steamer: Steamer, near place: V3) {
        boats.removeAll(keepingCapacity: true)
        for body in moorings.bodies where simd_distance(body.position, place) < 90 {
            let way = body.attitude.act([0, 0, -1])
            boats.append(
                Obstacle(
                    position: body.position + V3(0, body.hull.freeboard / 2, 0),
                    halfExtents: V3(body.hull.wide, body.hull.freeboard / 2 + 0.3, body.hull.long),
                    heading: atan2(way.x, -way.z)))
        }
        guard simd_distance(steamer.place, SIMD2(place.x, place.z)) < 400 else { return }
        boats += steamer.obstacles
        // Decks, awning and funnel above the hull.
        for (height, half) in [(Float(4.6), V3(4.2, 2.6, 21)), (9.5, V3(1.2, 3.6, 3))] {
            boats.append(
                Obstacle(
                    position: V3(steamer.place.x, height, steamer.place.y), halfExtents: half,
                    heading: steamer.heading))
        }
    }

    /// Metres to the nearest solid thing, negative inside it. Where nothing is close it returns some smaller distance
    /// that is surely free. The moving surface of the lake is not part of it.
    func clearance(_ p: V3) -> Float {
        // Slopes come nearer sideways than straight down.
        var least = (p.y - lake.height(p.x, p.z)) * 0.72
        let trees = treeCells.near(p.x, p.z)
        least = min(least, trees.free)
        for entry in trees.entries {
            let tree = self.trees[Int(entry)]
            let d = p - tree.foot
            let shape = shapes[tree.kind]
            let beside = length2(d.x, d.z) - shape.radius * tree.wide
            guard max(beside, d.y - shape.height * tree.tall) < least else { continue }
            let own = V3(tree.c * d.x - tree.s * d.z, d.y, tree.s * d.x + tree.c * d.z)
            least = min(least, shape.distance(own, wide: tree.wide, tall: tree.tall))
        }
        let posts = postCells.near(p.x, p.z)
        least = min(least, posts.free)
        for entry in posts.entries {
            let post = self.posts[Int(entry)]
            let half = BuiltSpace.width / 2
            let x = max(0, abs(p.x - post.x) - half)
            let z = max(0, abs(p.z - post.z) - half)
            let y = max(0, max(post.low - p.y, p.y - post.high))
            let gap = (x * x + y * y + z * z).squareRoot()
            least = min(least, gap > 0 ? gap : -half)
        }
        let rocks = rockCells.near(p.x, p.z)
        least = min(least, rocks.free)
        for entry in rocks.entries {
            let rock = self.rocks[Int(entry)]
            least = min(least, simd_distance(p, rock.centre) - rock.radius)
        }
        for boat in boats {
            let over = max(0, abs(p.y - boat.position.y) - boat.halfExtents.y)
            let beside = boat.nearest(SIMD2(p.x, p.z)).distance
            least = min(least, over == 0 ? beside : length2(max(0, beside), over))
        }
        return least
    }

    /// The way that leads out of trouble fastest from here.
    func wayOut(_ p: V3) -> V3 {
        let e: Float = 0.12
        let slope = V3(
            clearance(p + V3(e, 0, 0)) - clearance(p - V3(e, 0, 0)),
            clearance(p + V3(0, e, 0)) - clearance(p - V3(0, e, 0)),
            clearance(p + V3(0, 0, e)) - clearance(p - V3(0, 0, e)))
        let steep = length(slope)
        return steep > 1e-5 ? slope / steep : [0, 1, 0]
    }

    /// How far a ball can fly along a unit vector before it touches something, up to `limit`.
    func reach(_ from: V3, _ way: V3, limit: Float, radius: Float) -> Float {
        var gone: Float = 0
        for _ in 0..<64 where gone < limit {
            let free = clearance(from + way * gone) - radius
            if free < 0.02 { return gone }
            gone += max(0.08, free)
        }
        return min(gone, limit)
    }

    /// True when nothing thicker than a twig stands between two places. What touches the far one does not count.
    func sees(_ from: V3, _ to: V3) -> Bool {
        let away = to - from
        let far = length(away)
        guard far > 1.2 else { return true }
        return reach(from, away / far, limit: far - 1.1, radius: 0.02) >= far - 1.15
    }
}
