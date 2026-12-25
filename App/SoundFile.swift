import AVFoundation

/// Writes what the mixer plays to a file, one picture's worth at a time and without a speaker.
final class SoundFile {
    private let file: AVAudioFile
    private let buffer: AVAudioPCMBuffer
    private let step = Int(soundRate) / 60
    /// Seconds the mixer has worked so far.
    private(set) var spent = 0.0

    init(_ url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Double(soundRate), AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24,
        ]
        file = try AVAudioFile(forWriting: url, settings: settings)
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(step))
        else { throw BuildError.resource("No memory for the sound.") }
        buffer.frameLength = AVAudioFrameCount(step)
        self.buffer = buffer
    }

    /// The next sixtieth of a second.
    func add(_ mixer: Mixer) throws {
        guard let out = buffer.floatChannelData else { return }
        let took = ContinuousClock().measure { mixer.render(out[0], out[1], count: step) }
        spent += Double(took.components.seconds) + Double(took.components.attoseconds) * 1e-18
        try file.write(from: buffer)
    }
}
