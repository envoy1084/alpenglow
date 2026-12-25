extension Settings {
    /// Loudness of each group of sounds, 0 to 1, and how they reach the ears.
    struct Volumes: Codable, Equatable {
        enum Range: String, Codable, CaseIterable {
            case night, speakers, headphones

            /// How hard quiet and loud are pressed together. 0 leaves them as they are.
            var press: Float {
                switch self {
                case .night: 0.7
                case .speakers: 0.3
                case .headphones: 0
                }
            }
        }

        var master: Float = 0.8
        var water: Float = 0.8
        var paddle: Float = 0.8
        var voice: Float = 0.8
        var speech: Float = 0.9
        var wildlife: Float = 0.8
        var nature: Float = 0.8
        var music: Float = 0.6
        var interface: Float = 0.8
        var range = Range.headphones
        var mono = false
        var headTracking = false
        var silentInBackground = true
    }
}
