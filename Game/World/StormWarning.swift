import Foundation

/// The orange lamp ashore. 40 flashes a minute: strong wind may come. 90: it is coming, get off the lake.
enum StormWarning: Float {
    case off = 0
    case caution = 40
    case storm = 90

    /// As the lake police do it: caution from about 25 knots in the gusts, storm from 33.
    init(wind: Float) {
        let gust = wind * 1.5
        self = gust > 17 ? .storm : gust > 12.9 ? .caution : .off
    }

    /// Brightness of the lamp, 0 to 1. A turning mirror sweeps past in a tenth of a second.
    func lamp(_ time: Float) -> Float {
        guard self != .off else { return 0 }
        let turn = (time * rawValue / 60).truncatingRemainder(dividingBy: 1) - 0.5
        return exp(-pow(turn * 60 / rawValue / 0.06, 2))
    }
}
