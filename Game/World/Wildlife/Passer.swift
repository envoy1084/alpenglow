import EngineCore
import Foundation
import simd

/// Birds on their way from one bay to another. They come by once.
final class Passer: Band {
    private struct Bird {
        let id = Tag.next()
        var flight: Flight
        let post: V3
    }

    private let kind: AnimalKind
    private let model: String
    private let wings: WingHabit
    private var birds: [Bird] = []
    private var goal: V3
    private let way: V3
    private var age: Float = 0
    private var seed: Seed
    let range: Float = 900
    let pushes: [WakeField.Push] = []

    /// They keep the height of `place`, where they cross the player's way.
    init(
        _ kind: AnimalKind, model: String, _ wings: WingHabit, count: Int, from start: V3, over place: V3,
        seed: Seed
    ) {
        (self.kind, self.model, self.wings, self.seed) = (kind, model, wings, seed)
        way = normalize(place - start)
        goal = place
        let yaw = heading(SIMD2(way.x, way.z))
        let right = V3(-way.z, 0, way.x)
        for i in 0..<count {
            // Strung out behind the first, each a little to its side.
            let back = Float(i) * wings.speed * self.seed.between(0.12, 0.22)
            let post = right * (Float(i % 2 == 0 ? 1 : -1) * Float(i) * self.seed.between(0.5, 1.1)) - way * back
            birds.append(Bird(flight: Flight(place: start + post, yaw: yaw, speed: wings.speed), post: post))
        }
    }

    var middle: V3 { birds.first?.flight.place ?? goal }

    var creatures: [Creature] {
        birds.enumerated().map { index, bird in
            Creature(
                id: bird.id, kind: kind, model: model, position: bird.flight.place, attitude: bird.flight.attitude,
                gesture: .bird(bird.flight.gesture(wings)),
                calling: index == 0 && age.truncatingRemainder(dividingBy: 4) < 1.2)
        }
    }

    func update(_ dt: Float, _ around: Surroundings) {
        let dt = min(dt, 0.05)
        age += dt
        // The goal runs on before them.
        if let first = birds.first, dot(goal - first.flight.place, way) < 25 { goal += way * wings.speed * dt * 2 }
        for i in birds.indices {
            birds[i].flight.fly(dt, to: goal + birds[i].post, wings, seed: &seed)
            let p = birds[i].flight.place
            let floor = max(0, around.lake.height(p.x, p.z)) + 0.25
            birds[i].flight.place.y = max(p.y, floor)
        }
    }
}
