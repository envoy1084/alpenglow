import EngineCore
import Foundation

/// What the time of year does to the land and the lake.
extension Weather {
    /// Mid July. Whatever plays by a script has its hours written for this day.
    static let written: Float = 196

    private func ramp(_ from: Float, _ to: Float) -> Float {
        let t = min(1, max(0, (dayOfYear - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }

    /// 0 while the woods are green, 1 when the last beech has turned.
    var autumn: Float { ramp(238, 298) }
    /// 1 in the weeks after the leaves came out, while they are thin and light.
    var spring: Float { 1 - ramp(118, 168) }
    /// How much milk the glaciers send down: most in high summer.
    var melt: Float { ramp(125, 180) * (1 - ramp(238, 300)) }

    /// Clock hours of noon and from noon to sunset, as the sun runs on this day.
    private var arc: (noon: Float, half: Float) {
        var probe = self
        func height(_ hour: Float) -> Float {
            probe.hour = hour
            return probe.sun.y
        }
        func crossing(_ up: Float, _ down: Float) -> Float {
            var (high, low) = (up, down)
            for _ in 0..<20 {
                let middle = (high + low) / 2
                if height(middle) > 0 { high = middle } else { low = middle }
            }
            return (high + low) / 2
        }
        let (rise, set) = (crossing(13.4, 2), crossing(13.4, 25))
        return ((rise + set) / 2, (set - rise) / 2)
    }

    /// The hour at which this day looks as `hour` did on the day `other`: dawn stays dawn, however late it comes.
    func hour(like hour: Float, on other: Float = written) -> Float {
        if dayOfYear == other { return hour }
        var then = self
        then.dayOfYear = other
        let (old, new) = (then.arc, arc)
        let away = hour - old.noon
        // The sun sinks as fast after it has set, so only the day itself is shortened.
        let inside = min(old.half, max(-old.half, away))
        return new.noon + inside * new.half / old.half + (away - inside)
    }
}
