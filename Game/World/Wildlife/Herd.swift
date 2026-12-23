import EngineCore
import Foundation
import simd

/// Cows or goats that graze across a meadow, or chamois on a ledge.
final class Herd: Band {
    private struct Beast {
        let id = Tag.next()
        let model: String
        var place: SIMD2<Float>
        var yaw: Float
        var goal: SIMD2<Float>
        var clock: Float
        var walking = false
        var pose = GrazerGesture()
        var tilt = SIMD2<Float>.zero
        var ringing = false
        var glance: Float = 0
        let scale: Float
        /// Keeps its small movements out of step with the others.
        let phase: Float
    }

    private let kind: AnimalKind
    private let home: SIMD2<Float>
    private let radius: Float
    /// Metres per second at a walk, and the length of a stride.
    private let pace: Float
    private let stride: Float
    private var beasts: [Beast] = []
    private var seed: Seed
    private var ground: [Float]
    private var settled = false
    let range: Float
    let middle: V3

    init(_ kind: AnimalKind, models: [String], count: Int, at home: V3, radius: Float, range: Float, seed: Seed) {
        self.kind = kind
        self.home = SIMD2(home.x, home.z)
        self.radius = radius
        self.range = range
        self.seed = seed
        middle = home
        pace = kind == .cow ? 0.7 : 0.55
        stride = kind == .cow ? 1.5 : 0.85
        ground = Array(repeating: home.y, count: count)
        for _ in 0..<count {
            let p = self.seed.around(self.home, radius)
            beasts.append(
                Beast(
                    model: models[self.seed.pick(0...(models.count - 1))], place: p, yaw: self.seed.next() * 6.28,
                    goal: p, clock: self.seed.between(0, 12), scale: self.seed.between(0.92, 1.05),
                    phase: self.seed.next() * 60))
        }
    }

    let pushes: [WakeField.Push] = []

    var creatures: [Creature] {
        zip(beasts, ground).map { beast, height in
            Creature(
                id: beast.id, kind: kind, model: beast.model, position: V3(beast.place.x, height, beast.place.y),
                attitude: bodyAttitude(yaw: beast.yaw, pitch: beast.tilt.y, roll: beast.tilt.x),
                scale: beast.scale,
                gesture: .grazer(beast.pose), calling: beast.ringing)
        }
    }

    func update(_ dt: Float, _ around: Surroundings) {
        let dt = min(dt, 0.05)
        for i in beasts.indices {
            var beast = beasts[i]
            beast.clock -= dt
            if beast.clock < 0 {
                beast.walking = seed.chance(0.35)
                beast.clock = beast.walking ? seed.between(3, 9) : seed.between(8, 30)
                beast.goal = seed.around(home, radius)
                beast.glance = seed.chance(0.4) ? seed.between(-1.1, 1.1) : 0
            }
            let grazing = !beast.walking && beast.glance == 0
            follow(&beast.pose.graze, grazing ? 1 : beast.walking ? 0.35 : 0, 1.2, dt)
            follow(&beast.pose.glance, beast.glance, 2, dt)
            let speed: Float = beast.walking ? pace : 0
            follow(&beast.pose.stride, beast.walking ? 0.42 : 0, 3, dt)
            beast.pose.step += speed / stride * 2 * .pi * dt
            if beast.walking {
                let turn = angleDelta(heading(beast.goal - beast.place) - beast.yaw)
                beast.yaw += min(0.5, max(-0.5, turn)) * dt
                beast.place += ahead(beast.yaw) * speed * dt
            }
            let t = around.time + beast.phase
            beast.pose.tail = 0.35 * sin(t * 1.9) * max(0, sin(t * 0.37))
            beast.pose.chew = grazing || sin(t * 0.21) > 0 ? 0.06 + 0.06 * sin(t * 7) : 0
            // The bell swings with the head.
            beast.ringing = beast.walking || grazing && sin(t * 1.3) > 0.55
            ground[i] = around.lake.height(beast.place.x, beast.place.y)
            let slope = around.lake.normal(beast.place.x, beast.place.y)
            if slope.y < 0.94, !beast.walking {
                // On a steep place it stands across the slope.
                let level = heading(SIMD2(-slope.z, slope.x))
                let turn = angleDelta(level - beast.yaw)
                let across = abs(turn) < .pi / 2 ? turn : angleDelta(turn + .pi)
                beast.yaw += settled ? min(0.6, max(-0.6, across)) * dt : across
            }
            let way = ahead(beast.yaw)
            let ease: Float = settled ? 3 : 1000
            follow(&beast.tilt.y, -atan2(dot(SIMD2(slope.x, slope.z), way), slope.y) * 0.9, ease, dt)
            // Legs, not the body, take up most of a side slope.
            follow(
                &beast.tilt.x, atan2(dot(SIMD2(slope.x, slope.z), SIMD2(-way.y, way.x)), slope.y) * 0.25, ease, dt)
            beasts[i] = beast
        }
        settled = true
    }
}
