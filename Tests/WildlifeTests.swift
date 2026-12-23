import EngineCore
import Foundation
import simd

/// Animals keep to their element, give way to the boat, and are the same on every visit.
extension Trials {
    static func wildlife() throws {
        let scene = try calm()
        let again = try calm()
        run(scene, 6)
        run(again, 6)
        check("the bay is settled", Float(scene.wildlife.creatures.count), 40...600, "animals")
        let strayed = scene.wildlife.creatures.map { animal in
            again.wildlife.nearest(animal.kind, to: animal.position).map { distance($0.position, animal.position) }
                ?? 99
        }
        check("life repeats", strayed.max() ?? 99, 0...0.01, "m")

        guard let duckling = scene.wildlife.nearest(.duckling, to: scene.kayak.position) else {
            return check("finds the ducklings", 0, 1...1, "")
        }
        let way = duckling.position - scene.kayak.position
        scene.kayak.reset(at: [scene.kayak.position.x, scene.kayak.position.z], heading: atan2(way.x, -way.z))
        scene.controls.drive = 1
        var nearest: Float = 99
        run(scene, 25) { _ in
            for animal in scene.wildlife.creatures where animal.kind == .duckling {
                let off = animal.position - scene.kayak.position
                let along = min(2.4, max(-2.4, dot(off, scene.kayak.forward)))
                nearest = min(nearest, length(off - scene.kayak.forward * along))
            }
        }
        check("ducklings make way", nearest, 0.5...60, "m from the hull")

        // Over the shallows by the island, with the boat among them.
        let swimmers: Set<AnimalKind> = [.whitefish, .perch, .trout, .pike, .burbot, .minnow]
        scene.kayak.reset(at: [-134, -10], heading: 3.9)
        var aground: Float = 99
        run(scene, 15) { _ in
            for fish in scene.wildlife.creatures where swimmers.contains(fish.kind) {
                aground = min(aground, fish.position.y - scene.lake.height(fish.position.x, fish.position.z))
            }
        }
        check("fish stay off the bed", aground, 0...30, "m")
    }
}
