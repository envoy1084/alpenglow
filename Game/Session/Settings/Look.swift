/// The four looks. Each sets everything that costs time, and how many pictures a second it is made for.
extension Settings {
    /// Nil for the player's own mix. The look of the lens and the pictures a second are taste, so a look keeps its
    /// name when they change.
    var look: Graphics.Level? {
        Graphics.Level.allCases.first { level in
            var other = self
            other.choose(level)
            other.display.frameLimit = display.frameLimit
            return other == self
        }
    }

    mutating func choose(_ level: Graphics.Level) {
        graphics.treeDistance = level
        graphics.treeDensity =
            switch level {
            case .low: 0.7
            case .medium: 0.85
            case .high, .ultra: 1
            }
        (graphics.ground, graphics.buildings, graphics.spray, graphics.clouds) = (level, level, level, level)
        (graphics.shadows, graphics.reflections) = (level, level)
        (graphics.water, graphics.waterSimulation) = (level, level)
        graphics.textures = level == .high ? .ultra : level
        graphics.nearLight = level == .low ? .off : level == .ultra ? .fine : .on
        (display.resolution, display.fewest) = (.automatic, level)
        display.upscaling = level < .high ? .performance : .balanced
        display.frameLimit =
            switch level {
            case .low: .eighty
            case .medium, .high: .forty
            case .ultra: .thirty
            }
    }

    /// Milliseconds a frame takes on one Mac: the opening as `FirstLook` measures it, and each look at the smallest
    /// share it may draw, where the lake costs most. Another Mac is faster or slower by one factor.
    private static let known: (opening: Double, looks: [Graphics.Level: Double]) = (
        21.9, [.low: 13.3, .medium: 21.7, .high: 26.7, .ultra: 35.3]
    )
    /// Milliseconds of a second's pictures that may run over. The times are from the dearest spot of the shore, and few
    /// pictures late there are better than a poorer look everywhere.
    private static let slack = 80.0

    /// Whether this Mac is too slow for the look and the pictures a second that are chosen. Nobody knows for a mix.
    func stutters(on refresh: Int, step: Double? = nil) -> Bool {
        guard let pace = display.pace, let look, let cost = Self.known.looks[look] else { return false }
        let rate = display.frameLimit.rate(on: refresh, step: step)
        return cost * pace / Self.known.opening * Double(rate) > 1000 + Self.slack
    }

    /// Chooses the richest look that keeps its pace on a Mac that takes `milliseconds` for the opening. One that has
    /// time left after the richest shows more pictures a second.
    mutating func suit(_ milliseconds: Double, refresh: Int, step: Double? = nil) {
        func keeps(_ level: Graphics.Level, _ limit: Display.FrameLimit) -> Bool {
            guard let cost = Self.known.looks[level] else { return false }
            let rate = limit.rate(on: refresh, step: step)
            return cost * milliseconds / Self.known.opening * Double(rate) < 1000 + Self.slack
        }
        choose(.low)
        if !keeps(.low, .eighty) { display.frameLimit = .sixty }
        for level in [Graphics.Level.medium, .high, .ultra] {
            var next = self
            next.choose(level)
            // Thirty a second is for the player to choose, not for the game.
            if keeps(level, level == .ultra ? .forty : next.display.frameLimit) { self = next }
        }
        guard look == .ultra else { return }
        for limit in [Display.FrameLimit.forty, .sixty] where keeps(.ultra, limit) { display.frameLimit = limit }
    }
}
