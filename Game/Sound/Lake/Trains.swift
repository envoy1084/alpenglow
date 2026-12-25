import EngineCore
import simd

/// The valley trains on the north shore: a soft roll across the water that swells and sinks with their speed.
final class Trains {
    private let board: SoundBoard
    private let emitters: [Int]
    private var last: [V3] = []
    private var travelled: [Float] = []
    /// Metres from one carriage to the next.
    private static let carriage: Float = 18.9

    init(_ board: SoundBoard) {
        self.board = board
        emitters = [UInt32(251), 257].map {
            board.add(Emitter(.nature, near: 70, falloff: 0.9, spread: 0.25, seed: $0))
        }
    }

    func update(_ traffic: ValleyTraffic, listener: V3, _ dt: Float) {
        guard dt > 0 else { return }
        let places = traffic.trainPlaces
        defer { last = places }
        guard last.count == places.count else {
            travelled = places.map { _ in 0 }
            return
        }
        for (i, place) in places.enumerated() {
            let speed = min(25, simd_distance(place, last[i]) / dt)
            travelled[i] = (travelled[i] + speed * dt).truncatingRemainder(dividingBy: Self.carriage)
            // Wheels pass in pairs at the ends of the carriages. Far off that blurs into one roll.
            let beat = pow(0.5 + 0.5 * cos(2 * .pi * travelled[i] / Self.carriage), 3)
            let close = exp(-simd_distance(place, listener) / 500)
            // Rolling noise grows with the third power of speed in energy.
            board.textures[emitters[i]] = Texture(
                place: place, rush: 0.32 * pow(speed / 20, 1.5) * (1 + close * (1.2 * beat - 0.4)),
                tone: 260 + 26 * speed, width: 1.6)
        }
    }
}
