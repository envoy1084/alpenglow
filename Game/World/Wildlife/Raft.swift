import EngineCore
import Foundation
import simd

/// Birds that swim together: a hen with her ducklings, a pair of grebes, a few coots, two swans.
final class Raft: Shy {
    private enum Act {
        case swim, rest, dabble, preen, sleep, stretch, dive, run, fly, land
    }

    private struct Bird {
        let id = Tag.next()
        let member: Member
        /// Its place in the group, ahead and right of the first bird.
        let post: SIMD2<Float>
        var place: SIMD2<Float>
        var yaw: Float
        var speed: Float = 0
        var act = Act.swim
        var clock: Float = 0
        var step: Float = 0
        /// Depth under the surface while it dives.
        var depth: Float = 0
        var tilt = SIMD2<Float>.zero
        var height: Float = 0
        var pose = BirdGesture()
        var glance = SIMD2<Float>.zero
        var flight: Flight?
        var landing = SIMD2<Float>.zero
        var print: Float = 0
        let scale: Float
        /// Keeps its small movements out of step with the others.
        let phase: Float
    }

    private let home: SIMD2<Float>
    private var birds: [Bird] = []
    private var goal: SIMD2<Float>
    private var patience: Float = 0
    private var seed: Seed
    private var ripples = Ripples()
    private var calling = 0
    private var dayOfYear: Float = 0
    /// Seconds until all of them dive.
    private var untilDive: Float?

    private var active: ArraySlice<Bird> {
        switch birds.last?.member.kind {
        case .sawbillChick where !(140...206).contains(dayOfYear): birds.prefix(1)
        case .duckling where !(106...243).contains(dayOfYear): birds.prefix(1)
        default: birds[...]
        }
    }
    private(set) var middle: V3
    let range: Float = 230

    init(_ members: [Member], at home: SIMD2<Float>, seed: Seed) {
        self.home = home
        self.seed = seed
        goal = home
        middle = V3(home.x, 0, home.y)
        let yaw = self.seed.next() * 2 * .pi
        for (i, member) in members.enumerated() {
            let gap = member.habit.length
            // Ducklings string out in twos and threes behind the hen. Grown birds keep more room.
            let post: SIMD2<Float>
            if i == 0 {
                post = .zero
            } else if member.kind == .sawbillChick {
                post = SIMD2(-0.49 - Float(i - 1) * 0.24, self.seed.between(-0.04, 0.04))
            } else if member.kind == .duckling {
                post = SIMD2(-0.45 - Float((i - 1) / 2) * 0.24, self.seed.between(-0.22, 0.22))
            } else {
                post = SIMD2(-Float(i) * gap * self.seed.between(1, 2), self.seed.between(-3, 3) * gap)
            }
            let way = ahead(yaw)
            birds.append(
                Bird(
                    member: member, post: post,
                    place: home + way * post.x + SIMD2(-way.y, way.x) * post.y, yaw: yaw,
                    clock: self.seed.between(1, 8), step: self.seed.next() * 6,
                    scale: self.seed.between(0.94, 1.05), phase: self.seed.next() * 60))
        }
    }

    /// All of them are under water now, come up after some seconds and go down together after some more.
    func rise(after seconds: Float, dive: Float) {
        for i in birds.indices {
            (birds[i].act, birds[i].clock, birds[i].depth) = (.dive, seconds + Float(i) * 1.1, 1.2)
        }
        untilDive = dive
    }

    private func dive() {
        for i in birds.indices where birds[i].flight == nil {
            (birds[i].act, birds[i].clock) = (.dive, 10 + Float(i) * 2)
            ripples.drop(
                birds[i].place.x, birds[i].place.y, radius: birds[i].member.habit.length * 0.28, strength: 0.4)
        }
        untilDive = nil
    }

    /// Broods stay on the water, and grebes dive.
    var canFlee: Bool {
        birds.allSatisfy {
            $0.member.habit.length > 0.3 && $0.member.kind != .grebe && $0.flight == nil && $0.act != .dive
        }
    }

    func flee(from danger: SIMD2<Float>) {
        let away = heading(home - danger)
        for i in birds.indices {
            // One after the other they run over the water and lift off.
            (birds[i].act, birds[i].clock) = (.run, 1.9 + Float(i) * 0.35)
            birds[i].yaw += angleDelta(away + 0.5 - birds[i].yaw) * 0.85
        }
        calling = 1
    }

    var creatures: [Creature] {
        active.enumerated().map { index, bird in
            let plumage = bird.member.plumage(dayOfYear)
            var creature = Creature(
                id: bird.id, kind: bird.member.kind, model: plumage, position: .zero,
                attitude: simd_quatf(angle: 0, axis: [0, 1, 0]), scale: bird.scale, gesture: .bird(bird.pose))
            creature.calling = calling == index + 1
            if let flight = bird.flight, bird.act == .fly || bird.act == .land {
                creature.position = flight.place
                creature.attitude = flight.attitude * simd_quatf(angle: bird.tilt.y, axis: [1, 0, 0])
            } else {
                creature.position = V3(
                    bird.place.x, bird.height - bird.depth - bird.member.habit.sits, bird.place.y)
                creature.attitude = bodyAttitude(yaw: bird.yaw, pitch: bird.tilt.y, roll: bird.tilt.x)
            }
            return creature
        }
    }

    /// Breast and stern of a moving bird lift and drop the water a little, which makes its narrow wake.
    var pushes: [WakeField.Push] {
        ripples.pushes
            + active.flatMap { bird -> [WakeField.Push] in
                guard bird.flight == nil, bird.act != .run, bird.depth < 0.1, bird.speed > 0.08 else { return [] }
                let way = ahead(bird.yaw)
                let half = bird.member.habit.length * 0.28
                let force = bird.speed * min(1.2, bird.member.habit.length * 2) * 0.35
                let radius = max(0.07, bird.member.habit.length * 0.16)
                return [(1, force), (-1, -force)].map { end, rate in
                    let p = bird.place + way * half * Float(end)
                    return WakeField.Push(place: V4(p.x, p.y, radius, 0), force: V4(rate, 0, 0, 0))
                }
            }
    }

    func update(_ dt: Float, _ around: Surroundings) {
        let dt = min(dt, 0.05)
        ripples.update(dt)
        dayOfYear = around.dayOfYear
        untilDive = untilDive.map { $0 - dt }
        if let untilDive, untilDive < 0 { dive() }
        patience -= dt
        if patience < 0 {
            patience = seed.between(9, 26)
            for _ in 0..<8 {
                let p = seed.around(home, 22)
                if around.lake.height(p.x, p.y) < -0.5 { goal = p; break }
            }
            calling = seed.chance(0.4) ? seed.pick(1...active.count) : 0
        } else if patience < 7 {
            calling = 0
        }
        var sum = SIMD2<Float>.zero
        for i in active.indices {
            if birds[i].flight != nil { fly(i, dt, around) } else { float(i, dt, around) }
            sum += birds[i].place
        }
        middle = V3(sum.x, 0, sum.y) / Float(active.count)
    }

    // On the water

    private func float(_ i: Int, _ dt: Float, _ around: Surroundings) {
        let habit = birds[i].member.habit
        var bird = birds[i]
        bird.clock -= dt
        let hull = around.hull(bird.place.x, bird.place.y)
        let closing = around.closing(bird.place.x, bird.place.y)
        let worried =
            hull.distance < habit.wary + closing * 2.5 && (closing > 0.15 || hull.distance < habit.wary * 0.5)
        if hull.distance < habit.alarm + closing * 0.8, closing > 0.5 || hull.distance < habit.alarm * 0.5 {
            escape(&bird, hull.away)
        } else if bird.clock < 0 {
            next(&bird, worried)
        }
        // First birds head for the goal, the rest for their post beside them.
        let lead = birds[0]
        let way = ahead(lead.yaw)
        let post = i == 0 ? goal : lead.place + way * bird.post.x + SIMD2(-way.y, way.x) * bird.post.y
        var course = post - bird.place
        let gap = length(course)
        var pace: Float = 0
        switch bird.act {
        case .swim, .run:
            let approach: Float = i == 0 ? 1.5 : bird.member.kind == .sawbillChick ? 0.16 : 0.35
            pace = habit.cruise * min(1.7, gap / approach)
        case .dive: pace = 0.9
        default: pace = i > 0 && gap > 1.6 + habit.length * 2 ? habit.cruise : 0
        }
        if worried {
            course = hull.away * 6 + course * 0.12
            pace = habit.haste
            if [.rest, .sleep, .preen, .dabble, .stretch].contains(bird.act) {
                (bird.act, bird.clock) = (.swim, 3)
            }
        }
        // Banks stop it.
        let ahead_ = bird.place + ahead(bird.yaw) * (0.6 + habit.length)
        if around.lake.height(ahead_.x, ahead_.y) > -0.12 {
            let shore = around.lake.normal(bird.place.x, bird.place.y)
            course = SIMD2(shore.x, shore.z) * 20 + course * 0.2
        }
        for j in active.indices where j != i && birds[j].flight == nil {
            let d = bird.place - birds[j].place
            let room = (habit.length + birds[j].member.habit.length) * 0.55
            let near = length(d)
            if near < room, near > 1e-3 { bird.place += d / near * (room - near) * min(1, dt * 3) }
        }
        if bird.act == .run {
            pace = 6.5 * (1 - max(0, bird.clock) / 1.9) + 1.2
            course = ahead(bird.yaw)
        }
        follow(&bird.speed, pace, bird.act == .run ? 3 : 1.6, dt)
        if bird.speed > 0.03 {
            let turn = angleDelta(heading(course) - bird.yaw)
            bird.yaw += min(1.5, max(-1.5, turn * 1.6)) * dt * min(1, 0.3 + bird.speed)
        }
        bird.place += ahead(bird.yaw) * bird.speed * dt
        ride(&bird, dt, around)
        pose(&bird, dt, around, worried)
        if bird.act == .run {
            // Feet slap the lake left and right.
            bird.print -= dt
            if bird.print < 0 {
                bird.print = 0.13
                let side = sin(bird.step) > 0 ? Float(0.07) : -0.07
                let p = bird.place + SIMD2(-ahead(bird.yaw).y, ahead(bird.yaw).x) * side
                ripples.drop(p.x, p.y, radius: 0.09, strength: 0.42)
            }
            if bird.clock < 0.05 { takeOff(&bird) }
        }
        birds[i] = bird
    }

    /// The lake lifts and tilts it, less so for a short bird on a long wave.
    private func ride(_ bird: inout Bird, _ dt: Float, _ around: Surroundings) {
        let water = around.swell.surface(bird.place.x, bird.place.y)
        let way = ahead(bird.yaw)
        bird.place += SIMD2(water.flow.x, water.flow.z) * dt
        follow(&bird.height, water.height, 12, dt)
        var pitch = dot(water.slope, way)
        let roll = -dot(water.slope, SIMD2(-way.y, way.x)) + sin(bird.step * 0.5) * 0.02 * min(1, bird.speed * 2)
        if bird.act == .run { pitch += 0.30 }
        if bird.act == .dive { pitch -= bird.clock > 0.8 ? 0.5 : -0.4 }
        if bird.act == .dabble, bird.member.kind == .mallard || bird.member.kind == .swan { pitch -= 0.10 }
        follow(&bird.tilt.x, roll, 8, dt)
        follow(&bird.tilt.y, pitch, 8, dt)
        let bed = around.lake.height(bird.place.x, bird.place.y)
        let down: Float = bird.act == .dive ? min(1.4, max(0, -bed - 0.18)) : bird.act == .run ? -0.05 : 0
        let before = bird.depth
        follow(&bird.depth, down, bird.act == .dive ? 1.5 : 2.6, dt)
        if before > 0.12, bird.depth <= 0.12 {
            ripples.drop(bird.place.x, bird.place.y, radius: bird.member.habit.length * 0.3, strength: 0.35)
        }
    }

    private func next(_ bird: inout Bird, _ worried: Bool) {
        let habit = bird.member.habit
        let roll = seed.next()
        if bird.act == .dive || worried || bird.member.kind == .sawbillChick {
            (bird.act, bird.clock) = (.swim, seed.between(4, 9))
        } else if habit.dives, roll < 0.30 {
            (bird.act, bird.clock) = (.dive, seed.between(7, 16))
            ripples.drop(bird.place.x, bird.place.y, radius: habit.length * 0.28, strength: 0.4)
        } else if habit.dabbles, roll < (bird.member.kind == .duckling ? 0.14 : 0.35) {
            (bird.act, bird.clock) = (.dabble, seed.between(2, 5))
        } else if roll < 0.40, habit.length > 0.3 {
            (bird.act, bird.clock) = (.stretch, seed.between(1.3, 2.2))
        } else if roll < 0.50, bird.member.kind != .duckling {
            (bird.act, bird.clock) = (.preen, seed.between(4, 9))
        } else if roll < 0.58, bird.member.kind != .duckling {
            (bird.act, bird.clock) = (.sleep, seed.between(12, 30))
        } else if roll < 0.70 {
            (bird.act, bird.clock) = (.rest, seed.between(3, 8))
        } else {
            (bird.act, bird.clock) = (.swim, seed.between(6, 18))
        }
        bird.glance = [seed.between(-1.1, 1.1), seed.between(-0.15, 0.25)]
    }

    private func escape(_ bird: inout Bird, _ away: SIMD2<Float>) {
        guard bird.act != .dive, bird.act != .run else { return }
        if bird.member.habit.dives, !bird.member.habit.flies || seed.chance(0.5) {
            (bird.act, bird.clock) = (.dive, seed.between(9, 16))
            ripples.drop(bird.place.x, bird.place.y, radius: 0.14, strength: 0.6)
        } else if bird.member.habit.flies {
            (bird.act, bird.clock) = (.run, 1.9)
            bird.yaw += angleDelta(heading(away) - bird.yaw) * 0.6
        }
    }

    private func pose(_ bird: inout Bird, _ dt: Float, _ around: Surroundings, _ worried: Bool) {
        let haste = bird.speed / max(0.1, bird.member.habit.cruise)
        // Small birds paddle faster.
        let rate = (bird.speed > 0.03 ? 1.1 + haste * 0.8 : 0.15) * sqrt(0.5 / bird.member.habit.length)
        bird.step += rate * 2 * .pi * dt
        let t = around.time + bird.phase
        follow(
            &bird.pose.reach,
            bird.act == .dabble
                ? (bird.member.kind == .duckling ? 0.45 : 0.8) + 0.12 * sin(t * 7) : bird.act == .preen ? 0.32 : 0,
            3.5,
            dt)
        follow(&bird.pose.tuck, bird.act == .sleep ? 1 : 0, 1.5, dt)
        follow(&bird.pose.stretch, bird.act == .run ? 0.75 : bird.act == .dive ? 0.8 : worried ? -0.10 : 0, 4, dt)
        follow(&bird.pose.stride, bird.speed > 0.03 ? min(0.9, 0.35 + haste * 0.25) : 0.08, 3, dt)
        follow(
            &bird.pose.gape, calling > 0 && birds[calling - 1].id == bird.id && sin(t * 9) > 0.3 ? 0.25 : 0, 20, dt
        )
        var glance = bird.glance
        if bird.act == .preen { glance = [1.5 + 0.2 * sin(t * 5), -0.7 + 0.25 * sin(t * 8)] }
        if bird.act == .sleep || bird.act == .dabble || bird.act == .run || bird.act == .dive { glance = .zero }
        if worried { glance = [0, 0.1] }
        follow(&bird.pose.glance.x, glance.x, 4, dt)
        follow(&bird.pose.glance.y, glance.y, 4, dt)
        bird.pose.step = bird.step
        // A slow wag now and then settles the tail.
        bird.pose.tail = 0.06 * sin(t * 0.7) + (sin(t * 0.31) > 0.96 ? 0.2 * sin(t * 24) : 0)
        let spreading = bird.act == .stretch
        follow(&bird.pose.open, bird.act == .run || spreading ? 1 : 0, spreading ? 5 : 9, dt)
        bird.pose.swing = bird.act == .run ? 0.75 : 0
        bird.pose.beat += bird.member.habit.wings.beat * 2 * .pi * dt
        follow(&bird.pose.raise, spreading ? 0.85 : 0.2, 6, dt)
        follow(&bird.pose.sweep, spreading ? 0.43 : 0, 6, dt)
    }

    // In the air

    private func takeOff(_ bird: inout Bird) {
        var flight = Flight(
            place: V3(bird.place.x, bird.height + 0.12, bird.place.y), yaw: bird.yaw, speed: max(6, bird.speed))
        flight.beat = bird.pose.beat
        bird.flight = flight
        bird.act = .fly
        bird.clock = seed.between(14, 30)
        bird.depth = 0
        // Come down well away from where the danger was.
        let way = ahead(bird.yaw)
        bird.landing = home + SIMD2(-way.y, way.x) * (seed.chance(0.5) ? 45 : -45) + way * 40
    }

    private func fly(_ i: Int, _ dt: Float, _ around: Surroundings) {
        var bird = birds[i]
        guard var flight = bird.flight else { return }
        let habit = bird.member.habit.wings
        bird.clock -= dt
        let water = around.swell.surface(flight.place.x, flight.place.z).height
        let spot = around.lake.height(bird.landing.x, bird.landing.y) < -0.8 ? bird.landing : home
        let away = distance(SIMD2(flight.place.x, flight.place.z), spot)
        if bird.act == .fly {
            let circling = bird.clock > 0
            let a = around.time * 0.2 + bird.phase
            let goal = circling ? V3(home.x + cos(a) * 70, 14, home.y + sin(a) * 70) : V3(spot.x, 1.5, spot.y)
            flight.fly(dt, to: goal, habit, seed: &seed)
            flight.place.y = max(
                flight.place.y, max(around.lake.height(flight.place.x, flight.place.z), water) + 0.35)
            if !circling, away < 26, flight.place.y < 5 { bird.act = .land }
            bird.pose = flight.gesture(habit)
            follow(&bird.tilt.y, 0, 3, dt)
        } else {
            // Brake: body up, feet forward, then ski to a stop.
            flight.fly(dt, to: V3(spot.x, 0, spot.y), habit, seed: &seed, speed: 3.6)
            let gesture = flight.gesture(habit)
            bird.pose = gesture
            bird.pose.trail = -0.7
            bird.pose.swing = habit.swing * 0.9
            bird.pose.stretch = 0.3
            follow(&bird.tilt.y, 0.42, 3, dt)
            flight.place.y = max(water + 0.02, flight.place.y - dt * 1.1)
            if flight.place.y < water + 0.10 {
                bird.print -= dt
                if bird.print < 0 {
                    bird.print = 0.05
                    ripples.drop(flight.place.x, flight.place.z, radius: 0.12, strength: 0.6)
                }
                flight.speed -= dt * 9
                if flight.speed < 1.6 {
                    bird.flight = nil
                    (bird.act, bird.clock) = (.swim, 8)
                    (bird.yaw, bird.speed) = (flight.yaw, 1.4)
                    bird.height = flight.place.y
                    bird.place = SIMD2(flight.place.x, flight.place.z)
                    birds[i] = bird
                    return
                }
            }
        }
        bird.flight = flight
        bird.place = SIMD2(flight.place.x, flight.place.z)
        birds[i] = bird
    }
}
