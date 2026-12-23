import AVFoundation

/// Sends the mixer to the Mac's current output, and comes back after headphones go in or out.
final class SoundOutput {
    private let engine = AVAudioEngine()
    private var watch: NSObjectProtocol?

    init(_ mixer: Mixer) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Double(soundRate), channels: 2) else {
            throw BuildError.resource("No stereo output format.")
        }
        let source = AVAudioSourceNode(format: format) { _, _, count, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            guard buffers.count == 2, let left = buffers[0].mData, let right = buffers[1].mData else { return -50 }
            mixer.render(
                left.assumingMemoryBound(to: Float.self), right.assumingMemoryBound(to: Float.self),
                count: Int(count))
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        try engine.start()
        watch = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            // Without a device there is nothing to play to. The next change tries again.
            try? self?.engine.start()
        }
    }

    deinit {
        if let watch { NotificationCenter.default.removeObserver(watch) }
        engine.stop()
    }

    func pause() { engine.pause() }
    func resume() throws { try engine.start() }
}
