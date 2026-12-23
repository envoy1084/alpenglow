import EngineCore
import Foundation
import simd

/// Dragonflies that patrol the water's edge and butterflies over the flowers.
final class Flutterers: Band {
    private struct Insect {
        let id = Tag.next()
        let model: String
        var place: V3
        var goal: V3
        var velocity = V3.zero
        var yaw: Float = 0
        var beat: Float = 0
        var clock: Float = 0
        var sitting = false
    }

    private let kind: AnimalKind
    private let home: V3
    private var insects: [Insect] = []
    private var seed: Seed
    let range: Float = 40
    var middle: V3 { home }
    let pushes: [WaterRenderer.Push] = []

    init(_ kind: AnimalKind, models: [String], count: Int, at home: V3, seed: Seed) {
        self.kind = kind
        self.home = home
        self.seed = seed
        for _ in 0..<count {
            let p = self.seed.around(SIMD2(home.x, home.z), 6)
            let place = V3(p.x, home.y + 0.6, p.y)
            insects.append(
                Insect(model: models[self.seed.pick(0...(models.count - 1))], place: place, goal: place))
        }
    }

    var creatures: [Creature] {
        insects.map {
            let swing: Float = kind == .dragonfly ? 0.45 : $0.sitting ? 0.7 : 1.15
            return Creature(
                id: $0.id, kind: kind, model: $0.model, position: $0.place,
                attitude: bodyAttitude(yaw: $0.yaw, pitch: kind == .butterfly ? 0.25 : 0.05), scale: 1,
                gesture: .insect(beat: $0.beat, swing: swing))
        }
    }

    func update(_ dt: Float, _ around: Surroundings) {
        let dt = min(dt, 0.05)
        let dragon = kind == .dragonfly
        for i in insects.indices {
            var insect = insects[i]
            insect.clock -= dt
            if insect.clock < 0 {
                insect.sitting = !dragon && !insect.sitting && seed.chance(0.35)
                insect.clock =
                    insect.sitting ? seed.between(2, 7) : dragon ? seed.between(0.6, 3) : seed.between(0.4, 1.2)
                let p = seed.around(SIMD2(home.x, home.z), dragon ? 9 : 5)
                let floor = max(0, around.lake.height(p.x, p.y))
                insect.goal = V3(p.x, floor + (insect.sitting ? 0.25 : seed.between(0.35, 1.3)), p.y)
            }
            let away = insect.goal - insect.place
            let speed: Float = dragon ? 4.5 : 1.3
            // Dragonflies dart and stop. Butterflies bob on every beat.
            let want = away / max(0.4, length(away)) * speed * min(1, length(away))
            insect.velocity += (want - insect.velocity) * min(1, dt * (dragon ? 6 : 3))
            if !dragon, !insect.sitting { insect.velocity.y += sin(insect.beat) * 9 * dt }
            insect.place += insect.velocity * dt
            if length(SIMD2(insect.velocity.x, insect.velocity.z)) > 0.15 {
                insect.yaw +=
                    angleDelta(heading(SIMD2(insect.velocity.x, insect.velocity.z)) - insect.yaw) * min(1, dt * 7)
            }
            insect.beat += (dragon ? 32 : insect.sitting ? 0.4 : 9) * 2 * .pi * dt
            insects[i] = insect
        }
    }
}
