import EngineCore
import simd

/// Mirrors `Lane` in Shaders/Water/Lane.h.
struct Lane: BitwiseCopyable {
    private var points = (V4.zero, V4.zero, V4.zero, V4.zero)
    private var look = V4.zero
    private var round = V4.zero

    /// A strong wind leaves nothing of it.
    init(_ lane: CalmLane?, wind: Float) {
        guard let lane, lane.length > 8 else { return }
        let p = lane.points
        points = (
            V4(lowHalf: p[0], highHalf: p[1]), V4(lowHalf: p[2], highHalf: p[3]),
            V4(lowHalf: p[4], highHalf: p[5]), V4(lowHalf: p[6], highHalf: p[7])
        )
        let middle = (p.reduce(.zero, +)) / Float(p.count)
        let reach = p.map { simd_distance($0, middle) }.max() ?? 0
        look = V4(
            lane.length, 0.85 * lane.strength * (1 - simd_smoothstep(5, 9, wind)), simd_smoothstep(1.5, 6, wind), 0
        )
        round = V4(middle.x, middle.y, reach + 4, 0)
    }
}
