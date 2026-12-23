import EngineCore
import simd

/// A round piece of the distant land that is drawn or left out as a whole.
struct SkylineBlock {
    let middle: SIMD2<Float>
    let reach: Float
    /// What it holds, in the list of its owner.
    let items: Range<Int>

    func isSeen(_ frame: Frame) -> Bool {
        let ahead = SIMD2(frame.forward.x, frame.forward.z)
        let offset = middle - SIMD2(frame.eye.x, frame.eye.z)
        let range = length(offset)
        guard range > reach else { return true }
        // A view bent far down or up takes in a wider part of the horizon.
        let half = atan(length(simd_make_float3(frame.right))) / max(0.1, length(ahead))
        let aside = acos(simd_clamp(dot(normalize(offset), normalize(ahead)), -1, 1))
        return aside < half * 1.15 + asin(reach / range)
    }
}
