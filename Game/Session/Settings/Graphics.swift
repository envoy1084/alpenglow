extension Settings {
    /// What the picture is made of. Each part can be set by itself, and a look sets them together. See Look.swift.
    struct Graphics: Codable, Equatable {
        enum Level: String, Codable, CaseIterable, Comparable {
            case low, medium, high, ultra

            static func < (a: Level, b: Level) -> Bool {
                Level.allCases.firstIndex(of: a)! < Level.allCases.firstIndex(of: b)!
            }
        }

        /// Whether things close together shade and light each other, and how closely it is looked at.
        enum NearLight: String, Codable, CaseIterable {
            case off, shadows, on, fine

            /// Files of earlier versions say true or false.
            init(from decoder: Decoder) throws {
                let value = try decoder.singleValueContainer()
                if let isOn = try? value.decode(Bool.self) {
                    self = isOn ? .on : .off
                } else if let known = Self(rawValue: try value.decode(String.self)) {
                    self = known
                } else {
                    throw DecodingError.dataCorruptedError(in: value, debugDescription: "No such light.")
                }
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
        var nearLight = NearLight.on
        /// Read when the game starts.
        var textures = Level.ultra

        var motionBlur: Float = 0.5
        var depthOfField = true
        var glare: Float = 1
        var vignette: Float = 1
        var filmGrain: Float = 0
        var lensDrops: Float = 1
    }
}
