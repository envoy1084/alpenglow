import EngineCore
import Foundation
import simd

/// An upright box the kayak can bump into.
struct Obstacle {
    var position: V3
    var halfExtents: V3
    /// Radians clockwise from north, for its -Z side.
    var heading: Float
    var velocity = V3.zero
    /// Nil when it stands on the lake bed.
    var mass: Float?
    /// Which moored body it belongs to, so that a push reaches it.
    var body: Int?

    var reach: Float { length(SIMD2(halfExtents.x, halfExtents.z)) }

    /// Unit vectors of its X and Z sides, seen from above.
    var sides: (x: SIMD2<Float>, z: SIMD2<Float>) {
        let c = cos(heading)
        let s = sin(heading)
        return (SIMD2(c, s), SIMD2(-s, c))
    }

    /// Nearest point of its outline to a place seen from above, and how far away it is (negative inside).
    func nearest(_ place: SIMD2<Float>) -> (point: SIMD2<Float>, away: SIMD2<Float>, distance: Float) {
        let axes = sides
        let middle = SIMD2(position.x, position.z)
        let half = SIMD2(halfExtents.x, halfExtents.z)
        let local = SIMD2(dot(place - middle, axes.x), dot(place - middle, axes.z))
        let held = simd_clamp(local, -half, half)
        func world(_ v: SIMD2<Float>) -> SIMD2<Float> { axes.x * v.x + axes.z * v.y }
        let gap = length(local - held)
        if gap > 1e-5 { return (middle + world(held), world((local - held) / gap), gap) }
        let depth = half - abs(local)
        let across = depth.x < depth.y
        let way = across ? SIMD2<Float>(local.x < 0 ? -1 : 1, 0) : SIMD2<Float>(0, local.y < 0 ? -1 : 1)
        let deep = across ? depth.x : depth.y
        return (middle + world(local + way * deep), world(way), -deep)
    }

    private struct Place: Decodable {
        let model: String
        let position: [Float]
        let heading: Float
    }

    /// Everything that stands along the shore. Models with boxes in Assets/Solids can be hit.
    static func standing(_ assets: URL) throws -> [Obstacle] {
        let files = FileManager.default
        let lists =
            (try? files.contentsOfDirectory(
                at: assets.appendingPathComponent("Structures"), includingPropertiesForKeys: nil)) ?? []
        var solids: [String: [[Float]]] = [:]
        var result: [Obstacle] = []
        for list in lists where list.pathExtension == "json" {
            for place in try JSONDecoder().decode([Place].self, from: Data(contentsOf: list)) {
                if solids[place.model] == nil {
                    let file = assets.appendingPathComponent("Solids/\(place.model).json")
                    solids[place.model] =
                        files.fileExists(atPath: file.path)
                        ? try JSONDecoder().decode([[Float]].self, from: Data(contentsOf: file)) : []
                }
                let turn = place.heading * .pi / 180
                for box in solids[place.model, default: []] where box.count == 7 {
                    let c = cos(turn)
                    let s = sin(turn)
                    result.append(
                        Obstacle(
                            position: V3(
                                place.position[0] + box[0] * c - box[2] * s, place.position[1] + box[1],
                                place.position[2] + box[0] * s + box[2] * c),
                            halfExtents: V3(box[3], box[4], box[5]), heading: turn - box[6] * .pi / 180))
                }
            }
        }
        return result
    }
}
