import EngineCore
import Foundation
import simd

/// One playing of a clip somewhere in the world.
struct Shot {
    var clip: Clip
    var group: SoundGroup
    /// Nil plays it inside the head, for the interface.
    var place: V3?
    var gain: Float = 1
    /// Speed and pitch.
    var pace: Float = 1
    /// Metres of full level.
    var near: Float = 1
    var falloff: Float = 1
    /// 1 surrounds the listener.
    var spread: Float = 0
    /// Extra dullness in Hz, for a sound that comes back from a mountain.
    var cutoff: Float = 20000
    /// Seconds until it reaches the listener.
    var delay: Float = 0
    var shade: Float = 0
    /// A nearby attack the walls can answer.
    var reflect = false
    var returning = false
    /// Decay time of the diffuse sound that follows a loud attack.
    var tail: Float = 0
}

final class ClipVoice {
    private var shot: Shot?
    private var place: Double = 0
    /// Samples until a voice that was told to stop is silent.
    private var fading: Int?
    private static let fade = Int(soundRate * 0.09)
    private var tone = Smooth()
    private var shadow = SoundShadow()
    private var ears = Ears()

    deinit { ears.free() }

    var free: Bool { shot == nil }
    func group(listener: Listener) -> SoundGroup {
        guard let shot else { return .nature }
        if shot.group == .wildlife, let place = shot.place, simd_distance_squared(place, listener.place) > 900 {
            return .farLife
        }
        return shot.group
    }

    func start(_ shot: Shot) {
        self.shot = shot
        place = 0
        fading = nil
        tone = Smooth()
        shadow = SoundShadow()
        ears.reset()
    }

    func fade(_ group: SoundGroup) {
        if shot?.group == group, fading == nil { fading = Self.fade }
    }

    func render(
        listener: Listener, _ left: Samples, _ right: Samples, scratch: Samples, send: Samples, level: Float,
        count: Int
    ) -> Float {
        guard let shot else { return 0 }
        let data = shot.clip.data
        let last = shot.clip.count - 1
        let share = Smooth.share(shot.cutoff)
        for n in 0..<count {
            let i = Int(place)
            guard i < last, fading != 0 else {
                for rest in n..<count { scratch[rest] = 0 }
                self.shot = nil
                break
            }
            let part = Float(place - Double(i))
            scratch[n] = tone.pass((data[i] + (data[i + 1] - data[i]) * part) * shot.gain, share)
            if let left = fading {
                scratch[n] *= Float(left) / Float(Self.fade)
                fading = left - 1
            }
            place += Double(shot.pace)
        }
        shadow.apply(scratch, shot.shade, count)
        if shot.tail > 0, let p = shot.place {
            let distance = max(shot.near, simd_distance(p, listener.place))
            let gain = level * pow(shot.near / distance, shot.falloff)
            for n in 0..<count { send[n] += gain * scratch[n] }
        }
        ears.render(
            scratch, left, right, count: count, place: shot.place ?? listener.place, listener: listener,
            near: shot.near, falloff: shot.falloff, spread: shot.place == nil ? 1 : shot.spread)
        return shot.tail
    }
}
