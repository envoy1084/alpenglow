import EngineCore
import Foundation
import simd

/// A bird that stands on the bank or in a tree and flies off when the kayak comes too close.
final class BankBird: Shy {
    enum Life {
        /// Stands in the shallows, stalks and stabs.
        case stalk
        /// Runs along the stones with a wagging tail.
        case run
        /// Sings from the tip of a tree.
        case sing
        /// Spreads its wings to dry on a mooring pile.
        case dry
        case jetty
    }

    private let id = Tag.next()
    private let kind: AnimalKind
    private let model: String
    private let life: Life
    private let wings: WingHabit
    /// Metres from the soles to the middle of the body.
    private let stand: Float
    private let wary: Float
    private var perches: [V3]
    private var perch = 0
    private var place: V3
    private var yaw: Float
    private var speed: Float = 0
    private var clock: Float = 0
    private var strike: Float = 0
    private var walking = false
    private var drying = false
    private var pose = BirdGesture()
    private var flight: Flight?
    private var seed: Seed
    private var ripples = Ripples()
    private var calling = false
    let range: Float

    init(
        _ kind: AnimalKind, model: String, _ life: Life, _ wings: WingHabit, stand: Float, wary: Float,
        perches: [V3], range: Float, seed: Seed
    ) {
        (self.kind, self.model, self.life, self.wings, self.stand, self.wary, self.perches, self.range) =
            (kind, model, life, wings, stand, wary, perches, range)
        self.seed = seed
        place = perches[0]
        yaw = self.seed.next() * 2 * .pi
    }

    var middle: V3 { flight?.place ?? place }
    var pushes: [WakeField.Push] { ripples.pushes }

    var creatures: [Creature] {
        var creature = Creature(
            id: id, kind: kind, model: model, position: place + V3(0, stand, 0), attitude: bodyAttitude(yaw: yaw),
            gesture: .bird(pose), calling: calling)
        if let flight {
            creature.position = flight.place
            creature.attitude = flight.attitude
        }
        return [creature]
    }

    var canFlee: Bool { life == .stalk && flight == nil && perches.count > 1 }

    func flee(from danger: SIMD2<Float>) { leave(normalize(SIMD2(place.x, place.z) - danger)) }

    func update(_ dt: Float, _ around: Surroundings) {
        let dt = min(dt, 0.05)
        ripples.update(dt)
        clock -= dt
        if flight != nil { return fly(dt, around) }
        let hull = around.hull(place.x, place.z)
        let restless = life != .stalk && clock < -4 && seed.chance(dt * 0.06)
        if perches.count > 1, hull.distance < wary && place.y < 6 || restless { return leave(hull.away) }
        switch life {
        case .stalk: stalk(dt, around)
        case .run: run(dt, around)
        case .dry:
            if clock < 0 {
                clock = seed.between(6, 19)
                drying.toggle()
                pose.glance.x = seed.between(-0.9, 0.9)
            }
            follow(&pose.open, drying ? 0.96 : 0, 4, dt)
            pose.dry = pose.open
            pose.raise = 0.19 + sin(around.time * 1.5) * 0.05
            pose.sweep = 0.17
            pose.glance.y = 0.14 + 0.12 * sin(around.time * 1.8)
        case .jetty:
            pose.tail = 0.26 * sin(around.time * 15)
            pose.glance.x = 0.8 * sin(around.time * 3.2)
            follow(&pose.reach, max(0, sin(around.time * 4)) * 0.45, 10, dt)
        case .sing:
            if clock < 0 {
                clock = seed.between(1.5, 6); calling = !calling && seed.chance(0.6);
                pose.glance.x = seed.between(-1, 1)
            }
            follow(&pose.gape, calling && sin(around.time * 22) > 0 ? 0.4 : 0, 30, dt)
        }
    }

    private func stalk(_ dt: Float, _ around: Surroundings) {
        let t = around.time
        let bank = around.lake.normal(place.x, place.z)
        if !walking, strike <= 0 {
            yaw += angleDelta(heading(SIMD2(bank.x, bank.z)) - yaw) * min(1, dt * 2)
        }
        if strike > 0 {
            // Draw back, stab, lift.
            strike -= dt
            follow(&pose.reach, strike > 0.55 ? 0.15 : strike > 0.3 ? 1 : 0, strike > 0.55 ? 5 : 20, dt)
            if strike <= 0.33, strike + dt > 0.33 {
                ripples.drop(
                    place.x + ahead(yaw).x * 0.5, place.z + ahead(yaw).y * 0.5, radius: 0.08, strength: 0.5)
            }
        } else if clock < 0 {
            clock = seed.between(5, 16)
            walking = seed.chance(0.45)
            if seed.chance(0.25) { strike = 1.1 }
            pose.glance = [seed.between(-0.8, 0.8), seed.between(-0.35, 0.1)]
        }
        if strike <= 0 {
            follow(&pose.reach, 0.16 + 0.06 * sin(t * 0.4), 1.5, dt)
        }
        follow(&speed, walking && strike <= 0 ? 0.16 : 0, 2, dt)
        pose.step += speed * 7 * dt
        follow(&pose.stride, speed > 0.03 ? 0.55 : 0, 3, dt)
        step(dt, around, low: -0.28, high: 0.10)
    }

    private func run(_ dt: Float, _ around: Surroundings) {
        if clock < 0 {
            walking.toggle()
            clock = walking ? seed.between(0.5, 1.6) : seed.between(0.6, 3)
            if walking { yaw += seed.between(-1.2, 1.2) }
            calling = seed.chance(0.2)
        }
        follow(&speed, walking ? 0.75 : 0, 10, dt)
        pose.step += speed * 55 * dt
        pose.stride = walking ? 0.6 : 0
        // The tail never rests.
        pose.tail = 0.28 * sin(around.time * 15) * (sin(around.time * 1.7) > -0.3 ? 1 : 0.2)
        follow(&pose.reach, walking ? 0 : max(0, sin(around.time * 3)) * 0.4, 9, dt)
        step(dt, around, low: 0.02, high: 0.9)
    }

    /// Walk on, but stay between two heights above the lake.
    private func step(_ dt: Float, _ around: Surroundings, low: Float, high: Float) {
        let next = SIMD2(place.x, place.z) + ahead(yaw) * (0.25 + speed * 0.3)
        let ground = around.lake.height(next.x, next.y)
        if ground < low || ground > high {
            let slope = around.lake.normal(place.x, place.z)
            let along = SIMD2(-slope.z, slope.x) * (dot(SIMD2(-slope.z, slope.x), ahead(yaw)) > 0 ? 1 : -1)
            let back = SIMD2(slope.x, slope.z) * (ground > high ? 1 : -1)
            yaw += angleDelta(heading(along + back * 1.5) - yaw) * min(1, dt * 4)
        } else {
            place += V3(ahead(yaw).x, 0, ahead(yaw).y) * speed * dt
        }
        place.y = around.lake.height(place.x, place.z)
    }

    private func leave(_ away: SIMD2<Float>) {
        perch = (perch + seed.pick(1...(perches.count - 1))) % perches.count
        calling = life != .sing
        flight = Flight(place: place + V3(0, stand + 0.1, 0), yaw: heading(away), speed: wings.speed * 0.4)
        flight?.climb = 1.5
        flight?.beat = -.pi / 2
    }

    private func fly(_ dt: Float, _ around: Surroundings) {
        guard var flight else { return }
        let target = perches[perch] + V3(0, stand, 0)
        let away = distance(flight.place, target)
        let low =
            away > 25
            ? max(target.y, around.lake.height(flight.place.x, flight.place.z) + 3) + min(6, away * 0.06)
            : target.y
        flight.fly(
            dt, to: V3(target.x, low, target.z), wings, seed: &seed,
            speed: away < 14 ? max(2.2, wings.speed * away / 14) : nil)
        if away < 9 {
            // Close in directly: wings held back to brake, feet reaching out.
            flight.place += (target - flight.place) / max(0.3, away) * dt * 2.5
        }
        flight.place.y = max(flight.place.y, around.lake.height(flight.place.x, flight.place.z) + stand)
        pose = flight.gesture(wings)
        if away < 5 { pose.trail = -0.3; pose.stretch *= away / 5 }
        self.flight = flight
        guard away < 0.6 else { return }
        self.flight = nil
        calling = false
        place = perches[perch]
        yaw = flight.yaw
        speed = 0
        clock = seed.between(3, 8)
        pose = BirdGesture()
    }
}
