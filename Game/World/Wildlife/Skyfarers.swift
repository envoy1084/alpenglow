import EngineCore
import Foundation
import simd

/// Birds that live on the wing: kites and choughs turn in rising air, gulls patrol, swallows skim for flies.
final class Skyfarers: Band {
    enum Way { case soar, patrol, skim }
    // On the wooded slopes the survey is bare ground. A thermal must clear the firs as well.
    private static let canopy: Float = 42

    private struct Bird {
        let id = Tag.next()
        var flight: Flight
        var goal: V3
        var clock: Float
        let radius: Float
        let spin: Float
        var rising = true
    }

    private let kind: AnimalKind
    private let model: String
    private let wings: WingHabit
    private let way: Way
    private let home: V3
    private let ceiling: Float
    private var birds: [Bird] = []
    private var thermal: V3
    private var seed: Seed
    private var ripples = Ripples()
    private var calling = 0
    let range: Float
    var middle: V3 { home }

    /// `home` is the foot of the rising air, or the middle of the beat.
    init(
        _ kind: AnimalKind, model: String, _ wings: WingHabit, _ way: Way, count: Int, at home: V3, ceiling: Float,
        range: Float, seed: Seed
    ) {
        (self.kind, self.model, self.wings, self.way, self.home, self.ceiling, self.range) =
            (kind, model, wings, way, home, ceiling, range)
        self.seed = seed
        thermal = home
        for _ in 0..<count {
            let a = self.seed.next() * 2 * .pi
            let radius = wings.turn * self.seed.between(0.9, 1.6)
            let place = home + V3(cos(a) * radius, self.seed.between(0, ceiling), sin(a) * radius)
            birds.append(
                Bird(
                    flight: Flight(place: place, yaw: a + .pi, speed: wings.speed), goal: place,
                    clock: self.seed.between(0, 6), radius: radius, spin: self.seed.chance(0.5) ? 1 : -1))
        }
    }

    var pushes: [WakeField.Push] { ripples.pushes }

    var creatures: [Creature] {
        birds.enumerated().map { index, bird in
            Creature(
                id: bird.id, kind: kind, model: model, position: bird.flight.place, attitude: bird.flight.attitude,
                gesture: .bird(bird.flight.gesture(wings)), calling: calling == index + 1)
        }
    }

    func call() { calling = 1 }

    func update(_ dt: Float, _ around: Surroundings) {
        let dt = min(dt, 0.05)
        ripples.update(dt)
        // A kite's whinny or a chough's whistle every so often.
        if seed.chance(dt * 0.08) {
            calling = seed.pick(1...birds.count)
        } else if seed.chance(dt * 0.7) {
            calling = 0
        }
        for i in birds.indices {
            switch way {
            case .soar: soar(i, dt, around)
            case .patrol: patrol(i, dt, around)
            case .skim: skim(i, dt, around)
            }
            let p = birds[i].flight.place
            let floor = max(
                around.lake.height(p.x, p.z) + (way == .soar ? Self.canopy : 1.2), way == .skim ? 0.12 : 1.5)
            birds[i].flight.place.y = max(p.y, floor)
        }
    }

    private func soar(_ i: Int, _ dt: Float, _ around: Surroundings) {
        // Thermals lean downwind as they rise.
        let bird = birds[i]
        let high = bird.flight.place.y - home.y
        let core = home + V3(around.wind.x, 0, around.wind.y) * high * 0.12
        let a = atan2(bird.flight.place.z - core.z, bird.flight.place.x - core.x) + bird.spin * 0.9
        var goal = core + V3(cos(a) * bird.radius, high, sin(a) * bird.radius)
        goal.y = max(goal.y, around.lake.height(goal.x, goal.z) + Self.canopy)
        birds[i].flight.fly(dt, to: goal, wings, seed: &seed)
        if high > ceiling { birds[i].rising = false }
        if high < ceiling * 0.35 { birds[i].rising = true }
        birds[i].flight.place.y += (bird.rising ? 1.1 : -0.9) * dt
    }

    private func patrol(_ i: Int, _ dt: Float, _ around: Surroundings) {
        birds[i].clock -= dt
        let p = birds[i].flight.place
        if birds[i].clock < 0 || distance(p, birds[i].goal) < 8 {
            birds[i].clock = seed.between(6, 14)
            let spot = seed.around(SIMD2(home.x, home.z), 110)
            birds[i].goal = V3(
                spot.x, max(3, around.lake.height(spot.x, spot.y) + 6) + seed.between(0, ceiling), spot.y)
        }
        birds[i].flight.fly(dt, to: birds[i].goal, wings, seed: &seed)
    }

    private func skim(_ i: Int, _ dt: Float, _ around: Surroundings) {
        birds[i].clock -= dt
        let p = birds[i].flight.place
        if birds[i].clock < 0 || distance(p, birds[i].goal) < 5 {
            birds[i].clock = seed.between(2, 5)
            var spot = seed.around(SIMD2(home.x, home.z), 45)
            if around.lake.height(spot.x, spot.y) > 0.5 { spot = SIMD2(home.x, home.z) }
            // Most of the time it hunts low. Now and then it climbs over the trees.
            let high: Float
            if kind == .kingfisher {
                high = seed.between(0.35, ceiling)
            } else {
                high = seed.chance(0.75) ? seed.between(0.18, 1.2) : seed.between(3, ceiling)
            }
            birds[i].goal = V3(spot.x, high, spot.y)
        }
        birds[i].flight.fly(dt, to: birds[i].goal, wings, seed: &seed)
        // A sip on the wing scratches the surface.
        if birds[i].flight.place.y < 0.2, seed.chance(dt * 0.6) {
            ripples.drop(p.x, p.z, radius: 0.07, strength: 0.3)
        }
    }
}
