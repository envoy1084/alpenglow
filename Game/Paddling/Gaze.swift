import EngineCore
import Foundation
import simd

/// Where the head points. It leads a turn a little, rides level over chop and gets there after the eyes.
struct Gaze {
    /// The head's turn from built to now, in kayak axes.
    var skull: simd_quatf {
        tilt * simd_quatf(angle: yaw.value, axis: [0, 1, 0]) * simd_quatf(angle: nod.value, axis: [1, 0, 0])
    }
    /// What the eyes have yet to turn by before the head has caught up: to the left and up.
    var lead: SIMD2<Float> { goal - SIMD2(yaw.value, nod.value) }

    private var goal = SIMD2<Float>.zero
    private var (yaw, nod) = (Follow(0), Follow(0))
    private var tilt = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    mutating func update(_ dt: Float, _ kayak: Kayak, _ habits: Habits) {
        let course = kayak.spin.y * 0.75 + kayak.paddler.glance
        // A turn of the boat takes the eyes off everything else.
        let free = max(0, 1 - abs(course) * 3)
        goal = SIMD2(course, 0) + habits.gaze * free
        goal = simd_clamp(goal, [-0.95, -0.35], [0.95, 0.30])
        yaw.pull(to: goal.x, speed: 6.5, dt)
        nod.pull(to: goal.y, speed: 6.5, dt)
        let bow = kayak.forward
        let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        let heading = simd_quatf(angle: -atan2(bow.x, -bow.z), axis: [0, 1, 0])
        tilt = simd_slerp(tilt, simd_slerp(still, kayak.attitude.inverse * heading, 0.7), min(1, dt * 8))
    }
}
