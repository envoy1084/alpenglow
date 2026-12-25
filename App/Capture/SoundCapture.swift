import EngineCore
import Foundation

/// Writes what the game sounds like to a file, faster than real time and without a speaker:
/// Alpenglow --sound out.wav [--after 30] [--seconds 60] [--solo water|nature|music|interface] [--piece Afterglow]
/// [--turn-of-piece 3] [--without music] [--day 130] [--inside 1] [--boat x,z,heading]
/// [--act "drive=1:6 rudder=1,turn=1:3"]
/// and every scene argument of --capture, and what moves a film there. `--act` plays while it records, `--script` before.
enum SoundCapture {
    private static func number(_ name: String) -> Float? { Capture.value(name).flatMap(Float.init) }

    @MainActor static func runIfAsked(resources: URL) throws -> Bool {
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
                water: only("water"), paddle: only("paddle"), voice: only("voice"), speech: only("speech"),
                wildlife: only("wildlife"),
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
        let file = try SoundFile(URL(fileURLWithPath: path))
        let frames = Int((number("seconds") ?? 60) * 60)
        var piece: String?
        var course = try FilmCourse(scene, frames: frames + FilmCourse.settling)
        for frame in 0..<frames {
            if let act { scene.controls = act.controls(at: Float(frame) / 60) }
            course.lead(scene, frame + FilmCourse.settling)
            scene.update(1.0 / 60)
            course.follow(scene, frame + FilmCourse.settling)
            stage.update(scene, eye: scene.eye, dt: 1.0 / 60, waiting: true)
            if stage.score.name != piece {
                piece = stage.score.name
                print(String(format: "%.1f s: %@", Float(frame) / 60, piece ?? "silence"))
            }
            try file.add(stage.mixer)
        }
        let seconds = Double(frames) / 60
        print(String(format: "%.0f s of sound, %.1f%% of one core", seconds, file.spent / seconds * 100))
        return true
    }
}
