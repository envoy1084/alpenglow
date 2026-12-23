import EngineCore
import Foundation
import simd

/// The blades: contact, the hollow gulp behind them, the pull, the slice out and every drop that falls off.
/// Everything comes from the depth, speed and force the physics gives each blade.
final class PaddleSound {
    private struct Blade {
        var emitter: Int
        var depth: Float = -1
        var wet = false
        var since: Float = 1
        /// Share of the water film still on the blade.
        var film: Float = 0
        var pour: Float = 0
        var speed: Float = 0
    }

    private let board: SoundBoard
    private var blades: [Blade]

    init(_ board: SoundBoard) throws {
        self.board = board
        let trickle = try board.library.first("Trickle")
        blades = [UInt32(11), 23].map {
            Blade(
                emitter: board.add(
                    Emitter(.water, near: 1.3, falloff: 0.5, recording: trickle, grain: 0.16, seed: $0)))
        }
    }

    func update(_ kayak: Kayak, _ dt: Float) {
        guard dt > 0 else { return }
        for side in Side.allCases { update(side, kayak, dt) }
    }

    private func update(_ side: Side, _ kayak: Kayak, _ dt: Float) {
        let i = side.rawValue
        var blade = blades[i]
        let speed = length(kayak.bladeSpeed[i])
        let tilt = abs(kayak.attitude.act(kayak.paddler.pose.axis).y)
        // Depth of the lowest edge, so contact comes when the tip meets the water and not when the middle does.
        let reach = (0.46 * tilt + 0.17 * (1 - tilt)) * 0.5
        let depth = kayak.bladeDepth[i] + reach
        let place = kayak.point(kayak.paddler.pose.blade(side))
        blade.since += dt
        // The moment within the frame when the edge crossed the surface.
        let crossing = dt * min(1, max(0, abs(blade.depth) / max(1e-4, abs(depth - blade.depth))))
        if !blade.wet, depth > 0, blade.since > 0.09 {
            blade.wet = true
            blade.since = 0
            enter(blade.emitter, speed: max(speed, blade.speed), flat: 1 - tilt, delay: crossing)
        } else if blade.wet, depth < 0, blade.since > 0.09 {
            blade.wet = false
            blade.since = 0
            blade.film = min(1, 0.55 + speed * 0.15)
            blade.pour = min(1, speed / 2.2)
            leave(blade.emitter, speed: speed, delay: crossing)
        }
        blade.depth = depth
        blade.speed = speed

        var texture = Texture(place: place)
        if blade.wet {
            pull(&texture, power: abs(dot(kayak.bladeForce[i], kayak.bladeSpeed[i])), speed: speed, depth: depth)
        } else {
            drain(&blade, &texture, place, height: -kayak.bladeDepth[i], dt)
        }
        board.textures[blade.emitter] = texture
        blades[i] = blade
    }

    private func enter(_ emitter: Int, speed: Float, flat: Float, delay: Float) {
        var dice = board.noise
        let force = min(1.3, pow(speed / 2.4, 1.3) * dice.between(0.85, 1.15))
        // A clean steep catch is a dark plip. A flat or fast one slaps.
        board.splash(
            emitter,
            Splash(
                strength: 0.10 + force * (0.26 + 0.35 * flat), length: 0.03 + 0.05 * force,
                tone: 1500 + 1300 * force + 900 * flat, spray: 3 + Int(force * 9)), delay: delay)
        // The pocket of air behind the blade closes a few hundredths later.
        for pocket in 0..<(force > 0.5 ? 2 : 1) {
            board.drip(
                emitter, radius: dice.between(8, 15) / Float(pocket + 1), level: 0.13 + 0.24 * force,
                delay: delay + dice.between(0.025, 0.07) * Float(pocket + 1))
        }
        board.noise = dice
    }

    private func pull(_ texture: inout Texture, power: Float, speed: Float, depth: Float) {
        let work = min(1.4, sqrt(power / 110))
        let bury = min(1, depth / 0.35)
        // Vortices behind the blade suck air down while the pull is hard and the blade shallow.
        let air = work * (1.25 - 0.6 * bury)
        texture.rush = 0.034 * work * work + 0.006 * min(2, speed)
        texture.tone = 420 + 520 * work + 190 * speed
        texture.width = 1.5
        texture.bubbles = 95 * air
        texture.radius = 2.6 + 2.0 * work
        texture.ring = 0.10 * air
        texture.grain = 0.045 * air
        texture.pace = 0.62 + 0.22 * speed
    }

    private func leave(_ emitter: Int, speed: Float, delay: Float) {
        let force = min(1.2, speed / 2.6)
        board.splash(
            emitter, Splash(strength: 0.08 + 0.2 * force, length: 0.12, tone: 2400 + 900 * force, spray: 12),
            delay: delay)
    }

    /// Water runs off in a string, then drop by drop, each heard when it lands.
    private func drain(_ blade: inout Blade, _ texture: inout Texture, _ place: V3, height: Float, _ dt: Float) {
        blade.pour *= exp(-dt / 0.16)
        texture.grain = 0.13 * blade.pour
        texture.pace = 1.15
        texture.bubbles = 160 * blade.pour
        texture.radius = 1.9
        texture.ring = 0.07 * blade.pour
        // The sound comes from where the drops land.
        texture.place.y -= max(0, height)
        let fall = sqrt(2 * max(0.02, height) / 9.81)
        for _ in 0..<board.chance(34 * blade.film * blade.film, dt) {
            var dice = board.noise
            board.drip(
                blade.emitter, radius: dice.between(0.9, 2.7),
                level: (0.03 + 0.09 * dice.unit() * dice.unit()) * min(1.4, 0.5 + fall),
                delay: fall + dice.unit() * dt)
            board.noise = dice
        }
        blade.film *= exp(-dt / 1.1)
        if blade.film < 0.03 { blade.film = 0 }
    }
}
