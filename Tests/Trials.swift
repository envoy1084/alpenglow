import EngineCore
import Foundation
import simd

/// Sea trials on flat, windless water, checked against measured boats.
@main
enum Trials {
    static var failures = 0
    /// Loaded once for all trials.
    private static var place: (lake: LakeSurvey, around: FreeSpace)?

    static func check(_ name: String, _ value: Float, _ range: ClosedRange<Float>, _ unit: String) {
        let good = range.contains(value)
        if !good { failures += 1 }
        print(
            String(
                format: "%@ %@: %.3f %@ (%.3g to %.3g)", good ? "pass" : "FAIL", name, value, unit,
                range.lowerBound, range.upperBound))
    }

    static func calm() throws -> Scene {
        let assets = URL(fileURLWithPath: "Assets")
        let lake = try place?.lake ?? LakeSurvey(assets: assets)
        let scene = try Scene(lake, assets: assets, around: place?.around)
        place = (lake, scene.around)
        scene.weather.windSpeed = 0
        scene.weather.windSpeed = 0.0001
        return scene
    }

    static func run(_ scene: Scene, _ seconds: Float, _ each: (Float) -> Void = { _ in }) {
        for i in 0..<Int(seconds * 60) {
            scene.update(1.0 / 60)
            each(Float(i) / 60)
        }
    }

    /// Runs the trials named in the arguments, or all of them.
    static func main() throws {
        let trials: [(name: String, run: () throws -> Void)] = [
            ("menu", menu), ("settings", settings), ("input", input), ("strokes", strokes), ("keys", keys),
            ("trip", trip), ("journal", journal),
            ("cameras", cameras),
            ("kayak", kayak), ("outfit", outfit),
            ("world", world), ("handling", handling), ("capsizes", capsizes), ("shore", shore),
            ("wildlife", wildlife), ("events", events), ("steering", steering),
        ]
        let asked = CommandLine.arguments.dropFirst()
        if let odd = asked.first(where: { name in !trials.contains { $0.name == name } }) {
            print("No trial is called \(odd). There are \(trials.map(\.name).joined(separator: ", ")).")
            exit(2)
        }
        for trial in trials where asked.isEmpty || asked.contains(trial.name) { try trial.run() }
        if failures > 0 { exit(1) }
    }
}
