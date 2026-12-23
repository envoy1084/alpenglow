import EngineCore
import Foundation
import simd

/// Wind, haze and cloud, and the sun for a date and hour above Lake Brienz.
struct Weather: Equatable {
    /// Hours of local summer time.
    var hour: Float = 17.4
    var dayOfYear: Float = 196
    /// Metres per second at ten metres.
    var windSpeed: Float = 2.6
    /// Compass bearing the wind comes from, in degrees. The day breeze runs up the lake from the south-west.
    var windFrom: Float = 238
    var haze: Float = 0.9
    var clouds: Float = 0.46
    /// High ice cloud, 0 to 1.
    var cirrus: Float = 0.5

    var windDirection: SIMD2<Float> {
        let a = windFrom * .pi / 180
        return SIMD2(-sin(a), cos(a))
    }

    /// Unit vector towards the sun (Spencer's series, good to about 0.3 degrees).
    var sun: V3 {
        let latitude: Float = 46.717 * .pi / 180
        let longitude: Float = 7.975
        let year = 2 * Float.pi * (dayOfYear - 1 + (hour - 12) / 24) / 365
        let declination =
            0.006918 - 0.399912 * cos(year) + 0.070257 * sin(year) - 0.006758 * cos(2 * year)
            + 0.000907 * sin(2 * year)
        let drift =
            229.18
            * (0.000075 + 0.001868 * cos(year) - 0.032077 * sin(year) - 0.014615 * cos(2 * year)
                - 0.040849 * sin(2 * year))
        // Summer time runs two hours ahead of UTC.
        let solar = hour - 2 + longitude / 15 + drift / 60
        let angle = (solar - 12) * .pi / 12
        let up = sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(angle)
        let east = -cos(declination) * sin(angle)
        let north = cos(latitude) * sin(declination) - sin(latitude) * cos(declination) * cos(angle)
        return normalize([east, up, -north])
    }

    /// Illuminance of the sun above the air. Everything else in the picture is relative to it.
    static let sunPower: Float = 12

    /// Sunlight that reaches the lake through the air, matching the medium in Shaders/Sky.h.
    var sunlight: V3 { sunlight(above: 0) }

    /// The same some kilometres above the lake. Below the horizon it fades out, still red.
    func sunlight(above height: Float) -> V3 {
        let earth: Float = 6360
        let lake: Float = 0.564
        let sun = sun
        guard sun.y > -0.06 else { return .zero }
        let origin = V3(0, earth + lake + height, 0)
        let b = dot(origin, sun)
        let reach = -b + sqrt(b * b - length_squared(origin) + 6440 * 6440)
        var depth = V3.zero
        var from: Float = 0
        for i in 1...60 {
            let t = reach * pow(Float(i) / 60, 2)
            let altitude = max(0, length(origin + sun * (from + t) * 0.5) - earth)
            let rayleigh = V3(0.005802, 0.013558, 0.0331) * exp(-altitude / 8)
            let mie = 0.00444 * haze * exp(-max(0, altitude - lake) / 1.2)
            let ozone = V3(0.00065, 0.001881, 0.000085) * max(0, 1 - abs(altitude - 25) / 15)
            depth += (rayleigh + V3(repeating: mie) + ozone) * (t - from)
            from = t
        }
        return V3(exp(-depth.x), exp(-depth.y), exp(-depth.z)) * Self.sunPower
    }
}
