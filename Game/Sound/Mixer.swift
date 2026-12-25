import Foundation
import os
import simd

/// Things the game asks to happen, timed from the moment the audio thread picks them up.
enum Cue {
    case shot(Shot)
    case silence(SoundGroup)
    case splash(emitter: Int, Splash, delay: Float)
    case drip(emitter: Int, radius: Float, level: Float, delay: Float)
}

/// Everything the audio thread needs to know about this moment.
struct Hearing {
    var listener = Listener()
    var levels = Levels()
    var stems = SIMD4<Float>.zero
    /// 1 when the ears are under water.
    var submerged: Float = 0
    /// 1 inside a boathouse.
    var enclosed: Float = 0
    var hush: Float = 0
}

/// Renders the soundscape. `render` runs on the audio thread and `post` on the game's thread.
final class Mixer {
    private static let block = 128
    private var window = MixWindow()
    private struct Inbox {
        var hearing = Hearing()
        var textures: [Texture] = []
        var cues: [Cue] = []
        var music: MusicStream?
    }
    private struct Pending {
        var cue: Cue
        var wait: Int
    }

    private let inbox = OSAllocatedUnfairLock(uncheckedState: Inbox())
    private let emitters: [Emitter]
    private let voices = (0..<96).map { _ in ClipVoice() }
    private var hearing = Hearing()
    private var textures: [Texture]
    private var arrived: [Cue] = []
    private var pending: [Pending] = []
    private var music: MusicStream?
    private let buses = (0..<SoundGroup.allCases.count * 2).map { _ in samples(Mixer.block) }
    private let scratch = samples(Mixer.block)
    private let gains = samples(SoundGroup.allCases.count)
    /// Sums of what is around the boat and of what is outside.
    private let near = (samples(Mixer.block), samples(Mixer.block))
    private let far = (samples(Mixer.block), samples(Mixer.block))
    private let room = Room()
    private let valley = Room(outdoors: true)
    private let send = samples(Mixer.block)
    private let hall = samples(Mixer.block)
    private let limiter = Limiter()
    private var press = RangePress()
    private var muffle = (Smooth(), Smooth(), Smooth(), Smooth())
    private var submerged: Float = 0
    private var enclosed: Float = 0

    init(_ emitters: [Emitter]) {
        self.emitters = emitters
        textures = Array(repeating: Texture(), count: emitters.count)
        arrived.reserveCapacity(512)
        pending.reserveCapacity(1024)
        inbox.withLockUnchecked {
            $0.textures = textures
            $0.cues.reserveCapacity(512)
        }
    }

    deinit {
        buses.forEach { $0.deallocate() }
        scratch.deallocate()
        send.deallocate()
        hall.deallocate()
        gains.deallocate()
        near.0.deallocate()
        near.1.deallocate()
        far.0.deallocate()
        far.1.deallocate()
    }

    func post(_ hearing: Hearing, _ textures: [Texture], _ cues: [Cue], music: MusicStream?) {
        // The old piece must not be freed on the audio thread, so the caller keeps it until the next one.
        inbox.withLockUnchecked {
            $0.hearing = hearing
            for i in textures.indices { $0.textures[i] = textures[i] }
            if $0.cues.count < 400 { $0.cues.append(contentsOf: cues) }
            $0.music = music
        }
    }

    private func collect() {
        // Never wait for the game. A missed turn is made up 3 ms later.
        _ = inbox.withLockIfAvailableUnchecked {
            hearing = $0.hearing
            for i in textures.indices { textures[i] = $0.textures[i] }
            swap(&arrived, &$0.cues)
            if music !== $0.music { music = $0.music }
        }
        for cue in arrived where pending.count < 1000 {
            let delay: Float
            switch cue {
            case .shot(let shot): delay = shot.delay
            case .silence: delay = 0
            case .splash(_, _, let time), .drip(_, _, _, let time): delay = time
            }
            pending.append(Pending(cue: cue, wait: Int(max(0, delay) * soundRate)))
        }
        arrived.removeAll(keepingCapacity: true)
    }

    private func release(_ count: Int) {
        var i = 0
        while i < pending.count {
            guard pending[i].wait < count else {
                pending[i].wait -= count
                i += 1
                continue
            }
            switch pending[i].cue {
            case .shot(let shot): voices.first { $0.free }?.start(shot)
            case .silence(let group): voices.forEach { $0.fade(group) }
            case .splash(let emitter, let splash, _): emitters[emitter].burst(splash)
            case .drip(let emitter, let radius, let level, _):
                emitters[emitter].drip(radius, level, pending[i].wait)
            }
            pending.swapAt(i, pending.count - 1)
            pending.removeLast()
        }
    }

    func render(_ left: Samples, _ right: Samples, count: Int) {
        var done = 0
        while done < count {
            let size = min(Self.block, count - done)
            collect()
            release(size)
            renderBlock(left + done, right + done, size)
            done += size
        }
    }

    private func renderBlock(_ left: Samples, _ right: Samples, _ count: Int) {
        for bus in buses { bus.update(repeating: 0, count: count) }
        for (emitter, texture) in zip(emitters, textures) {
            let bus = emitter.group(at: texture.place, listener: hearing.listener).rawValue * 2
            emitter.render(
                toward: texture, listener: hearing.listener, buses[bus], buses[bus + 1], scratch: scratch,
                count: count)
        }
        var decay: Float = 0
        send.update(repeating: 0, count: count)
        for voice in voices where !voice.free {
            let group = voice.group(listener: hearing.listener)
            let bus = group.rawValue * 2
            let seconds = voice.render(
                listener: hearing.listener, buses[bus], buses[bus + 1], scratch: scratch,
                send: send, level: gains[group.rawValue], count: count)
            decay = max(decay, seconds)
        }
        let time = Float(count) / soundRate
        let ease = 1 - exp(-time / 0.02)
        submerged += (hearing.submerged - submerged) * (1 - exp(-time / 0.05))
        enclosed += (hearing.enclosed - enclosed) * (1 - exp(-time / 0.3))
        let music = SoundGroup.music.rawValue * 2
        self.music?.render(buses[music], buses[music + 1], levels: hearing.stems, count: count)

        // Water closes over the ears: everything from the air is dull and far, the music only softens.
        let dull = Smooth.share(20000 * pow(0.018, submerged))
        let shed = Smooth.share(20000 * pow(0.07, enclosed))
        near.0.update(repeating: 0, count: count)
        near.1.update(repeating: 0, count: count)
        far.0.update(repeating: 0, count: count)
        far.1.update(repeating: 0, count: count)
        for group in SoundGroup.allCases {
            let l = buses[group.rawValue * 2]
            let r = buses[group.rawValue * 2 + 1]
            var level = hearing.levels[group] * group.trim * window[group.rank]
            if group.isOutdoors { level *= (1 - 0.75 * submerged) * (1 - 0.55 * enclosed) }
            if group == .music { level *= 1 - 0.4 * submerged }
            let step = (level - gains[group.rawValue]) * ease / Float(count)
            var gain = gains[group.rawValue]
            let sum = group.isNear ? near : far
            for n in 0..<count {
                gain += step
                l[n] *= gain
                r[n] *= gain
            }
            gains[group.rawValue] = gain
            if group.isNear || group.isOutdoors {
                for n in 0..<count {
                    sum.0[n] += l[n]
                    sum.1[n] += r[n]
                }
            }
        }
        let event = SoundGroup.event.rawValue * 2
        window.follow(body: near, event: (buses[event], buses[event + 1]), hush: hearing.hush, count: count)
        // Her words stay clear of the echo in the boathouse.
        let words = SoundGroup.speech.rawValue * 2
        for n in 0..<count {
            hall[n] = (near.0[n] + near.1[n] - buses[words][n] - buses[words + 1][n]) * 0.35
        }
        room.render(near.0, near.1, amount: enclosed, count: count, send: hall)
        valley.tail(send, far.0, far.1, seconds: decay, count: count)
        let tune = (buses[music], buses[music + 1])
        let touch = (
            buses[SoundGroup.interface.rawValue * 2], buses[SoundGroup.interface.rawValue * 2 + 1]
        )
        for n in 0..<count {
            var l = near.0[n]
            var r = near.1[n]
            l += muffle.2.pass(far.0[n], shed)
            r += muffle.3.pass(far.1[n], shed)
            l = muffle.0.pass(l, dull)
            r = muffle.1.pass(r, dull)
            // Under water sound reaches both ears at once through the skull, so all direction goes.
            let middle = (l + r) * 0.5
            l += (middle - l) * submerged * 0.85
            r += (middle - r) * submerged * 0.85
            left[n] = l + tune.0[n] + touch.0[n]
            right[n] = r + tune.1[n] + touch.1[n]
        }
        finish(left, right, count)
        limiter.render(left, right, count: count)
    }

    private func finish(_ left: Samples, _ right: Samples, _ count: Int) {
        press.render(left, right, count: count, amount: hearing.levels.press)
        let master = hearing.levels.master
        for n in 0..<count {
            if hearing.levels.mono { left[n] = (left[n] + right[n]) * 0.5 }
            left[n] *= master
            right[n] = hearing.levels.mono ? left[n] : right[n] * master
        }
    }
}
