import EngineCore
import Foundation
import simd

/// The paddle steamer under way: floats beating the water in step with the wheel that is drawn, and the slow engine.
final class SteamerSound {
    /// Floats on each wheel.
    private static let floats: Float = 9
    private let board: SoundBoard
    private let wheels, engine: Int

    init(_ board: SoundBoard) throws {
        self.board = board
        wheels = board.add(
            Emitter(
                .nature, near: 16, falloff: 0.95, spread: 0.2, recording: try board.library.first("Stream"),
                grain: 0.4, seed: 263))
        engine = board.add(Emitter(.nature, near: 18, falloff: 1, spread: 0.2, seed: 269))
    }

    func update(_ steamer: Steamer) {
        let place = V3(steamer.place.x, 1.5, steamer.place.y)
        let way = steamer.speed / 5.6
        // Each float slaps as it enters. Two cranks at right angles give the engine four soft pushes a turn.
        let beat = 0.5 + 0.5 * cos(steamer.wheelAngle * Self.floats)
        let push = 0.5 + 0.5 * cos(steamer.wheelAngle * 4)
        board.textures[wheels] = Texture(
            place: place, rush: 0.42 * way * way * (0.35 + 0.65 * beat * beat), tone: 420 + 380 * way, width: 1.9,
            grain: 0.24 * way * way * (0.6 + 0.4 * beat), pace: 0.6)
        board.textures[engine] = Texture(
            place: place, rush: 0.10 + 0.40 * way * push, tone: 85 + 25 * way, width: 1.1)
    }
}
