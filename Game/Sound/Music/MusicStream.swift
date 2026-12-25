import AVFoundation
import Synchronization

/// Plays the stems of one piece in step from disk. A background queue fills a ring that the audio thread empties.
final class MusicStream {
    static let stems = 4
    private static let size = 1 << 17
    private static let chunk = 1 << 13

    private let ring = samples(MusicStream.size * MusicStream.stems * 2)
    private let written = Atomic<Int>(0)
    private let played = Atomic<Int>(0)
    /// Frame of the ring at which the piece ends.
    private let end = Atomic<Int>(.max)
    private let filling = Atomic<Bool>(false)
    private let queue = DispatchQueue(label: "Alpenglow music", qos: .userInitiated)
    private let files: [AVAudioFile]
    private let buffer: AVAudioPCMBuffer
    private let gains = samples(MusicStream.stems)

    private let origin: Float

    init(_ urls: [URL], from seconds: Float = 0) throws {
        origin = seconds
        files = try urls.prefix(Self.stems).map { try AVAudioFile(forReading: $0) }
        guard let format = files.first?.processingFormat, format.sampleRate == Double(soundRate),
            files.allSatisfy({ $0.processingFormat == format }), format.channelCount == 2,
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.chunk))
        else { throw BuildError.resource("A piece in Assets/Sound/Score is not 48 kHz stereo.") }
        if seconds > 0 {
            for file in files { file.framePosition = AVAudioFramePosition(seconds * soundRate) }
        }
        self.buffer = buffer
        fill()
    }

    deinit {
        ring.deallocate()
        gains.deallocate()
    }

    var finished: Bool { played.load(ordering: .acquiring) >= end.load(ordering: .acquiring) }
    var seconds: Float { origin + Float(played.load(ordering: .relaxed)) / soundRate }

    /// Call often from the game's thread. It returns at once.
    func refill(waiting: Bool) {
        if waiting { return queue.sync { fill() } }
        guard !filling.exchange(true, ordering: .acquiringAndReleasing) else { return }
        queue.async { [self] in
            fill()
            filling.store(false, ordering: .releasing)
        }
    }

    private func fill() {
        while end.load(ordering: .relaxed) == .max {
            let start = written.load(ordering: .relaxed)
            guard start - played.load(ordering: .acquiring) <= Self.size - Self.chunk else { return }
            var most = 0
            for stem in 0..<Self.stems {
                var count = 0
                // A short or damaged stem falls silent. The others go on.
                if stem < files.count, files[stem].framePosition < files[stem].length,
                    (try? files[stem].read(into: buffer, frameCount: AVAudioFrameCount(Self.chunk))) != nil
                {
                    count = Int(buffer.frameLength)
                }
                most = max(most, count)
                for side in 0..<2 {
                    let source = count > 0 ? buffer.floatChannelData?[side] : nil
                    for n in 0..<Self.chunk {
                        let at = ((start + n) & (Self.size - 1)) * Self.stems * 2 + stem * 2 + side
                        ring[at] = n < count ? source?[n] ?? 0 : 0
                    }
                }
            }
            written.store(start + Self.chunk, ordering: .releasing)
            if most < Self.chunk { end.store(start + most, ordering: .releasing) }
        }
    }

    /// Audio thread. Adds the piece with each stem at its own level. The score makes the slow turns, this only keeps them smooth.
    func render(_ left: Samples, _ right: Samples, levels: SIMD4<Float>, count: Int) {
        let start = played.load(ordering: .relaxed)
        let ready = min(count, written.load(ordering: .acquiring) - start)
        guard ready > 0 else { return }
        let share: Float = 1 / (0.06 * soundRate)
        for n in 0..<ready {
            let at = ((start + n) & (Self.size - 1)) * Self.stems * 2
            for stem in 0..<Self.stems {
                gains[stem] += (levels[stem] - gains[stem]) * share
                left[n] += ring[at + stem * 2] * gains[stem]
                right[n] += ring[at + stem * 2 + 1] * gains[stem]
            }
        }
        played.store(start + ready, ordering: .releasing)
    }
}
