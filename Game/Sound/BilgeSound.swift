import EngineCore
import Foundation
import simd

/// Water inside the boat: it runs from side to side as the boat rolls, and a hand pump throws it back into the lake.
final class BilgeSound {
    /// Pump strokes a second. Each lifts just under half a litre.
    private static let rate: Float = 1.1
    /// Natural swing of shallow water in a half metre wide hull, in radians a second.
    private static let swing: Float = 5.2
    private static let side: Float = 0.17

    private let board: SoundBoard
    private let inside, spout: Int
    private let valve: [Clip]
    private var place: Float = 0
    private var speed: Float = 0
    private var stroke: Float = 0
    private var draw: Float = 1
    private var since: Float = 1

    init(_ board: SoundBoard) throws {
        self.board = board
        let trickle = try board.library.first("Trickle")
        inside = board.add(
            Emitter(.water, near: 0.9, falloff: 0.6, spread: 0.3, recording: trickle, grain: 0.3, seed: 271))
        spout = board.add(Emitter(.water, near: 1.1, falloff: 0.6, recording: trickle, grain: 0.18, seed: 277))
        valve = try board.library.all("BumpWood")
    }

    func update(_ kayak: Kayak, _ dt: Float) {
        guard dt > 0 else { return }
        let share = kayak.crew == .swimming ? 0 : min(1, kayak.bilge.litres / 45)
        var water = Texture(place: kayak.point([place, -0.03, -0.1]))
        var gush = Texture(place: kayak.point([0.52, -0.05, -0.25]))
        if share > 0 {
            slosh(kayak, share, dt)
            let run = min(1.3, abs(speed) * 2.6) * sqrt(share)
            water.rush = 0.05 * run * run
            water.tone = 260 + 380 * run
            water.width = 1.7
            water.bubbles = 34 * run
            water.radius = 6.5
            water.ring = 0.13 * run
            water.grain = 0.15 * run * run
            water.pace = 0.6 + 0.15 * run
        } else {
            place = 0
            speed = 0
        }
        if kayak.bilge.isPumping {
            pump(kayak, &water, &gush, dt)
        } else {
            stroke = 0
        }
        board.textures[inside] = water
        board.textures[spout] = gush
    }

    private func slosh(_ kayak: Kayak, _ share: Float, _ dt: Float) {
        since += dt
        // It heads for the low side, overshoots and comes back.
        let low = min(1.4, max(-1.4, kayak.heel * 1.6)) * Self.side
        speed += (Self.swing * Self.swing * (low - place) - 1.3 * speed) * dt
        place += speed * dt
        guard abs(place) > Self.side else { return }
        let hit = abs(speed)
        place = place < 0 ? -Self.side : Self.side
        speed *= -0.3
        guard hit > 0.12, since > 0.25 else { return }
        since = 0
        let force = min(1, hit * 1.3) * sqrt(share)
        board.splash(
            inside, Splash(strength: 0.12 + 0.55 * force, length: 0.12, tone: 620, cavity: 21, spray: 12), delay: 0
        )
    }

    /// The handle comes up and a slug of water leaves the spout. It goes down light, and the valve claps.
    private func pump(_ kayak: Kayak, _ water: inout Texture, _ gush: inout Texture, _ dt: Float) {
        let before = stroke
        stroke += dt * Self.rate * draw
        if stroke >= 1 {
            stroke -= 1
            // Arms are not a motor.
            draw = board.noise.between(0.86, 1.12)
        }
        let dregs = max(0, 1 - kayak.bilge.litres / 2.5)
        if before < 0.56, stroke >= 0.56 { clap(kayak, 0.10) }
        if stroke < before { clap(kayak, 0.06) }
        if stroke < 0.56 {
            let lift = sin(.pi * stroke / 0.56)
            // Suction below, with air in it once the boat is nearly dry.
            water.rush += 0.035 * lift
            water.tone = 540 + 420 * lift
            water.bubbles += (24 + 90 * dregs) * lift
            water.ring = max(water.ring, 0.10 * lift + 0.08 * dregs * lift)
            // The water needs a moment up the tube.
            let pour = max(0, sin(.pi * min(1, max(0, stroke - 0.1) / 0.5))) * (1 - 0.6 * dregs)
            gush.rush = 0.06 * pour * pour
            gush.tone = 1250 + 500 * pour
            gush.width = 1.8
            gush.bubbles = 210 * pour
            gush.radius = 3.4
            gush.ring = 0.15 * pour
            gush.grain = 0.26 * pour
            gush.pace = 0.95
        } else {
            water.rush += 0.012 * sin(.pi * (stroke - 0.56) / 0.44)
            water.tone = 1500
        }
    }

    private func clap(_ kayak: Kayak, _ gain: Float) {
        board.play(
            Shot(
                clip: valve.any(&board.noise), group: .water, place: kayak.point([0.1, 0.25, -0.3]), gain: gain,
                pace: board.noise.between(2.3, 2.8), near: 0.8, falloff: 0.6))
    }
}
