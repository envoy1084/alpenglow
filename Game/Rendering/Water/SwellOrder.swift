import EngineCore

/// The waves of the swell in the order of their whole turns across the tile along X, so that the GPU finds those
/// that share a place in the spectrum side by side. See `raiseSwell` in Shaders/Water/Waves.metal.
struct SwellOrder {
    /// Most turns that fit across the tile, and one more. Mirrors `swellTurns` in Shaders/Water/Waves.metal.
    private static let turns = 65

    /// Turns along X and Z, amplitude and phase. A wave that runs west is the same as one turned about.
    let waves: [V4]
    /// The first wave of each number of turns, and the end.
    let starts: [UInt16]

    init(_ packed: [V4]) {
        waves = packed.map { $0.x < 0 ? V4(-$0.x, -$0.y, $0.z, -$0.w) : $0 }.sorted { $0.x < $1.x }
        var starts = [UInt16](repeating: 0, count: Self.turns + 1)
        for wave in waves { starts[Int(wave.x) + 1] += 1 }
        for turns in 1...Self.turns { starts[turns] += starts[turns - 1] }
        self.starts = starts
    }
}
