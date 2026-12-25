import EngineCore
import Foundation
import simd

/// Where the listener is and which way they face.
struct Listener {
    var place = V3.zero
    var right = V3(1, 0, 0)
    var forward = V3(0, 0, -1)
}

extension Listener {
    init(_ eye: Eye, turn: Float) {
        let right = cross(eye.forward, eye.up)
        let yaw = simd_quatf(angle: turn, axis: eye.up)
        self.init(
            place: eye.position,
            right: yaw.act(length_squared(right) > 1e-6 ? normalize(right) : [1, 0, 0]),
            forward: yaw.act(eye.forward))
    }
}

/// Puts one mono sound in space for two ears: distance, air, the delay between the ears, the shadow of
/// the head (Brown and Duda, "A structural model for binaural sound synthesis", 1998) and duller sound from behind.
struct Ears {
    private static let headRadius: Float = 0.0875
    private static let soundSpeed: Float = 343
    private static let size = 64

    private struct Ear {
        var gain: Float = 0
        var delay: Float = 0
        var zero: Float = 1
        var input: Float = 0
        var output: Float = 0
    }

    private let line = samples(Ears.size)
    private var head = 0
    private var ears = (Ear(), Ear())
    private var airOne = Smooth()
    private var airTwo = Smooth()
    private var air: Float = 1
    private var settled = false

    func free() { line.deallocate() }

    mutating func reset() {
        settled = false
        ears = (Ear(), Ear())
        airOne = Smooth()
        airTwo = Smooth()
        line.update(repeating: 0, count: Self.size)
    }

    /// Hertz where the air has taken 3 dB, from ISO 9613 at 18 degrees and 60 percent humidity.
    static func airCutoff(_ distance: Float) -> Float { min(20000, 640 * pow(max(1, distance) / 1000, -0.74)) }

    private static func aim(_ sine: Float, _ level: Float) -> Ear {
        // Angle between the source and the axis of this ear.
        let angle = acos(min(1, max(-1, sine)))
        let path = headRadius / soundSpeed
        var ear = Ear()
        ear.delay =
            (angle < .pi / 2 ? -cos(angle) * path : (angle - .pi / 2) * path) * soundRate + path * soundRate
        ear.zero = 1.05 + 0.95 * cos(angle * 180 / 150)
        ear.gain = level
        return ear
    }

    /// Adds `input` to both ears. `near` is the distance of full level and `falloff` its power law.
    mutating func render(
        _ input: Samples, _ left: Samples, _ right: Samples, count: Int, place: V3, listener: Listener,
        near: Float, falloff: Float, spread: Float
    ) {
        let offset = place - listener.place
        let distance = max(0.05, length(offset))
        let level = pow(near / max(near, distance), falloff)
        // Sounds inside arm's length and wide sounds surround the head.
        let focus = (1 - spread) * min(1, distance / 0.6)
        let sine = dot(offset, listener.right) / distance * focus
        let ahead = dot(offset, listener.forward) / distance
        let next = (Self.aim(-sine, level), Self.aim(sine, level))
        let behind = max(0, -ahead) * focus
        let cutoff = Self.airCutoff(distance) * 1.55 * (1 - 0.62 * behind)
        let nextAir = Smooth.share(min(cutoff, 20000))
        if !settled {
            settled = true
            ears = next
            air = nextAir
        }
        let share = 1 / Float(count)
        // The head's shadow as a first-order shelf, by the bilinear transform.
        let corner = Self.soundSpeed / Self.headRadius / soundRate
        let pole = (corner - 1) / (corner + 1)
        let scale = 1 / (corner + 1)
        var (l, r) = ears
        let stepL = (
            (next.0.gain - l.gain) * share, (next.0.delay - l.delay) * share, (next.0.zero - l.zero) * share
        )
        let stepR = (
            (next.1.gain - r.gain) * share, (next.1.delay - r.delay) * share, (next.1.zero - r.zero) * share
        )
        let stepAir = (nextAir - air) * share
        let mask = Self.size - 1

        func hear(_ ear: inout Ear, _ step: (Float, Float, Float), _ head: Int) -> Float {
            ear.gain += step.0
            ear.delay += step.1
            ear.zero += step.2
            let whole = Int(ear.delay)
            let part = ear.delay - Float(whole)
            let a = line[(head - whole) & mask]
            let b = line[(head - whole - 1) & mask]
            let x = a + (b - a) * part
            let y = scale * ((corner + ear.zero) * x + (corner - ear.zero) * ear.input) - pole * ear.output
            ear.input = x
            ear.output = y
            return y * ear.gain
        }

        for n in 0..<count {
            air += stepAir
            head = (head + 1) & mask
            line[head] = airTwo.pass(airOne.pass(input[n], air), air)
            left[n] += hear(&l, stepL, head)
            right[n] += hear(&r, stepR, head)
        }
        ears = (l, r)
    }
}
