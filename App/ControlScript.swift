import Foundation

/// What to ask of the boat and for how long, so a capture can show the middle of a stroke:
/// "drive=1:6 rudder=1,turn=-1:1.5" paddles for six seconds, then trails a rudder for one and a half.
/// "pry=left:2" names the stroke and its side.
struct ControlScript {
    private var steps: [(controls: Controls, seconds: Float)] = []

    init(_ text: String) throws {
        for step in text.split(separator: " ") {
            let parts = step.split(separator: ":")
            guard parts.count == 2, let seconds = Float(parts[1]) else { throw Self.unreadable(step) }
            var controls = Controls()
            for ask in parts[0].split(separator: ",") where ask != "rest" {
                let pair = ask.split(separator: "=")
                if pair.count == 2, let stroke = Paddler.Stroke(rawValue: String(pair[0])),
                    let side = [Substring("left"): Side.left, "right": .right][pair[1]]
                {
                    controls.direct = true
                    controls.order = StrokeOrder(choice: StrokeChoice(stroke, side), power: 0.62)
                    continue
                }
                guard pair.count == 2, let value = Float(pair[1]) else { throw Self.unreadable(step) }
                switch pair[0] {
                case "drive": controls.drive = value
                case "turn": controls.turn = value
                case "edge": controls.edge = value
                case "pitch": controls.pitch = value
                case "slide": controls.slide = value
                case "skeg": controls.skeg = value
                case "assist": controls.assist = value
                case "rudder": controls.rudder = value > 0
                case "brace": controls.brace = value > 0
                case "sprint": controls.sprint = value > 0
                case "roll": controls.roll = value > 0
                case "exit": controls.exit = value > 0
                default: throw Self.unreadable(step)
                }
            }
            steps.append((controls, seconds))
        }
    }

    private static func unreadable(_ step: Substring) -> BuildError { .resource("Cannot read the step \(step).") }

    /// What is asked for after this many seconds. The last step holds on.
    func controls(at time: Float) -> Controls {
        var left = time
        for step in steps {
            if left < step.seconds { return step.controls }
            left -= step.seconds
        }
        return steps.last?.controls ?? Controls()
    }

    /// Leaves the last controls set, so the frames that follow carry on.
    func play(_ scene: Scene) {
        for step in steps {
            scene.controls = step.controls
            for _ in 0..<Int(step.seconds * 60) { scene.update(1.0 / 60) }
        }
    }
}
