import EngineCore
import Foundation
import simd

/// What the animals can sense in this step.
struct Surroundings {
    let lake: LakeSurvey
    let swell: Swell
    let time: Float
    let dayOfYear: Float
    /// Sine of the sun's height.
    let sun: V3
    var sunHeight: Float { sun.y }
    let wind: SIMD2<Float>
    let rain: Float
    let kayak: V3
    let kayakAhead: SIMD2<Float>
    let kayakVelocity: SIMD2<Float>
    /// Middle and bow direction of every other small boat.
    let boats: [(place: SIMD2<Float>, ahead: SIMD2<Float>)]
    /// Blades that hit the water hard: place, and strength from 0 to 1.
    let splashes: [V4]

    /// Distance from the nearest hull, and the way out from it.
    func hull(_ x: Float, _ z: Float) -> (distance: Float, away: SIMD2<Float>) {
        var nearest = hull([x, z], from: [kayak.x, kayak.z], ahead: kayakAhead)
        for boat in boats {
            let other = hull([x, z], from: boat.place, ahead: boat.ahead)
            if other.distance < nearest.distance { nearest = other }
        }
        return nearest
    }

    private func hull(_ point: SIMD2<Float>, from middle: SIMD2<Float>, ahead: SIMD2<Float>) -> (
        distance: Float, away: SIMD2<Float>
    ) {
        let d = point - middle
        let along = min(2.1, max(-2.1, dot(d, ahead)))
        let off = d - ahead * along
        let distance = length(off)
        return (distance, distance > 1e-3 ? off / distance : SIMD2(ahead.y, -ahead.x))
    }

    /// How fast the kayak closes in on a place, in metres per second.
    func closing(_ x: Float, _ z: Float) -> Float {
        let d = SIMD2(x - kayak.x, z - kayak.z)
        return dot(kayakVelocity, d / max(0.1, length(d)))
    }
}

/// Animals that live together. One is simulated only while the player is near enough to notice it.
protocol Band: AnyObject {
    var middle: V3 { get }
    /// Metres at which it starts to live.
    var range: Float { get }
    var creatures: [Creature] { get }
    var pushes: [WakeField.Push] { get }
    /// Places where midges dance, with the share on the wing.
    var swarms: [V4] { get }
    func update(_ dt: Float, _ around: Surroundings)
}

extension Band {
    var swarms: [V4] { [] }
}

/// Birds that take off when something comes at them.
protocol Shy: Band {
    var canFlee: Bool { get }
    func flee(from danger: SIMD2<Float>)
}

/// Hands out numbers that keep each animal apart from every other.
enum Tag {
    private static var last = 0
    static func next() -> Int {
        last += 1
        return last
    }
}

/// Rings and splashes an animal leaves on the lake.
struct Ripples {
    private struct Drop {
        let place: SIMD2<Float>
        let radius: Float
        let strength: Float
        var age: Float = 0
    }

    private var drops: [Drop] = []

    /// A body of `radius` metres that enters or leaves the water at `strength` metres per second.
    mutating func drop(_ x: Float, _ z: Float, radius: Float, strength: Float) {
        drops.append(Drop(place: [x, z], radius: max(0.07, radius), strength: strength))
    }

    mutating func update(_ dt: Float) {
        for i in drops.indices { drops[i].age += dt }
        drops.removeAll { $0.age > 0.24 }
    }

    var pushes: [WakeField.Push] {
        drops.map { drop in
            // Down first. The hole closes by itself and throws a hump up, so it needs little help.
            let rate = drop.age < 0.12 ? -drop.strength : drop.strength * 0.3
            return WakeField.Push(
                place: V4(drop.place.x, drop.place.y, drop.radius, 0),
                force: V4(rate * 2, 0, 0, max(0, drop.strength - 0.15) * 6))
        }
    }
}

extension Seed {
    mutating func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * next() }
    mutating func chance(_ share: Float) -> Bool { next() < share }
    mutating func pick(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + min(range.count - 1, Int(next() * Float(range.count)))
    }
    /// A place in a round patch.
    mutating func around(_ centre: SIMD2<Float>, _ radius: Float) -> SIMD2<Float> {
        let a = next() * 2 * .pi
        return centre + SIMD2(cos(a), sin(a)) * radius * sqrt(next())
    }
}

/// Close in on a value at a rate that does not depend on the frame rate.
func follow(_ value: inout Float, _ goal: Float, _ rate: Float, _ dt: Float) {
    value += (goal - value) * (1 - exp(-rate * dt))
}
