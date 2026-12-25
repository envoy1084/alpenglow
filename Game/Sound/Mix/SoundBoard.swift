import EngineCore
import Foundation
import simd

/// Where the parts of the soundscape write what they want to hear this frame.
final class SoundBoard {
    let library: ClipLibrary
    private(set) var emitters: [Emitter] = []
    var textures: [Texture] = []
    var cues: [Cue] = []
    var noise = Noise(1084)

    init(_ library: ClipLibrary) { self.library = library }

    func add(_ emitter: Emitter) -> Int {
        emitters.append(emitter)
        textures.append(Texture())
        return emitters.count - 1
    }

    func play(_ shot: Shot) { cues.append(.shot(shot)) }
    /// Fades out what still sounds in a group.
    func silence(_ group: SoundGroup) { cues.append(.silence(group)) }
    func splash(_ emitter: Int, _ splash: Splash, delay: Float) {
        cues.append(.splash(emitter: emitter, splash, delay: delay))
    }
    func drip(_ emitter: Int, radius: Float, level: Float, delay: Float) {
        cues.append(.drip(emitter: emitter, radius: radius, level: level, delay: delay))
    }
    func clear() { cues.removeAll(keepingCapacity: true) }

    /// How many random events fall in this frame.
    func chance(_ perSecond: Float, _ dt: Float) -> Int {
        let expected = perSecond * dt
        return Int(expected) + (noise.unit() < expected - Float(Int(expected)) ? 1 : 0)
    }
}

extension Array {
    func any(_ noise: inout Noise) -> Element { self[Swift.min(count - 1, Int(noise.unit() * Float(count)))] }
}
