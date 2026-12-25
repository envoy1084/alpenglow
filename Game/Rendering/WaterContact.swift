import EngineCore
import Foundation
import simd

/// What the boat and the blades do to the lake this frame: pushes, whirls, drops and bubbles.
final class WaterContact {
    private(set) var pushes: [WakeField.Push] = []
    private(set) var swirls: [WakeField.Swirl] = []
    private(set) var spouts: [SprayRenderer.Spout] = []
    private(set) var deck = DeckWater()

    private struct Whirl {
        var place: SIMD2<Float>
        var drift: SIMD2<Float>
        var circulation: Float
        var age: Float = 0
    }

    private struct Blade {
        var depth: Float = -1
        /// Seconds since it left the water, and how much water it carried out.
        var out: Float = 99
        /// Speed of its face through the water while it pulled.
        var slip = SIMD2<Float>.zero
        var pull: Float = 0
    }

    private var bladeHalf = (length: Float(0.23), width: Float(0.085))
    private var whirls: [Whirl] = []
    private var blades = [Blade(), Blade()]
    private var bowWet = false
    /// Parts of a drop owed to later frames.
    private var owed: [Float] = [Float](repeating: 0, count: 10 + DeckWater.stations)

    private func drops(_ rate: Float, _ dt: Float, _ line: Int) -> Int {
        owed[line] += rate * dt
        let whole = Int(owed[line])
        owed[line] -= Float(whole)
        return whole
    }

    func update(
        _ dt: Float, _ kayak: Kayak, _ swell: Swell, _ body: Body, animals: [WakeField.Push],
        others: [WakeField.Push], rain: Float
    ) {
        pushes = []
        spouts = []
        guard dt > 0 else { return }
        pushes = animals + others
        for animal in animals { spatter(animal, dt) }
        let shape = kayak.outfit.paddle.blade
        bladeHalf = (shape.span / 2, shape.width / 2)
        for side in Side.allCases { blade(side, dt, kayak) }
        fling(dt, kayak, body)
        bow(dt, kayak, swell)
        deck.rain(rain, dt: dt)
        deck.update(dt, kayak, swell)
        for station in 0..<DeckWater.stations { pour(station, dt, kayak) }
        pump(dt, kayak, swell)
        tumble(dt, kayak, swell)
        whirls = whirls.compactMap { whirl in
            var whirl = whirl
            whirl.age += dt
            whirl.place += whirl.drift * exp(-whirl.age * 0.5) * dt
            return whirl.age < 9 ? whirl : nil
        }
        // The core spreads by turbulent mixing while the spin dies.
        swirls = whirls.map {
            let core = sqrt(0.0011 + 0.0006 * $0.age)
            let spin = $0.circulation * exp(-$0.age / 3.2) * min(1, $0.age * 5)
            return WakeField.Swirl(place: V4($0.place.x, $0.place.y, core, spin))
        }
    }

    private func blade(_ side: Side, _ dt: Float, _ kayak: Kayak) {
        let i = side.rawValue
        let pose = kayak.paddler.pose
        let depth = kayak.bladeDepth[i]
        let before = blades[i].depth
        blades[i].depth = depth
        blades[i].out += dt
        let middle = kayak.point(kayak.blade(side))
        let motion = kayak.bladeSpeed[i]
        let along = kayak.attitude.act(pose.axis) * side.sign
        let across = kayak.attitude.act(cross(pose.face, pose.axis))
        let tip = middle + along * bladeHalf.length
        let speed = length(motion)
        guard before > -0.9 || depth > -0.9 else { return }

        if depth > -0.05 {
            // The blade piles water up ahead of itself and leaves a hollow behind.
            let near = exp(-max(0, depth) * 5)
            pushes.append(
                WakeField.Push(
                    place: V4(middle.x, middle.z, 0.12, 0),
                    force: V4(
                        -motion.y * 0.12 * near, motion.x * 0.75 * near, motion.z * 0.75 * near,
                        max(0, speed - 0.35) * near * 7)))
            let pull = length(kayak.bladeForce[i]) / 150
            if depth > 0.02 {
                blades[i].slip += (SIMD2(motion.x, motion.z) - blades[i].slip) * min(1, dt * 8)
                blades[i].pull = max(blades[i].pull * exp(-dt), pull)
                let count = drops(min(2, pull) * 170, dt, i)
                if count > 0 {
                    let edge = across * bladeHalf.width
                    spouts.append(
                        .init(
                            .bubble, from: middle - edge - along * 0.1, to: middle + edge + along * 0.15,
                            count: count, speed: motion * 0.4, scatter: 0.18, radius: 0.0005...0.0022, life: 2.2))
                }
            }
        }
        let entry = Float(-0.10)
        if before < entry, depth >= entry, motion.y < -0.25 { splashIn(middle, tip, across, motion) }
        let exit = Float(0.02)
        if before > exit, depth <= exit, blades[i].pull > 0.12 {
            leaveWhirls(i, middle)
            liftOut(i, middle, tip, across, motion)
        }
        drip(i, tip, middle, across, motion, along, dt)
    }

    /// A leaping fish and the feet of a duck that takes off throw drops while they break the surface.
    private func spatter(_ push: WakeField.Push, _ dt: Float) {
        let strength = -push.force.x / 2
        guard strength > 0.3 else { return }
        let place = V3(push.place.x, 0.02, push.place.y)
        let across = V3(push.place.z, 0, push.place.z * 0.6)
        spouts.append(
            .init(
                .droplet, from: place - across, to: place + across,
                count: Int((min(1.4, strength) * 2600 * dt).rounded(.up)), speed: V3(0, 0.7 + strength * 1.1, 0),
                scatter: 0.7, radius: 0.0012...0.0046))
    }

    private func splashIn(_ middle: V3, _ tip: V3, _ across: V3, _ motion: V3) {
        let hard = min(3, length(motion))
        let edge = across * bladeHalf.width
        let place = V3(tip.x, max(tip.y, 0.0) + 0.01, tip.z)
        let up = V3(motion.x * 0.15, 0.45 + hard * 0.34, motion.z * 0.15)
        spouts.append(
            .init(
                .droplet, from: place - edge, to: place + edge, count: Int(70 * hard), speed: up, scatter: 0.65,
                radius: 0.0007...0.0030))
        spouts.append(
            .init(
                .sheet, from: place - edge * 0.7, to: place + edge * 0.7, count: Int(3 * hard), speed: up * 0.8,
                scatter: 0.3, radius: 0.012...0.028, life: 0.16))
    }

    /// The edges of a pulling blade roll the water up into two whirls that turn against each other.
    private func leaveWhirls(_ i: Int, _ middle: V3) {
        let slip = blades[i].slip
        let speed = length(slip)
        guard speed > 0.15 else { return }
        let way = slip / speed
        let side = SIMD2(-way.y, way.x)
        let spin = min(0.16, 0.05 + speed * 0.075)
        for sign in [Float(1), -1] {
            whirls.append(
                Whirl(
                    place: SIMD2(middle.x, middle.z) - way * 0.05 + side * sign * 0.10,
                    drift: way * spin / (2 * .pi * 0.2) * 1.4, circulation: spin * sign * (sign > 0 ? 1 : 0.8)))
        }
        if whirls.count > 12 { whirls.removeFirst(whirls.count - 12) }
    }

    private func liftOut(_ i: Int, _ middle: V3, _ tip: V3, _ across: V3, _ motion: V3) {
        blades[i].out = 0
        let edge = across * bladeHalf.width
        let throwing = motion * 0.62 + V3(0, 0.35, 0)
        let hard = min(1.6, 0.5 + blades[i].pull * 0.6)
        blades[i].pull = 0
        spouts.append(
            .init(
                .sheet, from: tip - edge, to: middle + edge, count: Int(9 * hard), speed: throwing, scatter: 0.16,
                radius: 0.012...0.034, life: 0.26))
        spouts.append(
            .init(
                .droplet, from: tip - edge, to: middle + edge, count: Int(260 * hard), speed: throwing,
                scatter: 0.42, radius: 0.0007...0.0030))
    }

    /// Water runs down to the lowest edge and falls: a string at first, then single drops.
    private func drip(
        _ i: Int, _ tip: V3, _ middle: V3, _ across: V3, _ motion: V3, _ along: V3, _ dt: Float
    ) {
        let out = blades[i].out
        guard out < 3.5, blades[i].depth < 0 else { return }
        let low = across * (across.y > 0 ? -1 : 1) * bladeHalf.width
        let flat = 1 - abs(along.y)
        let lowest = along.y < 0 ? tip : middle - along * 0.2
        // What the scoop lifted pours off in a few strings before it comes down to single drops.
        for (place, share) in [(Float(0.06), Float(1)), (0.30, 0.8), (0.62, 0.55)] where out < 0.6 {
            let lip = mix(lowest, middle, t: place * (0.35 + 0.9 * flat)) + low * (0.5 + 0.5 * flat)
            let edge = along * 0.006
            spouts.append(
                .init(
                    .droplet, from: lip - edge, to: lip + edge, count: Int(1100 * share * exp(-out / 0.17) * dt),
                    speed: motion * 0.95, scatter: 0.03, radius: 0.0012...0.0034))
        }
        let count = drops(800 * exp(-out / 0.22) + 130 * exp(-out / 1.2), dt, 2 + i)
        guard count > 0 else { return }
        spouts.append(
            .init(
                .droplet, from: lowest + low * 0.4, to: mix(lowest, middle, t: 0.3 + 0.6 * flat) + low,
                count: count,
                speed: motion * 0.95, scatter: 0.05, radius: 0.0015...0.0034))
    }

    /// Drops fly off the edges of a blade that is shaken.
    private func fling(_ dt: Float, _ kayak: Kayak, _ body: Body) {
        guard let blade = body.shaken else { return }
        let middle = kayak.point(blade.middle)
        let (along, across) = (kayak.attitude.act(blade.along), kayak.attitude.act(blade.across))
        let end = along * bladeHalf.length
        for (line, sign) in [(8, Float(1)), (9, -1)] {
            let edge = middle + across * bladeHalf.width * sign
            let count = drops(1500 * blade.share, dt, line)
            guard count > 0 else { continue }
            spouts.append(
                .init(
                    .droplet, from: edge - end * 0.6, to: edge + end, count: count,
                    speed: across * sign * 1.1 + along * 0.7 + V3(0, 0.35, 0) + kayak.pointVelocity(blade.middle),
                    scatter: 0.55, radius: 0.0010...0.0032))
        }
    }

    /// A pump throws half a litre over the side on each pull, one pull a second.
    private func pump(_ dt: Float, _ kayak: Kayak, _ swell: Swell) {
        guard kayak.bilge.isPumping else { return }
        let stroke = kayak.bilge.stroke
        // The outlet sits in the deck beside the knee.
        let outlet = V3(0.27, 0.285, -0.42)
        let spout = kayak.point(outlet)
        let speed = kayak.attitude.act([1.9, 1.5, -0.2]) + kayak.pointVelocity(outlet)
        let pull: Float = 0.55
        if stroke < pull {
            spouts.append(
                .init(
                    .stream, from: spout, to: spout + speed * dt, count: 16, speed: speed, scatter: 0,
                    radius: 0.0055...0.0055, life: 2))
        }
        // What lands now left a flight ago.
        let drop = max(0, spout.y - swell.surface(spout.x, spout.z).height)
        let flight = (speed.y + sqrt(speed.y * speed.y + 2 * 9.81 * drop)) / 9.81
        guard stroke > flight, stroke < flight + pull else { return }
        var place = spout + speed * flight
        place.y = swell.surface(place.x, place.z).height + 0.006
        pushes.append(WakeField.Push(place: V4(place.x, place.z, 0.055, 0), force: V4(-1.2, 0, 0, 2.2)))
        let edge = V3(0.018, 0, 0)
        spouts.append(
            .init(
                .droplet, from: place - edge, to: place + edge, count: drops(700, dt, 6),
                speed: V3(speed.x * 0.12, 0.8, speed.z * 0.12), scatter: 0.5, radius: 0.0006...0.0026))
    }

    /// A deck and a trunk that turn over drag air down with them. It comes back up as bubbles and froth.
    private func tumble(_ dt: Float, _ kayak: Kayak, _ swell: Swell) {
        let churn = min(3, abs(kayak.spin.z)) * min(1, kayak.under * 3)
        guard churn > 0.25 else { return }
        let top = kayak.point([0, 0.45, 0])
        let surface = swell.surface(top.x, top.z).height
        pushes.append(
            WakeField.Push(place: V4(top.x, top.z, 0.35, 0), force: V4(0.05 * churn, 0, 0, churn * 1.6)))
        guard top.y < surface else { return }
        let count = drops(churn * 1100, dt, 5), clouds = drops(churn * 60, dt, 7)
        for z in [Float(-0.7), 0.1] {
            spouts.append(
                .init(
                    .bubble, from: kayak.point([-0.3, 0.1, z]), to: kayak.point([0.3, 0.75, z + 0.6]),
                    count: count / 2, speed: kayak.pointVelocity([0, 0.4, z]) * 0.4, scatter: 0.4,
                    radius: 0.0012...0.009, life: 3.2))
            spouts.append(
                .init(
                    .plume, from: kayak.point([-0.3, 0.1, z]), to: kayak.point([0.3, 0.75, z + 0.6]),
                    count: clouds, speed: kayak.pointVelocity([0, 0.4, z]) * 0.4, scatter: 0.25,
                    radius: 0.04...0.13, life: 2.4))
        }
    }

    /// The sheet on the deck falls off both gunwales as torn water and drops.
    private func pour(_ station: Int, _ dt: Float, _ kayak: Kayak) {
        let film = deck.film[station]
        guard film > 0.0015 else { return }
        let count = drops(film * 9000, dt, 10 + station)
        guard count > 0 else { return }
        let z = DeckWater.place(station).z
        let half = 0.29 * pow(max(0, 1 - z * z / 4.2), 0.6)
        for side in [Float(-1), 1] {
            let from = kayak.point([side * half, Deck.top(half * 0.6, z) - 0.02, z - DeckWater.spacing / 2])
            let to = kayak.point([side * half, Deck.top(half * 0.6, z) - 0.02, z + DeckWater.spacing / 2])
            let speed =
                kayak.attitude.act([side * 0.35, 0, 0]) + kayak.pointVelocity([side * half, 0.2, z]) * 0.6
            spouts.append(
                .init(
                    .droplet, from: from, to: to, count: count, speed: speed, scatter: 0.10,
                    radius: 0.0008...0.0030))
            if film > 0.005 {
                spouts.append(
                    .init(
                        .sheet, from: from, to: to, count: 1 + count / 8, speed: speed, scatter: 0.08,
                        radius: 0.010...0.024, life: 0.24))
            }
        }
    }

    private func bow(_ dt: Float, _ kayak: Kayak, _ swell: Swell) {
        let local = V3(0, -0.02, -1.78)
        let place = kayak.point(local)
        let surface = swell.surface(place.x, place.z)
        let depth = surface.height - place.y
        let speed = max(0, kayak.speed)
        let ahead = kayak.forward
        let right = normalize(V3(-ahead.z, 0, ahead.x))
        let line = V3(place.x, surface.height, place.z)
        // Water climbs the stem by its stagnation height and rolls off to both sides.
        if depth > -0.12, speed > 0.5 {
            // The shoulders behind it keep pushing the water aside, at a sprint until it folds over.
            let lift = min(0.35, max(0, speed - 1.5) * 0.45)
            for (back, out, share) in [
                (Float(-0.02), Float(0.05), Float(1)), (0.22, 0.11, lift), (0.42, 0.17, 0.42),
            ] {
                for side in [Float(-1), 1] {
                    let at = line - ahead * back + right * side * out
                    pushes.append(
                        WakeField.Push(
                            place: V4(at.x, at.z, 0.10, 0),
                            force: V4(
                                speed * speed * 0.30 * share, right.x * side * speed * 0.2,
                                right.z * side * speed * 0.2,
                                max(0, speed - 0.9) * 13 * share)))
                }
            }
        }
        let fall = (surface.flow.y - kayak.pointVelocity(local).y) + max(0, speed - 1.9) * 0.4
        let wet = depth > -0.02
        if wet, !bowWet, fall > 0.28 {
            for side in [Float(-1), 1] {
                let throwing = right * side * (0.5 + fall) + ahead * speed * 0.7 + V3(0, 0.5 + fall * 1.1, 0)
                let from = line + right * side * 0.04
                spouts.append(
                    .init(
                        .droplet, from: from, to: from - ahead * 0.35 + right * side * 0.08,
                        count: Int(110 * min(1.5, fall)), speed: throwing, scatter: 0.5, radius: 0.0007...0.0030))
                spouts.append(
                    .init(
                        .sheet, from: from, to: from - ahead * 0.3 + right * side * 0.07,
                        count: Int(14 * min(1.5, fall)), speed: throwing * 0.8, scatter: 0.2,
                        radius: 0.015...0.04, life: 0.3))
            }
        }
        bowWet = wet
        let count = drops(max(0, speed - 1.2) * 320, dt, 4)
        if count > 0 {
            for side in [Float(-1), 1] {
                let from = line - ahead * 0.02 + right * side * 0.03
                spouts.append(
                    .init(
                        .droplet, from: from, to: from - ahead * 0.2 + right * side * 0.05, count: count,
                        speed: right * side * 0.4 + ahead * speed * 0.6 + V3(0, 0.45, 0), scatter: 0.25,
                        radius: 0.0005...0.0018))
            }
        }
    }

    /// Drops thrown this frame that could reach a lens there, as a share of a good soaking.
    func reaching(_ eye: V3) -> Float {
        spouts.reduce(0) { $0 + $1.reach(eye) }
    }
}

/// How wet the front of the lens is.
struct LensFilm {
    private(set) var wet: Float = 0
    private var under = false

    /// Bare eyes have no glass for drops to stand on. They only swim for a moment after a dive.
    mutating func update(
        _ dt: Float, eye: V3, naked: Bool, _ swell: Swell, _ contact: WaterContact, rain: Float
    ) {
        let below = eye.y < 1.6 && swell.surface(eye.x, eye.z).height > eye.y
        if under, !below { wet = 1 }
        under = below
        wet = below ? 0 : min(1, wet * exp(-dt / 3.2) + (naked ? 0 : contact.reaching(eye)))
        if !naked, !below { wet = max(wet, rain * 0.35) }
    }
}
