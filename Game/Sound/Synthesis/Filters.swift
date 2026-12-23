import Foundation

/// Samples per second everywhere in the sound engine.
let soundRate: Float = 48000

typealias Samples = UnsafeMutablePointer<Float>

func samples(_ count: Int) -> Samples {
    let memory = Samples.allocate(capacity: count)
    memory.initialize(repeating: 0, count: count)
    return memory
}

/// White noise and dice for the audio thread. Seeded, so a render can be repeated.
struct Noise {
    private var state: UInt32
    init(_ seed: UInt32) { state = seed &* 2_654_435_761 | 1 }

    private mutating func step() -> UInt32 {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return state
    }

    /// From -1 to 1.
    mutating func white() -> Float { Float(Int32(bitPattern: step())) * 4.656_612_9e-10 }
    /// From 0 to 1, never 0.
    mutating func unit() -> Float { (Float(step() >> 8) + 1) * 5.960_464_5e-8 }
    mutating func between(_ low: Float, _ high: Float) -> Float { low + (high - low) * unit() }
    mutating func bell() -> Float { unit() + unit() + unit() - 1.5 }
}

/// First-order low pass.
struct Smooth {
    var value: Float = 0
    static func share(_ hertz: Float) -> Float { 1 - exp(-2 * .pi * min(hertz, soundRate * 0.45) / soundRate) }
    mutating func pass(_ input: Float, _ share: Float) -> Float {
        value += (input - value) * share
        return value
    }
}

/// State variable filter that stays stable while its centre moves (Zavalishin, trapezoidal).
struct Resonator {
    private var one: Float = 0
    private var two: Float = 0
    private var a1: Float = 0
    private var a2: Float = 0
    private var a3: Float = 0
    private var k: Float = 1

    mutating func tune(_ hertz: Float, width: Float) {
        let g = tan(.pi * min(hertz, soundRate * 0.45) / soundRate)
        k = width
        a1 = 1 / (1 + g * (g + k))
        a2 = g * a1
        a3 = g * a2
    }

    /// Band and low outputs.
    mutating func pass(_ input: Float) -> (band: Float, low: Float) {
        let v3 = input - two
        let v1 = a1 * one + a2 * v3
        let v2 = two + a2 * one + a3 * v3
        one = 2 * v1 - one
        two = 2 * v2 - two
        return (v1 * k, v2)
    }
}
