import Foundation

/// Everything the player can choose. Saved between runs, read by the picture, the boat and the sound.
struct Settings: Codable, Equatable {
    /// Loudness of each group of sounds, 0 to 1.
    struct Volumes: Codable, Equatable {
        var master: Float = 0.8
        var water: Float = 0.8
        var nature: Float = 0.8
        var music: Float = 0.6
    }

    enum Sharpness: String, Codable, CaseIterable {
        case automatic, light, balanced, high, full

        /// Share of the panel's width and height that is drawn. Nil follows the frame time.
        var scale: Float? {
            switch self {
            case .automatic: nil
            case .light: 0.42
            case .balanced: 0.5
            case .high: 0.67
            case .full: 0.85
            }
        }
    }

    enum Units: String, Codable, CaseIterable { case metric, nautical }

    /// How much the boat helps.
    enum Assist: String, Codable, CaseIterable {
        case steady, natural, full

        /// 1 the most help with balance, 0 none.
        var amount: Float {
            switch self {
            case .steady: 1
            case .natural: 0.85
            case .full: 0
            }
        }
    }

    /// Who chooses the stroke: the paddler, for a wish to go somewhere, or the player, stroke by stroke.
    enum ControlMode: String, Codable, CaseIterable { case simple, advanced }

    enum Readouts: String, Codable, CaseIterable { case fading, always, hidden }

    enum TextSize: String, Codable, CaseIterable {
        case standard, large, largest

        var scale: Double {
            switch self {
            case .standard: 1
            case .large: 1.2
            case .largest: 1.4
            }
        }
    }

    var volumes = Volumes()
    var outing = Outing()
    var sharpness = Sharpness.automatic
    var framesPerSecond = 60
    var fullScreen = true
    var view = CameraRig.View.chase
    var fieldOfView: Float = 1
    var units = Units.metric
    var readouts = Readouts.fading
    var assist = Assist.natural
    var controlMode = ControlMode.simple
    var lookSpeed: Float = 1
    var invertLook = false
    var rumble: Float = 0.8
    var reduceMotion = false
    var subtitles = true
    var textSize = TextSize.standard
    var subtitleSize = TextSize.standard

    init() {}

    /// Files from older versions lack newer settings. Those keep their defaults.
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ value: inout Value) {
            // An unknown choice from a newer version falls back to the default too.
            if let saved = try? box.decode(Value.self, forKey: key) { value = saved }
        }
        read(.volumes, &volumes)
        read(.outing, &outing)
        read(.sharpness, &sharpness)
        read(.framesPerSecond, &framesPerSecond)
        read(.fullScreen, &fullScreen)
        read(.view, &view)
        read(.fieldOfView, &fieldOfView)
        read(.units, &units)
        read(.readouts, &readouts)
        read(.assist, &assist)
        read(.controlMode, &controlMode)
        read(.lookSpeed, &lookSpeed)
        read(.invertLook, &invertLook)
        read(.rumble, &rumble)
        read(.reduceMotion, &reduceMotion)
        read(.subtitles, &subtitles)
        read(.textSize, &textSize)
        read(.subtitleSize, &subtitleSize)
    }
}
