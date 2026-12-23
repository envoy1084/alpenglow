import AVFoundation
import EngineCore
import Foundation

/// Writes what the game sounds like to a file, faster than real time and without a speaker:
/// Alpenglow --sound out.wav [--after 30] [--seconds 60] [--solo water|nature|music|interface] [--piece Afterglow]
/// [--day 130] [--rain 0.6] [--storm 1] [--inside 1] [--rest 20] and every scene argument of --capture.
enum SoundCapture {
    private static func number(_ name: String) -> Float? { Capture.value(name).flatMap(Float.init) }

    static func runIfAsked(resources: URL) throws -> Bool {
        guard let path = Capture.value("sound") else { return false }
        let assets = resources.appendingPathComponent("Assets")
        let lake = try LakeSurvey(assets: assets)
        let scene = try Capture.scene(lake, resources: resources)
        if let day = number("day") { scene.weather.dayOfYear = day }
        let stage = try SoundStage(lake, assets: assets)
        stage.rain = number("rain") ?? 0
        stage.storm = number("storm") ?? 0
        stage.enclosed = number("inside") ?? 0
        if let solo = Capture.value("solo") {
            stage.levels = Levels(
                water: solo == "water" ? 1 : 0, nature: solo == "nature" ? 1 : 0, music: solo == "music" ? 1 : 0,
                interface: solo == "interface" ? 1 : 0)
        }
        if let piece = Capture.value("piece") { try stage.score.play(piece) }
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Double(soundRate), AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24,
        ]
        let file = try AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: settings)
        let step = Int(soundRate) / 60
        guard
            let buffer = AVAudioPCMBuffer(
                pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(step)),
            let out = buffer.floatChannelData
        else { throw BuildError.resource("No memory for the sound.") }
        buffer.frameLength = AVAudioFrameCount(step)
        let frames = Int((number("seconds") ?? 60) * 60)
        // Stop paddling after this many seconds.
        let rest = number("rest").map { Int($0 * 60) } ?? .max
        var spent: Duration = .zero
        for frame in 0..<frames {
            if frame == rest { scene.controls = Controls() }
            scene.update(1.0 / 60)
            stage.update(scene, eye: scene.eye, dt: 1.0 / 60, waiting: true)
            spent += ContinuousClock().measure { stage.mixer.render(out[0], out[1], count: step) }
            try file.write(from: buffer)
        }
        let seconds = Double(frames) / 60
        let share = Double(spent.components.seconds) + Double(spent.components.attoseconds) * 1e-18
        print(String(format: "%.0f s of sound, %.1f%% of one core", seconds, share / seconds * 100))
        return true
    }
}
