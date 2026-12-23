import EngineCore
import Foundation
import simd

/// Follows behind like a drone on a long string. The horizon stays almost level.
struct ChaseCamera {
    private var heading: Float?
    private var height: Float = 0
    private var bank: Float = 0
    private var lift: Float?
    private var hand = Handheld()

    mutating func update(_ dt: Float, _ subject: CameraSubject, look: SIMD2<Float>, distance: Float, sway: Float)
        -> Eye
    {
        let kayak = subject.kayak
        let old = heading ?? subject.course
        let now = old + angleDelta(subject.course - old) * (1 - exp(-dt * 1.7))
        heading = now
        // Chop rocks the boat, not the camera.
        height += (kayak.position.y - height) * (1 - exp(-dt * 1.2))
        bank += (kayak.heel * 0.07 - bank) * (1 - exp(-dt * 2))
        let yaw = now + look.x
        let pitch = -0.17 + look.y
        let away = distance + min(1.2, max(0, kayak.speed) * 0.28)
        let aim = V3(kayak.position.x, height + 0.62, kayak.position.z) + CameraSubject.direction(now, 0) * 0.9
        let free = aim - CameraSubject.direction(yaw, pitch) * away
        let clear = subject.clear(free, seeing: aim)
        // Climb over a bank at once, sink back without hurry.
        let wanted = clear.y - free.y
        let before = lift ?? wanted
        let rise = before + (wanted - before) * (1 - exp(-dt * (wanted > before ? 9 : 1.4)))
        lift = rise
        var spot = free
        spot.y = max(free.y + rise, subject.floor(free.x, free.z, water: 0.2, ground: 0.4))
        var eye = Eye(position: spot, forward: normalize(aim - spot), fov: 46)
        eye.up = normalize(V3(0, 1, 0) + cross(eye.forward, [0, 1, 0]) * bank)
        Handheld.apply(hand.sway(dt, amount: 0.0022 * sway), to: &eye)
        return eye
    }
}

/// From the paddler's eyes.
struct SeatedCamera {
    private var bob: V3?

    mutating func update(_ dt: Float, _ kayak: Kayak, look: SIMD2<Float>) -> Eye {
        // The head stays level and calm while the hull moves under it.
        let trunk = kayak.paddler.trunk * .pi / 180
        let sway = V3(sin(kayak.paddler.lean * .pi / 180) * 0.62, 0, 0)
        let seat = V3(-sin(trunk) * 0.03, 0.80, 0.10 - 0.04 * cos(trunk)) + sway
        let old = bob ?? seat
        let head = old + (seat - old) * min(1, dt * 9)
        bob = head
        let course = simd_quatf(angle: -atan2(kayak.forward.x, -kayak.forward.z), axis: [0, 1, 0])
        let level = simd_slerp(kayak.attitude, course, 0.62)
        let yaw = look.x - trunk * 0.05
        let pitch = -0.13 + look.y
        return Eye(
            position: kayak.point(head), forward: level.act(CameraSubject.direction(yaw, pitch)),
            up: level.act([0, 1, 0]), fov: 62)
    }
}

/// Fixed to the foredeck, just above the water that the bow opens.
struct BowCamera {
    private var level: simd_quatf?

    mutating func update(_ dt: Float, _ subject: CameraSubject, look: SIMD2<Float>) -> Eye {
        let kayak = subject.kayak
        let course = simd_quatf(angle: -subject.course, axis: [0, 1, 0])
        let wanted = simd_slerp(kayak.attitude, course, 0.45)
        let now = simd_slerp(level ?? wanted, wanted, 1 - exp(-dt * 8))
        level = now
        var spot = kayak.point([0, 0.52, -1.02])
        spot.y = max(spot.y, subject.floor(spot.x, spot.z, water: 0.12, ground: 0.12))
        return Eye(
            position: spot, forward: now.act(CameraSubject.direction(look.x, -0.12 + look.y)),
            up: now.act([0, 1, 0]), fov: 64)
    }
}
