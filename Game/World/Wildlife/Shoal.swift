import EngineCore
import Foundation
import simd

/// Fish that keep together. They hold distance, turn as one, part around the hull and bolt from a splash.
final class Shoal: Band {
    /// How a species lives.
    struct Habit {
        let kind: AnimalKind
        let model: String
        /// Metres.
        let length: Float
        /// Body lengths per second at ease and in fright.
        let cruise: Float
        let burst: Float
        /// Body lengths between neighbours.
        let spacing: Float
        /// Metres under the surface, and least height above the bed.
        let depth: ClosedRange<Float>
        let clearance: Float
        /// Share of the time it hangs still.
        var idle: Float = 0
        var roam: Float = 12

        static let whitefish = Habit(
            kind: .whitefish, model: "Whitefish", length: 0.36, cruise: 1.1, burst: 8, spacing: 1.25,
            depth: 1.6...7,
            clearance: 1.5, roam: 26)
        static let perch = Habit(
            kind: .perch, model: "Perch", length: 0.24, cruise: 0.7, burst: 9, spacing: 1.2, depth: 0.7...4,
            clearance: 0.25, idle: 0.35, roam: 9)
        static let minnow = Habit(
            kind: .minnow, model: "Minnow", length: 0.085, cruise: 1.6, burst: 12, spacing: 1.3, depth: 0.12...0.9,
            clearance: 0.05, idle: 0.25, roam: 5)
        static let trout = Habit(
            kind: .trout, model: "Trout", length: 0.52, cruise: 0.8, burst: 8, spacing: 6, depth: 0.8...5,
            clearance: 0.5, roam: 22)
        static let pike = Habit(
            kind: .pike, model: "Pike", length: 0.78, cruise: 0.18, burst: 9, spacing: 8, depth: 0.7...3.5,
            clearance: 0.25, idle: 0.8, roam: 6)
        static let burbot = Habit(
            kind: .burbot, model: "Burbot", length: 0.45, cruise: 0.10, burst: 5, spacing: 5, depth: 2...40,
            clearance: 0.06, idle: 0.9, roam: 3)
    }

    private struct Fish {
        let id = Tag.next()
        var place: V3
        var velocity: V3
        var yaw: Float
        var pitch: Float = 0
        var roll: Float = 0
        var bend: Float = 0
        var phase: Float
        var strength: Float = 0.4
        var fins: Float = 0.3
        var fright: Float = 0
        let scale: Float
        let shade: Float
        /// Above zero while it goes up to take a fly.
        var rise: Float = 0
        var airborne = false
    }

    private let habit: Habit
    private let home: SIMD2<Float>
    private var fish: [Fish] = []
    private var goal: V3
    private var pace: Float = 1
    private var patience: Float = 0
    private var seed: Seed
    private var ripples = Ripples()
    private(set) var middle: V3
    let range: Float = 42

    init(_ habit: Habit, count: Int, at home: SIMD2<Float>, bed: Float, seed: Seed) {
        self.habit = habit
        self.home = home
        self.seed = seed
        let deepest = max(habit.depth.lowerBound + 0.05, min(habit.depth.upperBound, -bed - habit.clearance))
        let depth = self.seed.between(habit.depth.lowerBound, (habit.depth.lowerBound + deepest) / 2)
        middle = V3(home.x, -(habit.kind == .burbot ? -bed - habit.clearance : depth), home.y)
        goal = middle
        let radius = habit.length * habit.spacing * pow(Float(count), 0.4)
        let yaw = self.seed.next() * 2 * .pi
        for _ in 0..<count {
            let p = self.seed.around(home, radius)
            let y = middle.y + self.seed.between(-0.3, 0.3) * radius
            let way = ahead(yaw + self.seed.between(-0.3, 0.3))
            fish.append(
                Fish(
                    place: V3(p.x, min(-0.1, max(y, bed + habit.clearance)), p.y),
                    velocity: V3(way.x, 0, way.y) * habit.cruise * habit.length, yaw: yaw,
                    phase: self.seed.next() * 6.3, scale: self.seed.between(0.78, 1.12),
                    shade: self.seed.between(0.85, 1.12)))
        }
    }

    var pushes: [WakeField.Push] { ripples.pushes }

    var creatures: [Creature] {
        fish.map {
            Creature(
                id: $0.id, kind: habit.kind, model: habit.model, position: $0.place,
                attitude: bodyAttitude(yaw: $0.yaw, pitch: $0.pitch, roll: $0.roll), scale: $0.scale,
                look: SIMD2($0.shade, 0),
                gesture: .fish(SwimGesture(phase: $0.phase, strength: $0.strength, bend: $0.bend, fins: $0.fins)))
        }
    }

    func update(_ dt: Float, _ around: Surroundings) {
        let dt = min(dt, 0.05)
        ripples.update(dt)
        patience -= dt
        if patience < 0 { chooseGoal(around) }
        let desired = habit.spacing * habit.length
        let places = fish.map(\.place)
        let speeds = fish.map(\.velocity)
        let calm = habit.cruise * habit.length * pace
        var sum = V3.zero
        for i in fish.indices {
            if fish[i].airborne {
                fall(i, dt)
                sum += fish[i].place
                continue
            }
            var pull = V3.zero
            var part = V3.zero
            var match = V3.zero
            var near: Float = 0
            for j in places.indices where j != i {
                let d = places[j] - places[i]
                let gap = length(d)
                guard gap < desired * 4, gap > 1e-4 else { continue }
                if gap < desired { part -= d / gap * (desired - gap) / desired }
                pull += d
                match += speeds[j]
                near += 1
            }
            var want = V3.zero
            if near > 0 {
                want += pull / near * 0.9 + (match / near - speeds[i]) * 1.6
            }
            want += part * calm * 5
            let away = goal - places[i]
            want += away / max(1, length(away)) * calm * 1.6
            steerClear(i, &want, around)
            swim(i, want, calm, dt, around)
            sum += fish[i].place
        }
        middle = sum / Float(max(1, fish.count))
        maybeRise(dt, around)
    }

    private func chooseGoal(_ around: Surroundings) {
        patience = seed.between(6, 18)
        pace = seed.chance(habit.idle) ? 0.12 : seed.between(0.7, 1.4)
        for _ in 0..<8 {
            let p = seed.around(home, habit.roam)
            let bed = around.lake.height(p.x, p.y)
            guard -bed > habit.depth.lowerBound + habit.clearance else { continue }
            let low = max(-habit.depth.upperBound, bed + habit.clearance)
            let y =
                habit.kind == .burbot
                ? low : seed.between(max(low, middle.y - 1), min(-habit.depth.lowerBound, middle.y + 1))
            goal = V3(p.x, y, p.y)
            return
        }
    }

    /// Keep off the bed, the surface and the hull, and bolt from a blade.
    private func steerClear(_ i: Int, _ want: inout V3, _ around: Surroundings) {
        let p = fish[i].place
        let bed = around.lake.height(p.x, p.z) + habit.clearance
        let push = habit.cruise * habit.length * 6
        if p.y < bed + habit.length * 0.4 { want.y += (bed + habit.length * 0.4 - p.y) / habit.length * push }
        if p.y > -habit.depth.lowerBound, fish[i].rise <= 0 { want.y -= (p.y + habit.depth.lowerBound) * push * 2 }
        let hull = around.hull(p.x, p.z)
        let berth = 1.1 + 0.8 * length(around.kayakVelocity)
        let deep = max(0, -p.y - 0.15)
        if hull.distance < berth, deep < 2.2 {
            let force = (1 - hull.distance / berth) * (1 - deep / 2.2)
            want += V3(hull.away.x, -0.45, hull.away.y) * force * push * 4
            fish[i].fright = max(fish[i].fright, force * 0.5)
        }
        for splash in around.splashes {
            let d = p - V3(splash.x, 0, splash.z)
            let gap = length(d)
            let reach = 1.2 + 2.2 * splash.w
            if gap < reach {
                fish[i].fright = max(fish[i].fright, splash.w * (1 - gap / reach))
                want += (d / max(gap, 0.05) + V3(0, -0.4, 0)) * push * 9 * splash.w
            }
        }
    }

    private func swim(_ i: Int, _ want: V3, _ calm: Float, _ dt: Float, _ around: Surroundings) {
        let size = habit.length * fish[i].scale
        var v = fish[i].velocity + want * dt * (1.2 + 6 * fish[i].fright)
        let most = calm * 1.5 + (habit.burst * size - calm) * fish[i].fright + (fish[i].rise > 0 ? size * 2.5 : 0)
        let speed = length(v)
        let cruising = max(calm * 0.6, speed, fish[i].rise > 0 ? size * 2 : 0)
        v *= min(most, cruising) / max(speed, 1e-4)
        // Fish keep nearly level unless they flee or go up for a fly.
        let steep = (fish[i].rise > 0 ? 0.8 : 0.16 + 0.5 * min(1, fish[i].fright)) * length(SIMD2(v.x, v.z)) + 0.01
        v.y = min(max(v.y, -steep), steep)
        // A fish goes where it points, so its course turns only as fast as its body.
        let limit: Float = 2.2 + 9 * fish[i].fright
        let turn = angleDelta(heading(SIMD2(v.x, v.z)) - fish[i].yaw)
        let rate = min(limit, max(-limit, turn * 5))
        fish[i].yaw += rate * dt
        let flat = length(SIMD2(v.x, v.z))
        let way = ahead(fish[i].yaw)
        fish[i].velocity = V3(way.x * flat, v.y, way.y * flat)
        fish[i].place += fish[i].velocity * dt
        let bed = around.lake.height(fish[i].place.x, fish[i].place.z) + habit.clearance * 0.5
        fish[i].place.y = max(bed, fish[i].place.y)
        if fish[i].rise <= 0 { fish[i].place.y = min(-size * 0.25, fish[i].place.y) }
        let bodies = length(fish[i].velocity) / size
        // Tail beats keep the Strouhal number near 0.3 for a tail that sweeps a fifth of the length.
        fish[i].phase += (1.5 * bodies + 0.35) * 2 * .pi * dt
        follow(&fish[i].strength, min(1.25, 0.22 + bodies * 0.42), 6, dt)
        follow(&fish[i].bend, min(0.55, max(-0.55, rate * 0.16)), 7, dt)
        follow(&fish[i].fins, bodies < 0.7 ? 0.95 : 0.12, 3, dt)
        follow(&fish[i].pitch, atan2(v.y, max(flat, size * 0.4)) * 0.8, 5, dt)
        follow(&fish[i].roll, rate * 0.10, 4, dt)
        fish[i].fright *= exp(-dt * 2.2)
    }

    /// Now and then one takes a fly from the surface, more often towards evening. Trout and whitefish may leap.
    private func maybeRise(_ dt: Float, _ around: Surroundings) {
        for i in fish.indices where fish[i].rise > 0 {
            fish[i].rise -= dt
            fish[i].velocity.y = max(fish[i].velocity.y, habit.length * 2.2)
            guard fish[i].place.y > -0.05 else { continue }
            let p = fish[i].place
            let leaps = habit.length > 0.3 && seed.chance(0.3)
            ripples.drop(p.x, p.z, radius: 0.05 + habit.length * 0.22, strength: leaps ? 0.5 : 0.22)
            fish[i].rise = 0
            fish[i].airborne = leaps
            let way = ahead(fish[i].yaw)
            fish[i].velocity =
                leaps ? V3(way.x * 1.3, seed.between(2.2, 3.2), way.y * 1.3) : V3(way.x, -1, way.y) * habit.length
        }
        guard habit.kind != .pike, habit.kind != .burbot, middle.y > -3.2 else { return }
        let evening = 1 + 4 * max(0, 1 - around.sunHeight * 3)
        guard seed.chance(dt * 0.035 * evening), !fish.isEmpty else { return }
        fish[seed.pick(0...(fish.count - 1))].rise = 7
    }

    private func fall(_ i: Int, _ dt: Float) {
        fish[i].velocity.y -= 9.81 * dt
        fish[i].place += fish[i].velocity * dt
        fish[i].phase += 28 * dt
        fish[i].roll += 3.2 * dt
        fish[i].pitch = atan2(fish[i].velocity.y, 1.3)
        guard fish[i].place.y < -0.1, fish[i].velocity.y < 0 else { return }
        ripples.drop(fish[i].place.x, fish[i].place.z, radius: 0.16, strength: 1.3)
        fish[i].airborne = false
        fish[i].velocity.y = -0.6
        fish[i].roll = 0
        fish[i].fright = 0.7
    }
}
