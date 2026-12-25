import EngineCore
import Foundation
import Metal
import QuartzCore

/// Walks through every page of the menu without a window and tells what each costs, with the way there:
/// Alpenglow --lobby out.txt --size 3024x1964 [--preset low] [--rest 1.5]
/// One line for each page: the milliseconds between two finished frames, then the world's step and the drawing
/// commands on the processor. A mean and the worst of the first second, then of the time after it.
@MainActor
enum LobbyTimes {
    private static let pages: [(String, Interface.Page)] =
        [
            ("main", .main), ("trip", .trip(.guided)), ("free", .trip(.free)), ("map", .map), ("boat", .boat),
            ("journal", .journal), ("credits", .credits), ("find", .find), ("strokes", .keys(.strokes)),
            ("keys", .keys(.hands)), ("pad", .keys(.pad)),
        ] + SettingPage.allCases.map { ($0.rawValue, .settings($0)) }

    static func runIfAsked(resources: URL) throws -> Bool {
        guard let path = Capture.value("lobby") else { return false }
        try ScreenCapture.open(resources) { director, output in
            director.interface.isStill = false
            director.world?.renderer.governor.fixed = Capture.value("scale").flatMap(Float.init)
            director.showMenu()
            var text =
                "page      frame: first second, worst | after, worst  || step: mean worst | drawing: mean worst\n"
            for (name, page) in pages {
                if director.interface.page != .main { director.interface.show(.main) }
                _ = try walk(director, output, seconds: 1.2)
                if page != .main { director.interface.open(page) }
                let arriving = try walk(director, output, seconds: 1)
                let resting = try walk(
                    director, output, seconds: Capture.value("rest").flatMap(Double.init) ?? 1.5)
                let all = arriving + resting
                text += name.padding(toLength: 9, withPad: " ", startingAt: 0)
                text += sum(arriving.map(\.gap)) + " |" + sum(resting.map(\.gap)) + "  ||"
                text += sum(all.map(\.step)) + " |" + sum(all.map(\.drawing))
                text += String(format: "  || drawn at %.2f\n", director.world?.renderer.governor.fraction ?? 0)
            }
            try text.write(toFile: path, atomically: true, encoding: .utf8)
            print(text)
        }
        return true
    }

    private struct Row { var gap, step, drawing: Double }

    private static func sum(_ times: [Double]) -> String {
        String(format: "%7.2f %7.2f", times.reduce(0, +) / Double(max(1, times.count)), times.max() ?? 0)
    }

    /// The clock runs as fast as the frames come, as it does behind the window.
    private static func walk(_ director: Director, _ output: MTLTexture, seconds: Double) throws -> [Row] {
        var rows: [Row] = []
        var commands: [MTLCommandBuffer] = []
        let end = CACurrentMediaTime() + seconds
        var wasInRoom: Bool?
        var before = CACurrentMediaTime()
        while CACurrentMediaTime() < end {
            let began = CACurrentMediaTime()
            let dt = min(0.05, began - before)
            before = began
            director.tick(Float(dt))
            // As the window does.
            if director.isInRoom != wasInRoom {
                wasInRoom = director.isInRoom
                director.adoptPicture()
            }
            let stepped = CACurrentMediaTime()
            guard let command = try director.draw(Float(dt), to: output) else { continue }
            rows.append(
                Row(gap: 0, step: (stepped - began) * 1000, drawing: (CACurrentMediaTime() - stepped) * 1000))
            commands.append(command)
            RunLoop.main.run(until: Date())
        }
        commands.last?.waitUntilCompleted()
        for index in rows.indices.dropFirst() {
            rows[index].gap = (commands[index].gpuEndTime - commands[index - 1].gpuEndTime) * 1000
        }
        return Array(rows.dropFirst())
    }
}
