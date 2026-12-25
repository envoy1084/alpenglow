import Metal
import os

/// Draws as finely as the graphics chip can in the time a frame may take. See `DrawnShare` for how it decides.
final class ResolutionGovernor {
    private struct Reading {
        let seconds: Double
        let share: Float
        let relief: Int
    }
    private struct News {
        var readings: [Reading] = []
        var lastEnd = 0.0
    }

    private let news = OSAllocatedUnfairLock(initialState: News())
    private var steering = DrawnShare()
    /// Draws at one share whatever it takes, so that captures can be compared.
    var fixed: Float?
    /// Seconds between two frames on the display.
    var interval = 1.0 / 60

    init(fixed: Float? = nil) { self.fixed = fixed }

    var fraction: Float { fixed ?? steering.share }

    /// How many frames later than asked for the lake's mirror and the shade on the bank come.
    var relief: Int { fixed == nil ? steering.relief : 0 }

    /// What nine of ten frames should stay under: 14.5 ms for 60 pictures a second, 22.5 for 40.
    private var aim: Double { interval * (interval < 0.02 ? 0.87 : 0.9) }

    func watch(_ command: MTLCommandBuffer) {
        let (share, relief) = (fraction, relief)
        command.addCompletedHandler { [news] buffer in
            let (start, end) = (buffer.gpuStartTime, buffer.gpuEndTime)
            news.withLock { news in
                // Frames overlap on the chip. What this one cost is the time by which it kept it busy for longer.
                let seconds = end - max(start, news.lastEnd)
                news.lastEnd = max(end, news.lastEnd)
                // A long hitch says nothing about the usual cost of a frame.
                guard seconds > 0, seconds < 0.1 else { return }
                news.readings.append(Reading(seconds: seconds, share: share, relief: relief))
            }
        }
    }

    /// Call once before each frame.
    func update(within range: ClosedRange<Float>) {
        let readings = news.withLock { news in
            defer { news.readings = [] }
            return news.readings
        }
        for reading in readings { steering.add(reading.seconds, share: reading.share, relief: reading.relief) }
        steering.steer(within: range, aim: aim)
    }
}
