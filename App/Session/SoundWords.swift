import EngineCore
import Foundation
import simd

/// Puts sounds that matter into words, for those who cannot hear them: "[Paddle steamer, behind you]".
struct SoundWords {
    private(set) var line: String?
    private var left: Float = 0
    private var flashed: Float?
    private var whistled = false
    private var knocked = 0

    mutating func update(_ dt: Float, _ scene: Scene) {
        left -= dt
        if left <= 0 { line = nil }
        if let knock = scene.moorings.knock, knock.count != knocked {
            knocked = knock.count
            say(knock.rock ? "Hull on stone" : "Hull against wood")
        }
        let steamer = scene.steamer
        if steamer.whistling, !whistled {
            say("Paddle steamer whistles, " + side(steamer.place, scene))
        }
        whistled = steamer.whistling
        if let strike = scene.farShore.storm.strike, strike.time != flashed {
            flashed = strike.time
            say("Thunder, " + side(SIMD2(strike.place.x, strike.place.z), scene))
        }
    }

    private mutating func say(_ words: String) {
        line = "[\(words)]"
        // Thirteen letters a second and a moment to find it.
        left = min(6.5, max(2, Float(words.count) / 13 + 0.5))
    }

    /// Where it is, as seen by who looks at the picture.
    private func side(_ place: SIMD2<Float>, _ scene: Scene) -> String {
        let eye = scene.eye
        let way = place - SIMD2(eye.position.x, eye.position.z)
        let away = angleDelta(atan2(way.x, -way.y) - atan2(eye.forward.x, -eye.forward.z))
        return switch abs(away) {
        case ..<0.7: "ahead"
        case ..<2.3: away > 0 ? "on the right" : "on the left"
        default: "behind you"
        }
    }
}
