import EngineCore
import simd

/// Side planes through the two jambs. A reflected tree can be well above the screen, so leave the top open.
struct BoathouseOpening {
    private let left, right: V4
    private let eye: V3
    private let shut: Bool
    let shade: Float

    init?(eye: V3, doors: Float) {
        self.eye = eye
        let p = Boathouse.local(eye)
        guard abs(p.x) < 3.7, p.y > -8.2, p.y < 1.59, p.z > 0, p.z < 5 - abs(p.x) * 0.515 else { return nil }
        let jamb = Boathouse.right * (1.63 - p.y)
        left = V4(normalize(jamb + Boathouse.forward * (1.62 + p.x)), 0)
        right = V4(normalize(-jamb + Boathouse.forward * (1.62 - p.x)), 0)
        shut = doors == 0
        // Protect the view through the door as the meter turns towards the dark wood.
        let slip = 1 - simd_smoothstep(1.45, 2.6, abs(p.x))
        shade = 1 - slip * simd_smoothstep(0, 1.6, p.y)
    }

    func expose(_ frame: inout Frame) {
        frame.high.w = 1 - shade
        frame.right.w -= shade * (2.75 - 1.8 * simd_smoothstep(0.02, 0.28, frame.day.y))
    }

    func sees(_ point: V3, radius: Float) -> Bool {
        let offset = V4(point - eye, 1)
        return !shut && min(dot(left, offset), dot(right, offset)) >= -radius
    }

    /// The same for a place as the eye sees it. What lies in the house or under it always shows.
    func shows(_ offset: V3, reach: Float) -> Bool {
        length(SIMD2(offset.x, offset.z)) < reach + 14 || sees(eye + offset, radius: reach)
    }

    func swarms(_ centres: [V4]) -> [V4] {
        centres.filter { sees(simd_make_float3($0), radius: 2) }
    }

    func forest() -> (V4, V4, V4, V4) {
        let front = V4(Boathouse.forward, shut ? -50000 : 0)
        return (left, right, front, front)
    }
}
