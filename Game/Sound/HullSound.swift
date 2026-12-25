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
    private var panels = [
        Panel(at: [0, 0.0, -1.75], facing: [0, -1, 0]),
        Panel(at: [-0.29, 0.02, -0.5], facing: normalize([-1, -0.8, 0])),
        Panel(at: [0.29, 0.02, -0.5], facing: normalize([1, -0.8, 0])),
    ]
    private let body: Int
    private var under: Float = 0
    private var run: Float = 0
    private var sideDepth: [Float] = [0, 0]
    private var lap: [Float] = [0, 0]
    private var aground = false
    private var knocked: Float = 1
    private var before = V3.zero

    init(_ board: SoundBoard) throws {
        self.board = board
        let stream = try board.library.first("Stream")
        // Water that laps on a small boat, recorded close by. At speed its pieces run together.
        let parting = try board.library.first("Bow")
        let lapping = try board.library.first("Lapping")
        bow = board.add(Emitter(.water, near: 1.4, falloff: 0.5, recording: parting, grain: 0.5, seed: 31))
        left = board.add(Emitter(.water, near: 1.2, falloff: 0.5, recording: lapping, grain: 0.42, seed: 37))
        right = board.add(Emitter(.water, near: 1.2, falloff: 0.5, recording: lapping, grain: 0.42, seed: 41))
        keel = board.add(
            Emitter(
                .water, near: 1.5, falloff: 0.5, recording: try board.library.first("Scrape"), grain: 0.25,
                seed: 43)
        )
        body = board.add(Emitter(.water, near: 1.6, falloff: 0.5, recording: stream, grain: 0.3, seed: 47))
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
                gain: min(1.7, 0.16 + speed * 0.85), pace: dice.between(0.88, 1.12), near: 1.5, falloff: 0.5,
                reflect: true))
        board.noise = dice
    }

    func update(_ kayak: Kayak, _ swell: Swell, _ dt: Float) {
        guard dt > 0 else { return }
        knocked += dt
        stem(kayak, swell, dt)
        sides(kayak, swell, dt)
        bottom(kayak)
        crew(kayak, dt)
        before = kayak.velocity
    }

    /// A part of the skin that the water can hit flat.
    private struct Panel {
        let at: V3
        /// Which way it faces, in kayak axes.
        let facing: V3
        var before: Float = 0
        var since: Float = 1
    }

    /// The harder water closes on a panel and the better a wave lies along it, the louder the slap.
    private func slap(_ index: Int, _ emitter: Int, _ kayak: Kayak, _ swell: Swell, _ dt: Float) {
        var panel = panels[index]
        defer { panels[index] = panel }
        panel.since += dt
        let place = kayak.point(panel.at)
        let water = swell.surface(place.x, place.z)
        let out = kayak.attitude.act(panel.facing)
        let closing = max(0, dot(kayak.pointVelocity(panel.at) - water.flow, out))
        let rising = closing - panel.before
        panel.before = closing
        let depth = water.height - place.y
        guard panel.since > 0.35, closing > 0.18, rising <= 0, depth > -0.07, depth < 0.16 else { return }
        let normal = normalize(V3(-water.slope.x, 1, -water.slope.y))
        let along = pow(max(0, dot(normal, -out)), 2)
        let force = min(
            1.1, pow((closing - 0.15) * 1.7, 1.5) * (0.25 + 0.75 * along) * board.noise.between(0.8, 1.2))
        guard force > 0.04 else { return }
        panel.since = 0
        board.splash(
            emitter,
            Splash(
                strength: 0.10 + 0.62 * force, length: 0.04 + 0.09 * force, tone: 950 + 700 * force,
                cavity: 13 + 9 * force, spray: 4 + Int(14 * force)), delay: 0)
    }

    private func stem(_ kayak: Kayak, _ swell: Swell, _ dt: Float) {
        slap(0, bow, kayak, swell, dt)
        let place = kayak.point([0, 0.04, -1.95])
        let depth = swell.surface(place.x, place.z).height - place.y
        let rise = (depth - bowDepth) / dt
        bowDepth = depth
        let v = abs(kayak.speed)
        var texture = Texture(place: place)
        let lift = 1 + 0.26 * min(1, v / 1.6)
        texture.rush = lift * 0.007 * pow(v / 1.6, 2.3)
        texture.tone = 700 + 480 * v
        texture.width = 1.7
        texture.grain = lift * 0.085 * pow(v / 1.6, 1.4) * (1 + 0.5 * min(1, max(-0.8, rise * 2.5)))
        texture.pace = 0.8 + 0.16 * v
        texture.bubbles = 20 * v * v
        texture.radius = 2.4
        texture.ring = lift * 0.024
        board.textures[bow] = texture
    }

    private func sides(_ kayak: Kayak, _ swell: Swell, _ dt: Float) {
        let v = abs(kayak.speed)
        let lift = 1 + 0.26 * min(1, v / 1.6)
        for (i, emitter) in [left, right].enumerated() {
            slap(i + 1, emitter, kayak, swell, dt)
            let place = kayak.point([i == 0 ? -0.31 : 0.31, 0, 0.35])
            let depth = swell.surface(place.x, place.z).height - place.y
            let motion = abs(depth - sideDepth[i]) / dt
            sideDepth[i] = depth
            lap[i] = max(min(1.2, motion * 5), lap[i] * exp(-dt / 0.22))
            var texture = Texture(place: place)
            // Water folding under the chine at rest, a steady run along the skin under way.
            texture.bubbles = 9 * lap[i] + 12 * v * v
            texture.radius = 6.5 - min(3.6, v * 2)
            texture.ring = lift * (0.016 + 0.026 * lap[i])
            texture.grain = lift * 0.045 * pow(v / 1.5, 1.4) + 0.035 * lap[i]
            texture.pace = 0.72 + 0.2 * v
            texture.rush = lift * 0.005 * pow(v / 1.5, 2)
            texture.tone = 460 + 260 * v
            board.textures[emitter] = texture
        }
    }

    private func bottom(_ kayak: Kayak) {
        var texture = Texture(place: kayak.point([0, -0.08, -0.4]))
        if kayak.aground {
            let slide = length(kayak.velocity * V3(1, 0, 1))
            // Watts of rubbing: the weight on the stones counts as much as the speed.
            texture.grain = min(0.32, 0.028 * sqrt(kayak.grounding.scrape))
            texture.pace = 0.72 + 0.35 * min(1.2, slide)
            let jolt = length(kayak.velocity - before)
            if !aground || jolt > 0.12 {
                knock(.rock, at: texture.place, speed: max(jolt, aground ? 0 : slide * 0.6))
            }
        }
        aground = kayak.aground
        board.textures[keel] = texture
    }

    /// The trunk going under in a capsize, sweeping through a roll, and the water that pours off deck and jacket after.
    private func crew(_ kayak: Kayak, _ dt: Float) {
        let rate = (kayak.under - under) / dt
        if under < 0.12, kayak.under >= 0.12, abs(kayak.heel) > 0.5 {
            board.splash(
                body,
                Splash(strength: min(1.5, 0.5 + rate * 0.25), length: 0.32, tone: 800, cavity: 26, spray: 40),
                delay: 0)
        }
        if rate < 0 { run = min(1, run - rate * dt * 1.6) }
        under = kayak.under
        let push = under * min(1, length(kayak.spin) / 2.5)
        board.textures[body] = Texture(
            place: kayak.point([0, 0.3, 0]), rush: 0.09 * push + 0.02 * run, tone: 380 + 900 * run, width: 1.6,
            bubbles: 70 * push + 110 * run * run, radius: 5 - 2.6 * run, ring: 0.09 * push + 0.06 * run,
            grain: 0.12 * run * run + 0.05 * push, pace: 0.9)
        run *= exp(-dt / 1.3)
    }
}
