import EngineCore
import simd

/// The spray deck between the rim and the waist: a stretched sheet that bounces when the boat drops or the knees push.
struct Sheet {
    /// Metres above where it is cut to lie.
    private(set) var rise: Float = 0
    /// Radians, down on the side the trunk leans to.
    private(set) var tilt: Float = 0
    private var speed: Float = 0
    private var fall: Float = 0
    private var trunk: Float = 0

    mutating func update(_ dt: Float, _ kayak: Kayak) {
        let step = min(dt, 1.0 / 60)
        guard step > 0 else { return }
        let drop = kayak.velocity.y
        let turn = kayak.paddler.trunk * .pi / 180
        let shock = min(30, max(-30, (drop - fall) / step))
        // The knee on the pulling side lifts the sheet as the trunk unwinds.
        let knees = 0.012 * min(1, abs(turn - trunk) / step * 0.35)
        (fall, trunk) = (drop, turn)
        speed += ((knees - rise) * 420 - speed * 7 - shock * 0.35) * step
        rise = min(0.022, max(-0.022, rise + speed * step))
        let lean = kayak.paddler.lean * .pi / 180
        tilt += (-lean * 0.12 + turn * 0.03 - tilt) * min(1, dt * 9)
    }
}
