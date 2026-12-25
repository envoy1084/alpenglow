import EngineCore
import Foundation
import simd

/// What an emitter sounds like now. The game sets it every frame and the emitter glides there.
struct Texture {
    var place = V3.zero
    /// Rushing water or air: level, pitch centre in Hz and how wide the band is.
    var rush: Float = 0
    var tone: Float = 1000
    var width: Float = 1.4
    /// Bubbles per second, their usual radius in millimetres and their level.
    var bubbles: Float = 0
    var radius: Float = 2.5
    var ring: Float = 0
    /// Level and playback speed of the emitter's recording.
    var grain: Float = 0
    var pace: Float = 1
    var shade: Float = 0
}

/// A sudden entry of something into water.
struct Splash {
    var strength: Float
    /// Seconds the spray hisses.
    var length: Float = 0.09
    /// Bright spray for a slap, dark for a clean blade.
    var tone: Float = 2600
    /// Millimetres of the air pocket the body drags down. 0 leaves none.
    var cavity: Float = 0
    /// Small bubbles thrown off.
    var spray: Int = 8
    /// Seconds of fine spray thrown off a blade.
    var mist: Float = 0
}

/// A place in the world that keeps sounding: noise, bubbles and pieces of a recording in one body.
final class Emitter {
    private let group: SoundGroup
    private let near: Float
    private let falloff: Float
    private let spread: Float
    private let ear: Side?
    private let hasGrains: Bool
    private var grains: Grains?
    private let bubbles: Bubbles
    private var ears = Ears()
    private var noise: Noise
    private var filter = Resonator()
    private var splashFilter = Resonator()
    private var sprayFilter = Resonator()
    private var spray: Float = 0
    private var sprayFall: Float = 0
    private var shadow = SoundShadow()
    private var flutter = Smooth()
    private var now = Texture()
    private var heard = false
    private var splash: Float = 0
    /// Water takes about 3 ms to open. A burst that starts at once is heard as a crack in the loudspeaker.
    private var opening: Float = 0
    private var mist: Float = 0
    private var splashFall: Float = 0
    private var splashTone: Float = 2600
    private var quiet = 0

    /// `near` is the distance of full level in metres. `spread` 1 surrounds the listener.
    init(
        _ group: SoundGroup, near: Float, falloff: Float = 1, spread: Float = 0, recording: Clip? = nil,
        grain seconds: Float = 0.3, ear: Side? = nil, seed: UInt32
    ) {
        self.group = group
        self.near = near
        self.falloff = falloff
        self.spread = spread
        self.ear = ear
        hasGrains = recording != nil
        grains = recording.map { Grains($0, seconds: seconds, seed: seed &+ 77) }
        bubbles = Bubbles(seed: seed &+ 1)
        noise = Noise(seed)
    }

    deinit { ears.free() }

    func group(at place: V3, listener: Listener) -> SoundGroup {
        switch group {
        case .wildlife: return simd_distance_squared(place, listener.place) <= 900 ? .wildlife : .farLife
        case .place: return simd_distance_squared(place, listener.place) <= 240 * 240 ? .place : .nature
        default: return group
        }
    }

    func burst(_ hit: Splash) {
        splash = min(2, splash + hit.strength)
        splashFall = exp(-1 / (hit.length * soundRate))
        splashTone = hit.tone
        if hit.mist > 0 {
            sprayFilter.tune(5200, width: 1.15)
            spray = 0.21 * hit.strength
            sprayFall = exp(-4 / (hit.mist * soundRate))
        }
        if hit.cavity > 0 { drip(hit.cavity * noise.between(0.85, 1.2), hit.strength * 0.8, 0) }
        for _ in 0..<hit.spray {
            let size = hit.cavity > 0 ? min(hit.cavity * 0.5, 4) : 1.6
            bubbles.add(
                radius: size * exp(noise.bell() * 1.1) * 0.001, level: hit.strength * 0.22 * noise.unit(),
                delay: Int(noise.unit() * noise.unit() * 0.13 * soundRate))
        }
        quiet = 0
    }

    func drip(_ radius: Float, _ level: Float, _ delay: Int) {
        bubbles.add(radius: radius * 0.001, level: level, delay: delay)
        quiet = 0
    }

    private func glide(_ from: inout Float, _ to: Float, _ share: Float) -> (start: Float, step: Float) {
        let start = from
        from += (to - from) * share
        return (start, from - start)
    }

    func render(
        toward target: Texture, listener: Listener, _ left: Samples, _ right: Samples, scratch: Samples, count: Int
    ) {
        let silent = target.rush + target.grain + target.ring * target.bubbles < 1e-6
        // Tails ring out, then an emitter with nothing to say costs nothing.
        quiet = silent ? min(quiet + count, 1 << 20) : 0
        guard quiet < Int(soundRate) else {
            heard = false
            return
        }
        if !heard {
            heard = true
            now.place = target.place
            ears.reset()
        }
        scratch.update(repeating: 0, count: count)
        let time = Float(count) / soundRate
        let share = 1 - exp(-time / 0.03)
        now.place += (target.place - now.place) * (1 - exp(-time / 0.05))
        now.tone += (target.tone - now.tone) * share
        now.width += (target.width - now.width) * share
        let rush = glide(&now.rush, target.rush, share)
        let grain = glide(&now.grain, target.grain, share)
        let each = 1 / Float(count)

        if rush.start > 1e-6 || now.rush > 1e-6 {
            filter.tune(now.tone, width: now.width)
            var level = rush.start
            for n in 0..<count {
                level += rush.step * each
                // Two or three swells a second. Quicker ones turn water and air into a buzz.
                let ripple = max(0, 1 + flutter.pass(noise.white(), 0.0003) * 36)
                scratch[n] += filter.pass(noise.white()).band * level * ripple
            }
        }
        if splash > 1e-4 {
            let centre = group == .paddle ? splashTone : splashTone * (0.55 + 0.45 * min(1, splash))
            splashFilter.tune(centre, width: 1.7)
            for n in 0..<count {
                splash *= splashFall
                opening += (splash - opening) * 0.007
                scratch[n] += splashFilter.pass(noise.white()).band * opening * opening * 0.8
            }
        } else {
            opening = 0
        }
        if spray > 1e-4 {
            for n in 0..<count {
                mist += (spray - mist) * 0.007
                scratch[n] += sprayFilter.pass(noise.white()).band * mist
                spray *= sprayFall
            }
        } else {
            mist = 0
        }
        bubbles.stream(rate: target.bubbles, radius: target.radius * 0.001, level: target.ring, count: count)
        bubbles.render(into: scratch, count: count)
        if hasGrains, grain.start > 1e-6 || now.grain > 1e-6 {
            grains?.render(
                into: scratch, count: count, gain: grain.start, step: grain.step * each, pace: target.pace)
        }
        // Turbulence against the pinna reaches just that ear, without travel through air or around the head.
        if let ear {
            let channel = ear == .left ? left : right
            for n in 0..<count { channel[n] += scratch[n] }
            return
        }
        shadow.apply(scratch, target.shade, count)
        ears.render(
            scratch, left, right, count: count, place: now.place, listener: listener, near: near, falloff: falloff,
            spread: spread)
    }
}
