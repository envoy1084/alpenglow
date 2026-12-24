import EngineCore
import Foundation
import simd

/// The person in the boat: breath in time with the strokes, and the jacket as the trunk turns. Barely there.
final class PaddlerSound {
    private let board: SoundBoard
    private let jacket: Int
    private let inhale, exhale: [Clip]
    private var strokes = 0
    private var trunk: Float = 0
    private var sinceBreath: Float = 0
    private var full = false

    init(_ board: SoundBoard) throws {
        self.board = board
        jacket = board.add(
            Emitter(
                .voice, near: 0.7, falloff: 0.9, recording: try board.library.first("Cloth"), grain: 0.2, seed: 53)
        )
        inhale = try board.library.all("BreathIn")
        exhale = try board.library.all("BreathOut")
    }

    func update(_ kayak: Kayak, _ dt: Float) {
        guard dt > 0 else { return }
        let paddler = kayak.paddler
        let turn = abs(paddler.trunk - trunk) / dt
        trunk = paddler.trunk
        board.textures[jacket] = Texture(
            place: kayak.point([0, 0.55, 0.05]), grain: min(0.02, turn * 0.00009),
            pace: 0.9 + min(0.3, turn * 0.001))

        sinceBreath += dt
        let stroke = paddler.strokes != strokes
        strokes = paddler.strokes
        // Out with one stroke and in with the next. At rest the breath is slow and free.
        let working = paddler.effort > 0.15
        guard working ? stroke && sinceBreath > 0.7 : sinceBreath > (full ? 1.7 : 2.6) else { return }
        sinceBreath = 0
        var dice = board.noise
        board.play(
            Shot(
                clip: (full ? exhale : inhale).any(&dice), group: .voice, place: kayak.point([0, 0.72, -0.08]),
                gain: (0.012 + 0.05 * paddler.effort * paddler.effort) * dice.between(0.7, 1.2) * (full ? 1 : 0.7),
                pace: dice.between(0.9, 1.08), near: 0.7, falloff: 0.9, delay: dice.between(0.02, 0.12)))
        board.noise = dice
        full.toggle()
    }
}
