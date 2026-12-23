import Foundation

/// Reads a long recording in short overlapping pieces from random places, so it never repeats.
struct Grains {
    private struct Grain {
        var place: Double = 0
        var pace: Double = 1
        var age = 0
        var length = 0
    }

    private var a = Grain()
    private var b = Grain()
    private var noise: Noise
    private let clip: Clip
    /// Samples in one grain.
    private let length: Int

    init(_ clip: Clip, seconds: Float, seed: UInt32) {
        self.clip = clip
        length = min(Int(seconds * soundRate), clip.count / 2)
        noise = Noise(seed)
    }

    private mutating func fresh(_ pace: Float, age: Int = 0) -> Grain {
        let speed = Double(pace * (1 + noise.bell() * 0.12))
        let size = Int(Float(length) * noise.between(0.7, 1.3))
        let room = max(1, Double(clip.count - 2) - Double(size) * speed)
        return Grain(place: Double(noise.unit()) * room, pace: speed, age: age, length: size)
    }

    private func read(_ grain: inout Grain) -> Float {
        let i = Int(grain.place)
        guard i + 1 < clip.count else {
            grain.age = grain.length
            return 0
        }
        let part = Float(grain.place - Double(i))
        let value = clip.data[i] + (clip.data[i + 1] - clip.data[i]) * part
        // Equal power, because two random pieces of a recording do not line up.
        let window = sin(.pi * Float(grain.age) / Float(grain.length))
        grain.place += grain.pace
        grain.age += 1
        return value * window
    }

    /// `pace` above 1 raises the pitch: smaller water, lighter rain.
    mutating func render(into output: Samples, count: Int, gain: Float, step: Float, pace: Float) {
        if a.length == 0 {
            a = fresh(pace)
            b = fresh(pace)
            b.age = b.length / 2
        }
        var level = gain
        for n in 0..<count {
            if a.age >= a.length { a = fresh(pace) }
            if b.age >= b.length { b = fresh(pace) }
            output[n] += (read(&a) + read(&b)) * level
            level += step
        }
    }
}
