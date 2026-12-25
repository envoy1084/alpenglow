import Foundation

/// The hollow, short echo inside a timber boathouse over water: eight delays that feed each other.
final class Room {
    private let lengths: [Int]
    private let share: Float
    private var feedback = SIMD8<Float>.zero
    private var decay: Float = 0
    private var leftInTail = 0
    private let lines: [Samples]
    private let damping: UnsafeMutablePointer<Smooth>
    private var head = 0
    private var wet: Float = 0

    init(outdoors: Bool = false) {
        lengths =
            outdoors
            ? [1747, 2111, 2437, 2851, 3163, 3529, 3863, 4159] : [617, 743, 881, 1013, 1187, 1361, 1523, 1709]
        share = Smooth.share(outdoors ? 1700 : 3800)
        lines = lengths.map { samples($0) }
        damping = .allocate(capacity: 8)
        damping.initialize(repeating: Smooth(), count: 8)
    }

    deinit {
        lines.forEach { $0.deallocate() }
        damping.deallocate()
    }

    /// Only loud attacks feed the valley. Allow the last return to die before skipping the network.
    func tail(_ send: Samples, _ left: Samples, _ right: Samples, seconds: Float, count: Int) {
        if seconds > 0 {
            leftInTail = Int((seconds + 0.2) * soundRate)
        }
        guard leftInTail > 0 else { return }
        leftInTail -= count
        render(left, right, amount: 0.03981, count: count, send: send, seconds: seconds > 0 ? seconds : decay)
    }

    /// `amount` 0 is the open lake, 1 the middle of the shed.
    func render(
        _ left: Samples, _ right: Samples, amount: Float, count: Int, send: Samples? = nil, seconds: Float = 0.5
    ) {
        guard amount > 0.001 || wet > 0.001 else { return }
        let step = (amount - wet) / Float(count) * min(1, Float(count) / 2400)
        if decay != seconds {
            decay = seconds
            for k in lengths.indices { feedback[k] = pow(0.001, Float(lengths[k]) / (seconds * soundRate)) }
        }
        for n in 0..<count {
            wet += step
            var sum: Float = 0
            var a: Float = 0
            var b: Float = 0
            var out: (Float, Float, Float, Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0, 0, 0, 0)
            withUnsafeMutablePointer(to: &out) {
                $0.withMemoryRebound(to: Float.self, capacity: 8) { out in
                    for k in 0..<8 {
                        let size = lengths[k]
                        out[k] = damping[k].pass(lines[k][head % size], share) * feedback[k]
                        sum += out[k]
                    }
                    let mono = send?[n] ?? ((left[n] + right[n]) * 0.35)
                    for k in 0..<8 {
                        lines[k][head % lengths[k]] = mono + out[k] - sum * 0.25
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
