import EngineCore
import Foundation
import simd

/// The cloth of a jacket's sleeves: it lags behind the forearm, flutters in the wind, and drinks from the cuff up.
struct Sleeves {
    /// How far the loose underside of each sleeve swings, in metres along the world's axes.
    private(set) var sway: [V3] = [.zero, .zero]
    /// How far up from the cuff the sleeves are wet: 0 dry, 1 to the shoulder.
    private(set) var soaked: Float = 0
    private var speeds: [V3] = [.zero, .zero]
    private var arms: [V3?] = [nil, nil]
    private var paces: [V3] = [.zero, .zero]
    private var clock: Float = 0

    private static let stiffness: Float = 430
    private static let damping: Float = 13
    /// Metres. Farther the lining holds it.
    private static let most: Float = 0.011

    /// `middles` are the middles of the forearms in kayak axes, `rain` in the weather's own measure.
    mutating func update(_ dt: Float, _ kayak: Kayak, middles: [V3], weather: Weather) {
        let step = min(dt, 1.0 / 60)
        guard step > 0 else { return }
        clock += dt
        let wind = V3(weather.windDirection.x, 0, weather.windDirection.y) * weather.windSpeed * 0.7
        for (i, middle) in middles.enumerated() {
            let place = kayak.position + kayak.attitude.act(middle)
            let pace = arms[i].map { (place - $0) / step } ?? .zero
            arms[i] = place
            // A jump to another place is no motion of the arm.
            guard length(pace) < 12 else {
                (paces[i], speeds[i], sway[i]) = (.zero, .zero, .zero)
                continue
            }
            let smooth = paces[i] + (pace - paces[i]) * min(1, step * 40)
            let push = simd_clamp((smooth - paces[i]) / step, V3(repeating: -25), V3(repeating: 25))
            paces[i] = smooth
            let air = wind - smooth
            let gust = length(air)
            let flap = sin(clock * (9 + gust * 1.7) + Float(i) * 2.1) * 0.5 + sin(clock * (15 + gust * 2.3)) * 0.3
            let blown = air * gust * (0.028 + 0.03 * flap)
            speeds[i] += (blown - push * 0.32 - sway[i] * Self.stiffness - speeds[i] * Self.damping) * step
            sway[i] += speeds[i] * step
            let far = length(sway[i])
            if far > Self.most { sway[i] *= Self.most * (2 - Self.most / far) / far }
        }
        // Drops run down the shaft and over the hands at every stroke. A swim wets everything.
        let drips: Float = kayak.paddler.isStroking ? 0.34 : 0
        let rain = min(1, weather.rain * 1.5)
        let goal = max(drips, rain)
        if goal > soaked { soaked += (goal - soaked) * dt / (rain > drips ? 60 : 140) }
        soaked = max(soaked * exp(-dt / 420), min(1, max(0, kayak.under * 3 - 0.5)))
    }
}
