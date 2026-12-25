import EngineCore
import Foundation
import simd

/// The blades: contact, the hollow gulp behind them, the pull, the slice and every drop that falls off.
/// Nothing asks which stroke it is. Depth, load and the angle of the face to the flow tell a forward stroke, a sweep,
/// a draw, a rudder and a brace apart, as they do on the water.
final class PaddleSound {
    private struct Wetted {
        var emitter: Int
        var depth: Float = -1
        var wet = false
        var since: Float = 1
        /// Water that still runs off the blade in a string, and what clings for the slow drops after it.
        var film: Float = 0
        var cling: Float = 0
        var pour: Float = 0
        var slip = V3.zero
    }

    private let board: SoundBoard
    private var blades: [Wetted]
    private let contacts: [[Clip]]
    private var previous: Clip?
    private var pick = Noise(347)

    init(_ board: SoundBoard) throws {
        self.board = board
        contacts = try (0...3).map { try board.library.all("Blade\($0)") }
        let trickle = try board.library.first("Trickle")
        blades = [UInt32(11), 23].map {
            Wetted(
                emitter: board.add(
                    Emitter(.paddle, near: 1.3, falloff: 0.5, recording: trickle, grain: 0.16, seed: $0)))
        }
    }

    func update(_ kayak: Kayak, _ dt: Float) {
        guard dt > 0 else { return }
        for side in Side.allCases { update(side, kayak, dt) }
    }

    private func update(_ side: Side, _ kayak: Kayak, _ dt: Float) {
        var blade = blades[side.rawValue]
        let water = kayak.blades[side.rawValue]
        let shape = kayak.outfit.paddle.blade
        let speed = length(water.slip)
        let face = kayak.attitude.act(kayak.paddler.pose.face)
        let tilt = abs(kayak.attitude.act(kayak.paddler.pose.axis).y)
        // Depth of the lowest edge, so contact comes when the tip meets the water and not when the middle does.
        let reach = (shape.span * tilt + shape.width * (1 - tilt)) * 0.5
        let depth = water.depth + reach
        let place = kayak.point(kayak.blade(side))
        blade.since += dt
        // The moment within the frame when the edge crossed the surface.
        let crossing = dt * min(1, max(0, abs(blade.depth) / max(1e-4, abs(depth - blade.depth))))
        if !blade.wet, depth > 0, blade.since > 0.09 {
            blade.wet = true
            blade.since = 0
            let slip = speed > length(blade.slip) ? water.slip : blade.slip
            enter(blade.emitter, at: place, slip: slip, face: face, delay: crossing)
        } else if blade.wet, depth < 0, blade.since > 0.09 {
            blade.wet = false
            blade.since = 0
            blade.film = min(1, 0.55 + speed * 0.15)
            blade.cling = 1
            blade.pour = min(1, speed / 2.2)
            leave(blade.emitter, speed: speed, delay: crossing)
            // A distinct last drop from the raised blade on this side.
            board.drip(
                blade.emitter, radius: pick.between(0.65, 1.1), level: 0.13,
                delay: crossing + pick.between(0.28, 0.46))
        }
        blade.depth = depth
        blade.slip = water.slip

        var texture = Texture(place: place)
        if blade.wet {
            pull(&texture, water, face: face, share: min(1, max(0, depth / (2 * reach))))
        } else {
            drain(&blade, &texture, height: -water.depth, dt)
        }
        board.textures[blade.emitter] = texture
        blades[side.rawValue] = blade
    }

    private func enter(_ emitter: Int, at place: V3, slip: V3, face: V3, delay: Float) {
        var dice = board.noise
        let force = min(1.3, pow(length(slip) / 3.9, 1.4) * dice.between(0.85, 1.15))
        // Water struck flat cannot get out of the way: that is the slap of a brace. A steep blade slides in with a plip.
        let slap = min(1.4, pow(face.y, 4) * abs(slip.y) / 0.8)
        let bank = contacts[min(3, Int(force * 4))]
        var contact = bank.any(&pick)
        if contact.data == previous?.data, bank.count > 1 {
            contact = bank.first { $0.data != contact.data } ?? contact
        }
        previous = contact
        board.play(
            Shot(
                clip: contact, group: .paddle, place: place, gain: 0.07 + 0.20 * force,
                pace: pick.between(0.93, 1.08), near: 1.3, falloff: 0.5, delay: delay,
                reflect: slap > 0.25 || force > 0.45))
        board.splash(
            emitter,
            Splash(
                strength: 0.09 + force * 0.24 + slap * 0.75, length: 0.03 + 0.05 * force + 0.07 * slap,
                tone: 1800 + 2200 * force, cavity: slap > 0.35 ? 17 : 0,
                spray: 3 + Int(force * 9 + slap * 26), mist: 0.02 + 0.04 * min(1, force)), delay: delay)
        // The pocket of air behind the blade closes a few hundredths later.
        for pocket in 0..<(force > 0.5 ? 2 : 1) {
            board.drip(
                emitter, radius: dice.between(8, 15) / Float(pocket + 1), level: 0.13 + 0.24 * force,
                delay: delay + dice.between(0.025, 0.07) * Float(pocket + 1))
        }
        board.noise = dice
    }

    /// `share` is how much of the blade is under water.
    private func pull(_ texture: inout Texture, _ blade: Blade, face: V3, share: Float) {
        let speed = length(blade.slip)
        let square = abs(dot(blade.slip, face))
        let edgewise = sqrt(max(0, speed * speed - square * square))
        let work = min(1.4, sqrt(length(blade.force) * square / 110))
        let bury = min(1, max(0, blade.depth) / 0.35)
        // Air gets behind a hard, shallow pull and breaks up in the eddies. A deep draw only rolls dark water.
        let air = work * (1.1 - 0.65 * bury) + 0.9 * blade.air
        // A blade that trails edge on cuts the surface: a thin, steady hiss that rises with the speed of the boat.
        let cut = min(1.6, edgewise / 1.8) * (share < 0.98 ? 1 : 0.45)
        let eddies = 0.034 * work * work + 0.004 * min(2, square)
        let slice = 0.020 * cut * cut
        texture.rush = eddies + slice
        let low = (420 + 520 * work + 190 * square) * (1 - 0.4 * bury)
        texture.tone = (low * eddies + (1500 + 520 * edgewise) * slice) / max(1e-5, eddies + slice)
        texture.width = 1.5
        texture.bubbles = 95 * air + 26 * cut
        texture.radius = (2.6 + 2.0 * work) * (0.85 + 0.5 * bury) - 0.9 * min(1, cut) * (1 - min(1, work))
        texture.ring = 0.10 * air + 0.022 * cut
        texture.grain = 0.045 * air + 0.034 * cut * cut
        texture.pace = 0.62 + 0.16 * speed + 0.12 * cut
    }

    private func leave(_ emitter: Int, speed: Float, delay: Float) {
        let force = min(1.2, speed / 2.6)
        board.splash(
            emitter, Splash(strength: 0.08 + 0.2 * force, length: 0.12, tone: 2400 + 900 * force, spray: 12),
            delay: delay)
    }

    /// Water runs off in a string, then drop by drop, each heard when it lands.
    private func drain(_ blade: inout Wetted, _ texture: inout Texture, height: Float, _ dt: Float) {
        blade.pour *= exp(-dt / 0.16)
        texture.grain = 0.13 * blade.pour
        texture.pace = 1.15
        texture.bubbles = 160 * blade.pour
        texture.radius = 1.9
        texture.ring = 0.07 * blade.pour
        // The sound comes from where the drops land.
        texture.place.y -= max(0, height)
        let fall = sqrt(2 * max(0.02, height) / 9.81)
        for _ in 0..<board.chance(34 * blade.film * blade.film + 4.5 * blade.cling, dt) {
            var dice = board.noise
            board.drip(
                blade.emitter, radius: dice.between(0.9, 2.7),
                level: (0.03 + 0.09 * dice.unit() * dice.unit()) * min(1.4, 0.5 + fall),
                delay: fall + dice.unit() * dt)
            board.noise = dice
        }
        blade.film *= exp(-dt / 1.1)
        blade.cling *= exp(-dt / 3.2)
        if blade.film < 0.03 { blade.film = 0 }
        if blade.cling < 0.03 { blade.cling = 0 }
    }
}
