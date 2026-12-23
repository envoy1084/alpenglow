/// Converts variable frame durations to whole steps without losing the remainder.
/// Advance the simulation once per returned step. Use `fraction` for interpolation.
public struct FixedStep: Codable {
    private let hertz: Double
    private var remainder: Double = 0
    public let seconds: Float
    public var fraction: Float { Float(remainder) }

    public func valid(hertz expected: Int) -> Bool {
        hertz == Double(expected) && seconds == 1 / Float(expected) && (0..<1).contains(remainder)
    }

    public init(hertz: Int) {
        precondition(hertz > 0)
        self.hertz = Double(hertz)
        seconds = 1 / Float(hertz)
    }

    public mutating func advance(_ elapsed: Float) -> Int {
        precondition(elapsed.isFinite && elapsed >= 0)
        remainder += Double(elapsed) * hertz
        let count = Int(remainder)
        remainder -= Double(count)
        return count
    }
}
