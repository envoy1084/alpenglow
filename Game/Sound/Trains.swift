import EngineCore
import simd

/// The valley trains on the north shore: a soft roll across the water that swells and sinks with their speed.
final class Trains {
    private let board: SoundBoard
    private let emitters: [Int]
    private var last: [V3] = []

    init(_ board: SoundBoard) {
        self.board = board
        emitters = [UInt32(251), 257].map {
            board.add(Emitter(.nature, near: 70, falloff: 0.9, spread: 0.25, seed: $0))
        }
    }

    func update(_ traffic: ValleyTraffic, _ dt: Float) {
        guard dt > 0 else { return }
        let places = traffic.trainPlaces
        defer { last = places }
        guard last.count == places.count else { return }
        for (i, place) in places.enumerated() {
            let speed = min(25, simd_distance(place, last[i]) / dt)
            // Rolling noise grows with the third power of speed in energy.
            board.textures[emitters[i]] = Texture(
                place: place, rush: 0.42 * pow(speed / 20, 1.5), tone: 260 + 26 * speed, width: 1.6)
        }
    }
}
