import EngineCore
import Foundation
import simd

/// The hull: bow slap, the trickle that grows with speed, lapping at rest, stones under the keel and knocks.
final class HullSound {
    enum Surface { case wood, rock }

    private let board: SoundBoard
    private let bow, left, right, keel: Int
    private let wood, rock: [Clip]
    private var bowDepth: Float = 0
    private var bowRise: Float = 0
    private var sideDepth: [Float] = [0, 0]
    private var lap: [Float] = [0, 0]
    private var slapped: Float = 0
    private var aground = false
    private var knocked: Float = 1
    private var before = V3.zero

    init(_ board: SoundBoard) throws {
        self.board = board
        let trickle = try board.library.first("Trickle")
        let stream = try board.library.first("Stream")
        bow = board.add(Emitter(.water, near: 1.4, falloff: 0.5, recording: stream, grain: 0.35, seed: 31))
        left = board.add(Emitter(.water, near: 1.2, falloff: 0.5, recording: trickle, grain: 0.22, seed: 37))
        right = board.add(Emitter(.water, near: 1.2, falloff: 0.5, recording: trickle, grain: 0.22, seed: 41))
        keel = board.add(
            Emitter(
                .water, near: 1.5, falloff: 0.5, recording: try board.library.first("Scrape"), grain: 0.25,
                seed: 43)
        )
        wood = try board.library.all("BumpWood")
        rock = try board.library.all("BumpRock")
    }

    /// The hull has hit something at `speed` metres per second.
    func knock(_ surface: Surface, at place: V3, speed: Float) {
        guard knocked > 0.18, speed > 0.05 else { return }
        knocked = 0
        var dice = board.noise
        board.play(
            Shot(
                clip: (surface == .wood ? wood : rock).any(&dice), group: .water, place: place,
                gain: min(0.9, 0.12 + speed * 0.5), pace: dice.between(0.88, 1.12), near: 1.5, falloff: 0.5))
        board.noise = dice
    }

    func update(_ kayak: Kayak, _ swell: Swell, _ dt: Float) {
        guard dt > 0 else { return }
        knocked += dt
        stem(kayak, swell, dt)
        sides(kayak, swell, dt)
        bottom(kayak)
        before = kayak.velocity
    }

    private func stem(_ kayak: Kayak, _ swell: Swell, _ dt: Float) {
        let place = kayak.point([0, 0.04, -1.95])
        let depth = swell.surface(place.x, place.z).height - place.y
        let rise = (depth - bowDepth) / dt
        bowDepth = depth
        slapped += dt
        // The stem drops onto a wave: the harder it closes on the water, the louder the slap.
        let slap = rise - max(0, bowRise) * 0.5
        if slap > 0.22, depth > -0.05, slapped > 0.35 {
            slapped = 0
            let force = min(1, (slap - 0.16) * 1.3)
            board.splash(
                bow,
                Splash(
                    strength: 0.12 + 0.6 * force, length: 0.05 + 0.08 * force, tone: 1300, cavity: 19, spray: 10),
                delay: dt)
        }
        bowRise = rise
        let v = abs(kayak.speed)
        var texture = Texture(place: place)
        texture.rush = 0.014 * pow(v / 1.6, 2.3)
        texture.tone = 700 + 480 * v
        texture.width = 1.7
        texture.grain = 0.030 * pow(v / 1.6, 1.7) * (1 + 0.5 * min(1, max(-0.8, rise * 2.5)))
        texture.pace = 0.8 + 0.16 * v
        texture.bubbles = 20 * v * v
        texture.radius = 2.4
        texture.ring = 0.04
        board.textures[bow] = texture
    }

    private func sides(_ kayak: Kayak, _ swell: Swell, _ dt: Float) {
        let v = abs(kayak.speed)
        for (i, emitter) in [left, right].enumerated() {
            let place = kayak.point([i == 0 ? -0.31 : 0.31, 0, 0.35])
            let depth = swell.surface(place.x, place.z).height - place.y
            let motion = abs(depth - sideDepth[i]) / dt
            sideDepth[i] = depth
            lap[i] = max(min(1.2, motion * 5), lap[i] * exp(-dt / 0.22))
            var texture = Texture(place: place)
            // Water folding under the chine at rest, a steady run along the skin under way.
            texture.bubbles = 9 * lap[i] + 12 * v * v
            texture.radius = 6.5 - min(3.6, v * 2)
            texture.ring = 0.03 + 0.05 * lap[i]
            texture.grain = 0.024 * pow(v / 1.5, 1.5) + 0.02 * lap[i] * lap[i]
            texture.pace = 0.72 + 0.2 * v
            texture.rush = 0.010 * pow(v / 1.5, 2)
            texture.tone = 460 + 260 * v
            board.textures[emitter] = texture
        }
    }

    private func bottom(_ kayak: Kayak) {
        var texture = Texture(place: kayak.point([0, -0.08, -0.4]))
        if kayak.aground {
            let slide = length(kayak.velocity * V3(1, 0, 1))
            texture.grain = min(0.32, slide * 0.34)
            texture.pace = 0.72 + 0.35 * min(1.2, slide)
            let jolt = length(kayak.velocity - before)
            if !aground || jolt > 0.12 {
                knock(.rock, at: texture.place, speed: max(jolt, aground ? 0 : slide * 0.6))
            }
        }
        aground = kayak.aground
        board.textures[keel] = texture
    }
}
