import EngineCore
import Foundation
import simd

/// What a camera that travels with the boat feels of its course: smooth, a moment late, with no jump at north.
struct CourseSense {
    private var course: Glide<SIMD2<Float>>?

    /// `speed` as in `Glide`. Returns the eased course and how fast it turns.
    mutating func update(_ dt: Float, _ now: Float, speed: Float) -> (course: Float, turning: Float) {
        var glide = course ?? Glide(SIMD2(now, 0))
        let goal = glide.value.x + angleDelta(now - glide.value.x)
        glide.pull(to: SIMD2(goal, 0), speed: speed, dt)
        course = glide
        return (glide.value.x, glide.rate.x)
    }
}

/// Follows behind like a drone on a long string. The horizon stays almost level.
struct ChaseCamera {
    static let millimetres: Float = 28

    private var sense = CourseSense()
    /// Height of the boat, pace, lead into a turn and bank.
    private var state: Glide<SIMD4<Float>>?
    private var boom = Boom()
    private var jolt = Jolt()
    private var hand = Handheld()

    /// `height` in metres lifts the camera on its string. `stiffness` 1 is the usual spring.
    mutating func update(
        _ dt: Float, _ subject: CameraSubject, look: SIMD2<Float>, distance: Float, height: Float = 0,
        stiffness: Float = 1, sway: Float
    ) -> Eye {
        let kayak = subject.kayak
        let (heading, turning) = sense.update(dt, subject.course, speed: 2.6 * stiffness)
        let goal = SIMD4(
            kayak.position.y, max(0, kayak.speed), min(0.2, max(-0.2, turning * 0.5)) * sway,
            min(0.03, max(-0.03, turning * 0.09)) * sway)
        var state = self.state ?? Glide(goal)
        // Chop rocks the boat, not the camera. It drops back when the boat picks up speed.
        state.pull(to: goal, speed: SIMD4(1.3, 1.1, 1.8, 1.4) * stiffness, dt)
        self.state = state
        let pivot = V3(kayak.position.x, state.value.x + 0.62, kayak.position.z)
        let away = distance + min(1.4, state.value.y * 0.4)
        let yaw = heading + look.x
        let lift = asin(min(0.9, max(-0.12, height / away)))
        let spot = boom.swing(dt, subject, about: pivot, yaw: yaw, pitch: -0.2 - lift + look.y, length: away)
        // Look past the boat, so it sits below the middle and the lake opens above it.
        let flat = normalize(V3(pivot.x - spot.x, 0, pivot.z - spot.z) + V3(0, 0, 1e-4))
        let over = min(1, max(0, 1 - abs(look.y) * 1.2))
        var eye = Eye(
            position: spot, forward: normalize(pivot + (flat * 2.6 + V3(0, 0.45, 0)) * over - spot),
            fov: LensSettings.angle(Self.millimetres))
        let right = normalize(cross(eye.forward, [0, 1, 0]))
        eye.forward = normalize(eye.forward + right * (state.value.z * max(0, cos(look.x))))
        eye.up = normalize(V3(0, 1, 0) + right * state.value.w)
        let shake = jolt.update(dt, velocity: kayak.attitude.act(kayak.velocity)) * sway
        eye.forward = normalize(eye.forward + shake * 0.18)
        Handheld.apply(hand.sway(dt, amount: 0.0022 * sway), to: &eye)
        return eye
    }
}

/// From a second boat that keeps pace abeam, on the side with more water.
struct BesideCamera {
    static let millimetres: Float = 40

    private var sense = CourseSense()
    private var height: Glide<SIMD2<Float>>?
    private var side: Float?
    private var boom = Boom()
    private var hand = Handheld()

    mutating func update(
        _ dt: Float, _ subject: CameraSubject, look: SIMD2<Float>, distance: Float, stiffness: Float = 1,
        sway: Float
    ) -> Eye {
        let kayak = subject.kayak
        let side = self.side ?? Self.openSide(subject)
        self.side = side
        let (heading, _) = sense.update(dt, subject.course, speed: 1.5 * stiffness)
        var height = self.height ?? Glide(SIMD2(kayak.position.y, 0))
        height.pull(to: SIMD2(kayak.position.y, max(0, kayak.speed)), speed: SIMD2(2, 0.8), dt)
        self.height = height
        let ahead = CameraSubject.direction(heading, 0)
        // The cameraman's boat is a little slower off the mark and a little ahead otherwise.
        let pivot =
            V3(kayak.position.x, height.value.x + 0.55, kayak.position.z) + ahead
            * (0.35 - height.rate.y * 0.7)
        let yaw = heading - side * 1.9 + look.x
        let spot = boom.swing(
            dt, subject, about: pivot, yaw: yaw, pitch: -0.06 + look.y, length: distance * 0.85, water: 0.45)
        var eye = Eye(
            position: spot, forward: normalize(pivot + V3(0, 0.1, 0) - spot),
            fov: LensSettings.angle(Self.millimetres))
        Handheld.apply(hand.sway(dt, amount: 0.0032 * sway), to: &eye)
        return eye
    }

    /// 1 is the right of the boat.
    private static func openSide(_ subject: CameraSubject) -> Float {
        func room(_ side: Float) -> Float {
            let way = CameraSubject.direction(subject.course + side * .pi / 2, 0)
            return subject.around.reach(subject.kayak.position + V3(0, 1, 0), way, limit: 60, radius: 0.5)
        }
        return room(1) > room(-1) ? 1 : -1
    }
}
