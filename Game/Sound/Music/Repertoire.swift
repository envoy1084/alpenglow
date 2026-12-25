import simd

/// What the lake is like now, as far as the music cares.
struct Mood {
    var hour: Float
    /// Height of the sun, -1 to 1.
    var sun: Float
    /// 0 in fair weather, 1 with lightning about.
    var storm: Float
    /// How bright the summits can burn: 0 under a closed sky.
    var clear: Float
    var speed: Float
    /// How far out on the lake the boat is, 0 to 1.
    var open: Float
    /// Share of the tour that lies behind.
    var journey: Float
    /// The paddler is upside down or in the water.
    var overboard: Bool

    struct Goal {
        var spot: SIMD2<Float>
        var distance: Float
        var revealed: Bool
        var falls: Bool
    }

    var goal: Goal?
    var flash: Float?
    var hush: Float = 0
    var programme: Score.Programme?

    var morning: Bool { hour < 13 }
}

/// A piece of the score and when it belongs.
struct Piece {
    var name: String
    /// The least that keys, strings, plucked and horn play. A tune must not go missing with its player.
    var needs: SIMD4<Float> = [0.45, 0, 0, 0]
    /// How well it suits the moment. 0 never.
    var suits: (Mood) -> Float

    private static func within(_ x: Float, _ low: Float, _ high: Float) -> Bool { x >= low && x <= high }

    static let theme = "Alpenglow"
    static let storm = "Thunderhead"
    static let falls = "WhiteFalls"

    static let all = [
        Piece(name: "Daybreak", needs: [1, 0.8, 1, 0.5]) { $0.morning && within($0.sun, -0.26, 0.10) ? 3 : 0 },
        Piece(name: "FirstLight") { $0.morning && within($0.sun, -0.06, 0.55) ? 1 : 0 },
        Piece(name: "Noonday", needs: [0.7, 1, 1, 0.4]) { within($0.sun, 0.62, 1) ? 2 : 0 },
        Piece(name: "OpenWater") { within($0.sun, 0.35, 1) ? 0.6 + $0.open : 0 },
        Piece(name: "HighMeadow", needs: [0.45, 0, 0.6, 0]) { within($0.sun, 0.4, 1) ? 1 : 0 },
        // The minutes when the lake lies in shade and the snow still burns belong to the theme alone.
        Piece(name: theme, needs: [1, 1, 0.9, 1]) {
            !$0.morning && within($0.sun, -0.07, 0.09) ? 50 * $0.clear : 0
        },
        Piece(name: "Afterglow", needs: [0.45, 0, 0, 0.9]) { !$0.morning && within($0.sun, -0.12, 0.4) ? 1 : 0 },
        Piece(name: "VillageLights", needs: [0.9, 0.7, 1, 0]) {
            $0.sun < -0.09 && ($0.hour > 19 || $0.hour < 1.2) ? 2 : 0
        },
        Piece(name: "NightLake") { $0.sun < -0.12 ? 1 : 0 },
        Piece(name: storm, needs: [1, 1, 0, 1]) { $0.storm > 0.5 ? 200 : 0 },
        // Only on coming round the point to the Giessbach.
        Piece(name: falls, needs: [0.9, 0.6, 1, 0.5]) { _ in 0 },
    ]
}
