/// What the player set for the lake, whatever the weather brings.
struct LakeRules: Equatable {
    /// Share of the wind.
    var wind: Float = 1
    /// Share of the waves' height.
    var waves: Float = 1
    /// Metres a second towards Interlaken, where the lake runs out.
    var current: Float = 0
    /// Share of the animals that are about.
    var wildlife: Float = 1
    /// Share of the other boats and people.
    var company: Float = 1

    /// From the middle of the lake towards its western end.
    static let outflow = SIMD2<Float>(-0.887, 0.462)
}
