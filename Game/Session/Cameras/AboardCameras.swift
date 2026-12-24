import EngineCore
import Foundation
import simd

/// Turns of the hull that a head or a mount lets through.
private struct HullTilt {
    let pitch, roll: Float

    init(_ kayak: Kayak) {
        pitch = asin(min(1, max(-1, kayak.forward.y)))
        roll = atan2(kayak.attitude.act([1, 0, 0]).y, kayak.attitude.act([0, 1, 0]).y)
    }

    /// A small roll is held level. Past forty degrees nobody can, and upside down the world is too.
    func rollFelt(_ share: Float) -> Float { roll * mix(share, 1, t: simd_smoothstep(0.7, 1.4, abs(roll))) }
}

private func attitude(yaw: Float, pitch: Float, roll: Float) -> simd_quatf {
    simd_quatf(angle: -yaw, axis: [0, 1, 0]) * simd_quatf(angle: pitch, axis: [1, 0, 0])
        * simd_quatf(angle: roll, axis: [0, 0, 1])
}

/// From the paddler's eyes.
struct SeatedCamera {
    static let millimetres: Float = 18
    /// Looks a little down, so that the deck and the hands are in view.
    private static let ease: Float = -0.27
    /// How quickly the view follows the bow, as in `Glide`: while it swings with the strokes, and in a real turn.
    private static let following: (swing: Float, turn: Float) = (1.5, 2.2)

    private static let hips = V3(0, 0.08, 0.05)

    private var sense = CourseSense()
    private var course: Float?
    private var place: Glide<V3>?
    /// Lead into a turn, pitch and roll of the head, dip towards a brace.
    private var head: Glide<SIMD4<Float>>?
    private var jolt = Jolt()

    mutating func update(_ dt: Float, _ subject: CameraSubject, look: SIMD2<Float>, sway: Float) -> Eye {
        let kayak = subject.kayak
        let tilt = HullTilt(kayak)
        // Each stroke swings the bow a few degrees. The eyes stay on the course and leave that to the hull.
        let apart = abs(angleDelta(subject.course - (course ?? subject.course)))
        let pace = mix(Self.following.swing, Self.following.turn, t: simd_smoothstep(0.15, 0.6, apart))
        let (heading, turning) = sense.update(dt, subject.course, speed: pace)
        course = heading
        // Names of all braces end the same way, whatever strokes are added.
        let bracing = kayak.paddler.stroke.rawValue.hasSuffix("Brace") ? kayak.paddler.side.sign : 0
        let lead = min(0.3, max(-0.3, turning * 0.4)) * simd_smoothstep(0.1, 0.8, abs(turning))
        // Lying back over the rear deck turns the face to the sky, not into the chest.
        let back = max(0, atan2(subject.eyes.z - Self.hips.z, subject.eyes.y - Self.hips.y) - 0.15)
        let goal = SIMD4(
            lead * sway, tilt.pitch * 0.12 * sway + min(0.7, back * 0.8),
            tilt.rollFelt(0.14 * sway) - (lead * 0.10 + bracing * 0.05) * sway, bracing * sway)
        var head = self.head ?? Glide(goal)
        head.pull(to: goal, speed: SIMD4(2.6, 5, 6, 5), dt)
        self.head = head

        var place = self.place ?? Glide(subject.eyes)
        place.pull(to: subject.eyes, speed: 14, dt)
        self.place = place
        let turn = simd_quatf(angle: -heading, axis: [0, 1, 0])
        var spot = kayak.point(Self.clear(place.value, of: kayak.paddler.pose))
        spot += turn.act(V3(head.value.w * 0.03, -abs(head.value.w) * 0.02, 0))
        spot += jolt.update(dt, velocity: kayak.pointVelocity(subject.eyes)) * sway
        let gust = Self.gust(subject) * sway
        spot += V3(subject.wind.x, 0, subject.wind.y) * (gust * 0.0011)
        let view = attitude(
            yaw: heading + head.value.x + look.x, pitch: Self.ease + head.value.y + look.y, roll: head.value.z)
        let side = dot(CameraSubject.direction(heading + .pi / 2, 0), V3(subject.wind.x, 0, subject.wind.y))
        var eye = Eye(
            position: spot, forward: view.act([0, 0, -1]), up: view.act([0, 1, 0]),
            fov: LensSettings.angle(Self.millimetres))
        eye.naked = true
        Handheld.apply(V3(side * gust * 0.0004, 0, side * gust * 0.0008), to: &eye)
        return eye
    }

    /// The head gives way when a shaft or a blade comes across the face. In kayak axes.
    private static func clear(_ eyes: V3, of paddle: PaddlePose) -> V3 {
        let (left, right) = (paddle.blade(.left), paddle.blade(.right))
        let shaft = right - left
        let along = min(1.1, max(-0.1, dot(eyes - left, shaft) / length_squared(shaft)))
        let away = eyes - (left + shaft * along)
        // Blades are wider than the shaft.
        let room = mix(Float(0.17), 0.24, t: simd_smoothstep(0.32, 0.42, abs(along - 0.5)))
        let gap = length(away)
        guard gap < room else { return eyes }
        // One that passes right through the eyes pushes them back and up, so they never jump from side to side.
        return eyes + normalize(away + V3(0, 0.012, 0.035)) * (room - gap)
    }

    /// Strong wind comes in gusts that press on the head. Nothing below a fresh breeze.
    private static func gust(_ subject: CameraSubject) -> Float {
        let force = simd_smoothstep(4, 11, length(subject.wind))
        let t = subject.time
        return force * (sin(t * 0.83) + 0.6 * sin(t * 1.91 + 1) + 0.35 * sin(t * 4.3 + 2))
    }
}

/// Fixed to the foredeck, just above the water that the bow opens.
struct BowCamera {
    static let millimetres: Float = 19

    private var sense = CourseSense()
    /// Pitch and roll of the mount.
    private var mount: Glide<SIMD2<Float>>?
    private var jolt = Jolt()

    mutating func update(_ dt: Float, _ subject: CameraSubject, look: SIMD2<Float>, sway: Float) -> Eye {
        let kayak = subject.kayak
        let tilt = HullTilt(kayak)
        let (heading, _) = sense.update(dt, subject.course, speed: 4)
        // A damped mount takes most of the roll and lets the bow rise and fall.
        let goal = SIMD2(tilt.pitch * mix(0.15, 0.45, t: sway), tilt.rollFelt(mix(0.05, 0.3, t: sway)))
        var mount = self.mount ?? Glide(goal)
        mount.pull(to: goal, speed: 7, dt)
        self.mount = mount
        var spot =
            kayak.point([0, 0.52, -1.02]) + jolt.update(dt, velocity: kayak.pointVelocity([0, 0.5, -1])) * sway
        if !kayak.capsized { spot.y = max(spot.y, subject.floor(spot.x, spot.z, water: 0.12, ground: 0.12)) }
        let view = attitude(yaw: heading + look.x, pitch: -0.10 + mount.value.x + look.y, roll: mount.value.y)
        return Eye(
            position: spot, forward: view.act([0, 0, -1]), up: view.act([0, 1, 0]),
            fov: LensSettings.angle(Self.millimetres))
    }
}
