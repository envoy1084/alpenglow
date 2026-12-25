import EngineMetal
import Foundation
import Metal
import QuartzCore

/// The times of single frames, to find out what a slow one did that the others did not. `--times list.txt` writes one
/// line for each frame of a capture: its number, milliseconds since the frame before was finished, on the graphics
/// chip, for the world's step and for the drawing commands, then the drawn share of the size and by how many frames the
/// lake's mirror waits longer. With `--passes` its passes follow, each as `name=ms`.
final class FrameTimes {
    private struct Row {
        let frame: Int
        let command: MTLCommandBuffer
        let world, drawing: Double
        let share: Float
        let relief: Int
        var passes: [String: PassTimer.Span] = [:]
    }

    private let file: URL
    private var rows: [Row] = []

    init?(_ path: String?) {
        guard let path else { return nil }
        file = URL(fileURLWithPath: path)
    }

    /// The times are seconds as `CACurrentMediaTime` counts them.
    func add(
        _ frame: Int, _ command: MTLCommandBuffer, began: Double, stepped: Double, drawn: Double, share: Float,
        relief: Int
    ) {
        rows.append(
            Row(
                frame: frame, command: command, world: (stepped - began) * 1000, drawing: (drawn - stepped) * 1000,
                share: share, relief: relief))
    }

    /// Call once the last frame's passes are known.
    func add(_ passes: [String: PassTimer.Span]) {
        guard let last = rows.indices.last else { return }
        rows[last].passes = passes
    }

    /// Call when all frames have completed.
    func write() throws {
        var text = "frame gap gpu world drawing share relief\n"
        for (index, row) in rows.enumerated() {
            let end = row.command.gpuEndTime
            let gap = index > 0 ? (end - rows[index - 1].command.gpuEndTime) * 1000 : 0
            text += String(
                format: "%d %.2f %.2f %.2f %.2f %.2f %d", row.frame, gap, (end - row.command.gpuStartTime) * 1000,
                row.world, row.drawing, row.share, row.relief)
            for (name, span) in row.passes.sorted(by: { $0.key < $1.key }) {
                text += String(
                    format: " %@=%.2f", name.replacing(" ", with: "_"), span.work + span.fragments)
            }
            text += "\n"
        }
        try text.write(to: file, atomically: true, encoding: .utf8)
    }
}
