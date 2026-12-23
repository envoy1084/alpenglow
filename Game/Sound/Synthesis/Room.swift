import Foundation

/// The hollow, short echo inside a timber boathouse over water: eight delays that feed each other.
final class Room {
    private static let lengths = [617, 743, 881, 1013, 1187, 1361, 1523, 1709]
    private let lines: [Samples]
    private let damping: UnsafeMutablePointer<Smooth>
    private var head = 0
    private var wet: Float = 0

    init() {
        lines = Self.lengths.map { samples($0) }
        damping = .allocate(capacity: 8)
        damping.initialize(repeating: Smooth(), count: 8)
    }

    deinit {
        lines.forEach { $0.deallocate() }
        damping.deallocate()
    }

    /// `amount` 0 is the open lake, 1 the middle of the shed.
    func render(_ left: Samples, _ right: Samples, amount: Float, count: Int) {
        guard amount > 0.001 || wet > 0.001 else { return }
        let step = (amount - wet) / Float(count) * min(1, Float(count) / 2400)
        // 0.5 s to fall 60 dB, faster in the treble that planks and water soak up.
        let share = Smooth.share(3800)
        for n in 0..<count {
            wet += step
            var sum: Float = 0
            var a: Float = 0
            var b: Float = 0
            var out: (Float, Float, Float, Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0, 0, 0, 0)
            withUnsafeMutablePointer(to: &out) {
                $0.withMemoryRebound(to: Float.self, capacity: 8) { out in
                    for k in 0..<8 {
                        let size = Self.lengths[k]
                        let fade = pow(0.001, Float(size) / (0.5 * soundRate))
                        out[k] = damping[k].pass(lines[k][head % size], share) * fade
                        sum += out[k]
                    }
                    let mono = (left[n] + right[n]) * 0.35
                    for k in 0..<8 {
                        lines[k][head % Self.lengths[k]] = mono + out[k] - sum * 0.25
                        if k & 1 == 0 { a += out[k] } else { b += out[k] }
                    }
                }
            }
            head += 1
            left[n] += a * wet * 0.5
            right[n] += b * wet * 0.5
        }
    }
}
