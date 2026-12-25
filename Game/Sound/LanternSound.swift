import EngineCore
import simd

/// A loose handle rocks over a crest. Passing the lantern strikes its bell once.
final class LanternSound {
    private struct FloatState {
        var rising = false
        var wait: Float = 0
        var passed = false
    }

    private let board: SoundBoard
    private let handle, bell: Clip
    private var previous: [SIMD2<Float>: FloatState] = [:]
    private var noise = Noise(419)

    init(_ board: SoundBoard) throws {
        self.board = board
        handle = try board.library.first("Handle")
        bell = try board.library.first("Lantern")
    }

    func update(_ beacons: [Beacon], _ swell: Swell, listener: V3, piece: String?, _ dt: Float) {
        var next: [SIMD2<Float>: FloatState] = [:]
        for beacon in beacons {
            let p = beacon.spot
            let gap = simd_distance(p, SIMD2(listener.x, listener.z))
            guard gap < 45 else { continue }
            var state = previous[p] ?? FloatState()
            let wave = swell.surface(p.x, p.y)
            let place = V3(p.x, wave.height + 0.92, p.y)
            state.wait -= dt
            if let since = beacon.reached, !state.passed, since <= max(0.1, dt) {
                board.play(
                    Shot(
                        clip: bell, group: .place, place: place, gain: 0.027, pace: Self.pace(piece),
                        near: 9, delay: gap / 343))
                state.wait = 3
            } else if gap < 22, state.rising, wave.flow.y <= 0, wave.height > 0.012, state.wait <= 0 {
                board.play(
                    Shot(
                        clip: handle, group: .place, place: place, gain: 0.008,
                        pace: noise.between(0.88, 1.09), near: 4, delay: gap / 343))
                state.wait = noise.between(2.4, 6)
            }
            state.rising = wave.flow.y > 0
            state.passed = beacon.reached != nil
            next[p] = state
        }
        previous = next
    }

    /// Match the measured 687 Hz bell to the tonic of the current recording. In silence use its own pitch.
    static func pace(_ piece: String?) -> Float {
        switch piece {
        case "Daybreak", "NightLake": 659.26 / 687
        case "FirstLight", Piece.storm: 587.33 / 687
        case "Noonday": 523.25 / 687
        case "OpenWater": 783.99 / 687
        case "HighMeadow": 880 / 687
        case Piece.theme: 622.25 / 687
        case "Afterglow": 698.46 / 687
        case "VillageLights": 830.61 / 687
        case Piece.falls: 466.16 / 687
        default: 1
        }
    }
}
