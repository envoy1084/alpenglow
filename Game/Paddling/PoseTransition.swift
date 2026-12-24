import EngineCore
import simd

/// Joins two motions without a jump. What the paddle was doing when the plan changed is kept as an offset
/// from the new plan, with its speed, and fades out along a quintic.
struct PoseTransition {
    private struct Offset {
        var place = V3.zero
        var rate = V3.zero

        func at(_ u: Float, _ seconds: Float) -> V3 {
            let u3 = u * u * u
            let u4 = u3 * u
            let u5 = u4 * u
            return place * (1 - 10 * u3 + 15 * u4 - 6 * u5) + rate * seconds * (u - 6 * u3 + 8 * u4 - 3 * u5)
        }
    }

    private var centre = Offset()
    private var turn = Offset()
    /// Trunk turn, then grip shift.
    private var body = Offset()
    private var clear: Float = 0
    /// On its way to a new place across the boat, so the blades only slice.
    private(set) var far = false
    private var long = false
    private var clock: Float = 1
    private var seconds: Float = 1

    private static func vector(_ q: simd_quatf) -> V3 {
        let short = q.real < 0 ? simd_quatf(vector: -q.vector) : q
        let sine = length(short.imag)
        return sine < 1e-6 ? short.imag * 2 : short.imag * (2 * atan2(sine, short.real) / sine)
    }

    private static func turn(_ v: V3) -> simd_quatf {
        let angle = length(v)
        return angle < 1e-6 ? simd_quatf(real: 1, imag: .zero) : simd_quatf(angle: angle, axis: v / angle)
    }

    /// `shown` and `shownBefore` are the last two poses on screen, `plan` and `planNext` the first two of the new motion.
    mutating func begin(
        shown: Hold.Shape, shownBefore: Hold.Shape, plan: Hold.Shape, planNext: Hold.Shape, dt: Float,
        seconds: Float, linked: Bool = false
    ) {
        let gap = Self.vector(shown.paddle.rotation * plan.paddle.rotation.inverse)
        let step = planNext.paddle.rotation * plan.paddle.rotation.inverse
        // A frame ago. The rate of a rotation vector is not the angular velocity, so take the difference itself.
        var gapBefore = Self.vector(shownBefore.paddle.rotation * (step.inverse * plan.paddle.rotation).inverse)
        // Past half a circle the short way round changes sides.
        if dot(gap, gapBefore) < 0, length(gapBefore) > 2 { gapBefore -= normalize(gapBefore) * 2 * .pi }
        centre = Offset(
            place: shown.paddle.centre - plan.paddle.centre,
            rate: (shown.paddle.centre - shownBefore.paddle.centre - planNext.paddle.centre + plan.paddle.centre)
                / dt)
        turn = Offset(place: gap, rate: (gap - gapBefore) / dt)
        body = Offset(
            place: V3(shown.trunk - plan.trunk, shown.paddle.gripShift - plan.paddle.gripShift, 0),
            rate: V3(shown.trunk - shownBefore.trunk - planNext.trunk + plan.trunk, 0, 0) / dt)
        // Long way round: lift the shaft over the deck instead of through it.
        clear = min(0.16, max(0, length(turn.place) - 0.8) * 0.14)
        // Arms carry a blade across the boat at about three metres a second, no faster.
        let way = max(length(centre.place), length(turn.place) * PaddlePose.bladeReach)
        self.seconds = max(seconds, way * (linked ? 0.4 : 0.55))
        far = way > 0.75
        long = far
        clock = 0
    }

    mutating func advance(_ dt: Float) {
        clock = min(1, clock + dt / seconds)
        if clock > 0.8 { far = false }
    }

    /// 0 at both ends, 1 half way.
    private var hump: Float { clock * clock * (1 - clock) * (1 - clock) * 16 }

    /// How fast the new motion may run while the paddle is still on a long way to it.
    var pace: Float { long ? 1 - 0.9 * hump : 1 }

    func apply(_ plan: Hold.Shape) -> Hold.Shape {
        guard clock < 1 else { return plan }
        let rotation = Self.turn(turn.at(clock, seconds)) * plan.paddle.rotation
        let rest = body.at(clock, seconds)
        let straight = PaddlePose(
            centre: plan.paddle.centre + centre.at(clock, seconds) + V3(0, clear * hump, 0),
            axis: rotation.act([1, 0, 0]), face: rotation.act([0, 0, 1]),
            gripShift: plan.paddle.gripShift + rest.y)
        // From one side of the boat to the other the paddle comes home to the lap on its way, level and in front.
        let paddle = long ? straight.mixed(Hold.rest.paddle.moved([0, 0.10, 0]), 0.8 * hump) : straight
        return (paddle, plan.trunk + rest.x)
    }
}
