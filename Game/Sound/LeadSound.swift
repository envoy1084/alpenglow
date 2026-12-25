import EngineCore
import Foundation
import simd

/// Lena's boat has its own rhythm. Drawing her variants must never change the player's next stroke.
final class LeadSound {
    private let board: SoundBoard
    private let bow: Int
    private let drops: Int
    private let blade: [[Clip]]
    private let knocks: [Clip]
    private let laugh, hum: Clip
    private var noise = Noise(373)
    private var wet = [false, false]
    private var down = false
    private var nextDrop: Float = 0
    private var nextVoice: Float = 180
    private var laughed = false

    init(_ board: SoundBoard) throws {
        self.board = board
        blade = try (0...3).map { try board.library.all("Blade\($0)") }
        knocks = try board.library.all("BumpWood")
        laugh = try board.library.first("Laugh")
        hum = try board.library.first("Hum")
        bow = board.add(
            Emitter(.water, near: 2, recording: try board.library.first("Trickle"), grain: 0.25, seed: 375))
        drops = board.add(Emitter(.paddle, near: 1.8, seed: 377))
    }

    func update(_ lead: Lead?, listener: V3, quiet: Bool, _ dt: Float) {
        guard let lead, dt > 0, simd_distance_squared(lead.kayak.position, listener) < 150 * 150 else {
            board.textures[bow].grain = 0
            board.textures[bow].rush = 0
            wet = [false, false]
            down = false
            return
        }
        let kayak = lead.kayak
        let speed = min(2, abs(kayak.speed) / 1.6)
        let load = min(1, (length(kayak.blades[0].force) + length(kayak.blades[1].force)) / 95)
        board.textures[bow] = Texture(
            place: kayak.point([0, 0, -1.65]),
            rush: 0.016 * speed * speed, tone: 700 + 640 * speed, grain: 0.008 + 0.045 * speed + 0.035 * load,
            pace: 0.78 + 0.2 * speed)
        let gap = distance(kayak.position, listener)
        let delay = gap / 343
        for side in Side.allCases {
            let index = side.rawValue
            let water = kayak.blades[index]
            let contact = water.depth > (wet[index] ? -0.04 : 0)
            guard contact != wet[index] else { continue }
            wet[index] = contact
            let place = kayak.point(kayak.blade(side))
            let force = min(1, length(water.slip) / 4)
            let bank = contact ? min(3, Int(force * 4)) : 0
            board.play(
                Shot(
                    clip: blade[bank].any(&noise), group: .paddle, place: place,
                    gain: contact ? 0.11 + force * 0.19 : 0.055, pace: noise.between(0.9, 1.06), near: 1.8,
                    delay: delay, reflect: contact))
        }
        // The gesture lowers the shaft three times. Test the actual crossing so an interrupted gesture stops.
        let held = lead.body.habits.held(Hold.rest.paddle)
        let tapping = lead.body.habits.isSaying && held.centre.y < Hold.rest.paddle.centre.y - 0.052
        if tapping && !down {
            board.play(
                Shot(
                    clip: knocks.any(&noise), group: .water, place: kayak.point(held.centre),
                    gain: 0.85, pace: noise.between(1.1, 1.21), near: 3.6, delay: delay, reflect: true))
        }
        down = tapping
        nextDrop -= dt
        if let shake = lead.body.shaken {
            let p = kayak.point(shake.middle)
            board.textures[drops].place = [p.x, 0, p.z]
            if nextDrop <= 0 {
                nextDrop = noise.between(0.04, 0.10)
                board.drip(
                    drops, radius: noise.between(1, 2.4), level: 0.14 * shake.share,
                    delay: delay + sqrt(max(0, 2 * p.y / 9.81)))
            }
        }
        nextVoice -= dt
        guard !quiet, nextVoice <= 0, gap < 25, lead.isResting, !lead.body.habits.isSaying else { return }
        nextVoice = noise.between(195, 330)
        board.play(
            Shot(
                clip: laughed ? hum : laugh, group: .voice, place: kayak.point(lead.body.eyes),
                gain: laughed ? 0.18 : 0.42, near: 5, delay: delay, reflect: true))
        laughed.toggle()
    }
}
