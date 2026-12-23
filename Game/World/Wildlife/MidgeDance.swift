import EngineCore
import simd

/// A column of midges that dances over the water's edge on still, warm evenings.
final class MidgeDance: Band {
    let middle: V3
    let range: Float = 60
    let creatures: [Creature] = []
    let pushes: [WakeField.Push] = []
    /// Share of them on the wing.
    private var share: Float = 0

    init(at place: V3) { middle = place }

    var swarms: [V4] { share > 0.02 ? [V4(middle, share)] : [] }

    func update(_ dt: Float, _ around: Surroundings) {
        let low = 1 - simd_smoothstep(0.35, 0.75, around.sunHeight)
        let light = simd_smoothstep(-0.12, 0.02, around.sunHeight)
        let still = 1 - simd_smoothstep(3, 6, length(around.wind))
        share = low * light * still * (1 - min(1, around.rain * 3))
    }
}
