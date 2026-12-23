/// Reproducible sequence for simulation and procedural content.
public struct Seed {
    private var value: UInt32
    public init(value: UInt32) { self.value = value }
    public mutating func next() -> Float {
        value = 1664525 &* value &+ 1013904223
        return Float(value) / 4294967296
    }
}
