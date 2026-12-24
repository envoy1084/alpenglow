import Metal
import os

/// Picks the internal render size that fits the display's frame budget. The
/// temporal upscaler always rebuilds the same picture, so a step is hard to see.
final class ResolutionGovernor {
    private static let steps: [Float] = [0.42, 0.46, 0.5, 0.55, 0.6, 0.67, 0.75]
    private let load = OSAllocatedUnfairLock<Double>(initialState: 0)
    private var step = 2
    private var settled = 0
    /// A share the player chose. Nil follows the frame time.
    var fixed: Float?
    /// Seconds between two frames on the display.
    var interval = 1.0 / 60

    /// A fixed fraction makes captures repeatable.
    init(fixed: Float? = nil) { self.fixed = fixed }

    var fraction: Float { fixed ?? Self.steps[step] }

    /// What a frame takes on the graphics chip of late.
    var milliseconds: Double { load.withLock { $0 } * 1000 }

    func watch(_ command: MTLCommandBuffer) {
        command.addCompletedHandler { [load] buffer in
            let time = buffer.gpuEndTime - buffer.gpuStartTime
            // A long hitch says nothing about the usual cost of a frame.
            guard time > 0, time < 0.1 else { return }
            load.withLock { $0 = $0 == 0 ? time : $0 + (time - $0) * 0.06 }
        }
    }

    /// Falls quickly when frames run late and climbs back with care, so the
    /// size does not hunt between two neighbouring steps.
    func update(within range: ClosedRange<Float>) {
        settled += 1
        while step > 0, Self.steps[step] > range.upperBound { step -= 1 }
        while step < Self.steps.count - 1, Self.steps[step] < range.lowerBound { step += 1 }
        let time = load.withLock { $0 }
        if time > interval * 0.876, step > 0, Self.steps[step - 1] >= range.lowerBound,
            settled > 45
        {
            step -= 1
            settled = 0
        } else if time > 0, time < interval * 0.63, step < Self.steps.count - 1,
            Self.steps[step + 1] <= range.upperBound, settled > 240
        {
            step += 1
            settled = 0
        }
    }
}
