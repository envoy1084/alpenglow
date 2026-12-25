extension Settings {
    /// What the picture is made of. Each part can be set by itself, and a preset sets them together.
    struct Graphics: Codable, Equatable {
        enum Level: String, Codable, CaseIterable, Comparable {
            case low, medium, high, ultra

            static func < (a: Level, b: Level) -> Bool {
                Level.allCases.firstIndex(of: a)! < Level.allCases.firstIndex(of: b)!
            }
        }

        var treeDistance = Level.high
        /// Share of the trees beyond the shore that stand.
        var treeDensity: Float = 1
        var ground = Level.high
        var shadows = Level.high
        var reflections = Level.high
        var water = Level.high
        var waterSimulation = Level.high
        var spray = Level.high
        var clouds = Level.high
        var buildings = Level.high
        /// Things close together shade and light each other.
        var nearLight = true
        /// Read when the game starts.
        var textures = Level.ultra

        var motionBlur: Float = 1
        var depthOfField = true
        var glare: Float = 1
        var vignette: Float = 1
        var filmGrain: Float = 0
        var lensDrops: Float = 1

        enum Preset: String, CaseIterable { case low, medium, high, ultra, custom }

        /// Nothing the preset changes: the look of the lens is taste, not cost.
        var preset: Preset {
            for level in Level.allCases where matches(level) { return Preset(rawValue: level.rawValue)! }
            return .custom
        }

        mutating func choose(_ level: Level) {
            (treeDistance, ground, shadows, reflections, water) = (level, level, level, level, level)
            (waterSimulation, spray, clouds, buildings) = (level, level, level, level)
            textures = level == .high ? .ultra : level
            nearLight = level != .low
            treeDensity = Self.density(level)
        }

        private static func density(_ level: Level) -> Float {
            switch level {
            case .low: 0.7
            case .medium: 0.85
            case .high, .ultra: 1
            }
        }

        private func matches(_ level: Level) -> Bool {
            var other = self
            other.choose(level)
            return other == self
        }
    }
}
