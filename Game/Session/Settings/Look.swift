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
            case .low: .sixty
            case .medium, .high: .forty
            case .ultra: .thirty
            }
    }
}
