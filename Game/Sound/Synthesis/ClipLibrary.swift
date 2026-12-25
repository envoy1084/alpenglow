import AVFoundation

/// One recording in memory, mono at the engine's rate. Lives as long as the library.
struct Clip {
    let data: Samples
    let count: Int
    var seconds: Float { Float(count) / soundRate }
}

/// Every clip that Art/Sound/clips.py wrote, by name: "Chaffinch" holds Chaffinch-1.wav, Chaffinch-2.wav...
final class ClipLibrary {
    private let clips: [String: [Clip]]

    /// Files that are not numbered go by their whole name.
    init(_ folder: URL, isNumbered: Bool = true) throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
        var found: [String: [Clip]] = [:]
        for url in files {
            let file = try AVAudioFile(forReading: url)
            let count = Int(file.length)
            guard file.processingFormat.sampleRate == Double(soundRate), count > 1,
                let buffer = AVAudioPCMBuffer(
                    pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count))
            else { throw BuildError.resource("\(url.lastPathComponent) is not a 48 kHz clip.") }
            try file.read(into: buffer)
            guard let source = buffer.floatChannelData?[0] else {
                throw BuildError.resource("\(url.lastPathComponent) could not be read.")
            }
            let data = samples(count)
            data.update(from: source, count: count)
            let stem = url.deletingPathExtension().lastPathComponent
            let name = isNumbered ? String(stem.split(separator: "-")[0]) : stem
            found[name, default: []].append(Clip(data: data, count: count))
        }
        clips = found
    }

    deinit { for clip in clips.values.joined() { clip.data.deallocate() } }

    func all(_ name: String) throws -> [Clip] {
        guard let list = clips[name] else {
            throw BuildError.resource("Assets/Sound has no \(name). Run Art/Sound/clips.py.")
        }
        return list
    }

    subscript(name: String) -> Clip? { clips[name]?.first }

    func first(_ name: String) throws -> Clip { try all(name)[0] }
}
