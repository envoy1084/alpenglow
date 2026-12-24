import AVFoundation
import EngineCore
import Foundation

/// Writes what the game sounds like to a file, faster than real time and without a speaker:
/// Alpenglow --sound out.wav [--after 30] [--seconds 60] [--solo water|nature|music|interface] [--piece Afterglow]
/// [--turn-of-piece 3] [--without music] [--day 130] [--inside 1] [--boat x,z,heading]
/// [--act "drive=1:6 rudder=1,turn=1:3"]
/// and every scene argument of --capture. `--act` plays while it records, `--script` before.
enum SoundCapture {
    private static func number(_ name: String) -> Float? { Capture.value(name).flatMap(Float.init) }

    static func runIfAsked(resources: URL) throws -> Bool {
        guard let path = Capture.value("sound") else { return false }
        let assets = resources.appendingPathComponent("Assets")
        let lake = try LakeSurvey(assets: assets)
        let scene = try Capture.scene(lake, resources: resources)
        if let day = number("day") { scene.weather.dayOfYear = day }
        let stage = try SoundStage(lake, assets: assets)
        stage.enclosed = number("inside") ?? 0
        if let solo = Capture.value("solo") {
            func only(_ group: String) -> Float { solo == group ? 1 : 0 }
            stage.levels = Levels(
                water: only("water"), paddle: only("paddle"), voice: only("voice"), wildlife: only("wildlife"),
                nature: only("nature"), music: only("music"), interface: only("interface"))
        }
        if Capture.value("without") == "music" { stage.levels.music = 0 }
        if let boat = Capture.value("boat")?.split(separator: ",").compactMap({ Float($0) }), boat.count == 3 {
            scene.kayak.reset(at: [boat[0], boat[1]], heading: boat[2] * .pi / 180)
            scene.camera.cut()
        }
        let act = try Capture.value("act").map { try ControlScript($0) }
        if let piece = Capture.value("piece") {
            try stage.score.play(piece, turn: number("turn-of-piece").map(Int.init))
        }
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
        var spent: Duration = .zero
        var piece: String?
        for frame in 0..<frames {
            if let act { scene.controls = act.controls(at: Float(frame) / 60) }
            scene.update(1.0 / 60)
            stage.update(scene, eye: scene.eye, dt: 1.0 / 60, waiting: true)
            if stage.score.name != piece {
                piece = stage.score.name
                print(String(format: "%.1f s: %@", Float(frame) / 60, piece ?? "silence"))
            }
            spent += ContinuousClock().measure { stage.mixer.render(out[0], out[1], count: step) }
            try file.write(from: buffer)
        }
        let seconds = Double(frames) / 60
        let share = Double(spent.components.seconds) + Double(spent.components.attoseconds) * 1e-18
        print(String(format: "%.0f s of sound, %.1f%% of one core", seconds, share / seconds * 100))
        return true
    }
}
