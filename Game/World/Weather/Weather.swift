import EngineCore
import Foundation
import simd

/// Wind, haze and cloud, and the sun for a date and hour above Lake Brienz.
struct Weather: Equatable {
    /// Hours of local summer time.
    var hour: Float = 17.4
    var dayOfYear: Float = written
    /// What the weather blows at ten metres, in metres per second.
    private var fullWind: Float = 2.6
    /// How much of it the player lets through.
    var windShare: Float = 1
    /// What a passing gust adds, in metres per second.
    var gust: Float = 0
    /// Metres per second at ten metres, as everything on the lake feels it.
    var windSpeed: Float {
        get { (fullWind + gust) * windShare }
        set { (fullWind, gust) = (newValue, 0) }
    }
    /// Compass bearing the wind comes from, in degrees. The day breeze runs up the lake from the south-west.
    var windFrom: Float = 238
    var haze: Float = 0.9
    var clouds: Float = 0.46
    /// High ice cloud, 0 to 1.
    var cirrus: Float = 0.5
    /// Low mist on the lake, 0 to 1.
    var mist: Float = 0
    /// 0 is dry, 1 a downpour.
    var rain: Float = 0
    /// Share of the month since new moon.
    var moonAge: Float = 0.62

    /// Stops of compensation. A closed sky is brighter than the land under it, and a camera opens up for the land.
    /// After sunset the picture grows darker, or dusk would look like noon.
    var exposure: Float { indoorExposure + 0.42 * simd_smoothstep(0.7, 1.15, clouds) }
    /// By lamplight it makes no difference whether the sky has closed.
    var indoorExposure: Float { 0.35 - 1.4 * simd_smoothstep(-0.01, 0.07, -sun.y) - 0.7 * night }

    var windDirection: SIMD2<Float> {
        let a = windFrom * .pi / 180
        return SIMD2(-sin(a), cos(a))
    }

    /// Unit vector towards a body at this declination and hour angle.
    private func towards(declination: Float, angle: Float) -> V3 {
        let latitude: Float = 46.717 * .pi / 180
        let up = sin(latitude) * sin(declination) + cos(latitude) * cos(declination) * cos(angle)
        let east = -cos(declination) * sin(angle)
        let north = cos(latitude) * sin(declination) - sin(latitude) * cos(declination) * cos(angle)
        return normalize([east, up, -north])
    }

    private var year: Float { 2 * Float.pi * (dayOfYear - 1 + (hour - 12) / 24) / 365 }

    private var solarAngle: Float {
        let year = year
        let drift =
            229.18
            * (0.000075 + 0.001868 * cos(year) - 0.032077 * sin(year) - 0.014615 * cos(2 * year)
                - 0.040849 * sin(2 * year))
        // Summer time runs two hours ahead of UTC.
        return (hour - 2 + 7.975 / 15 + drift / 60 - 12) * .pi / 12
    }

    /// Unit vector towards the sun (Spencer's series, good to about 0.3 degrees).
    var sun: V3 {
        let year = year
        let declination =
            0.006918 - 0.399912 * cos(year) + 0.070257 * sin(year) - 0.006758 * cos(2 * year)
            + 0.000907 * sin(2 * year)
        return towards(declination: declination, angle: solarAngle)
    }

    /// Unit vector towards the moon, taken to run along the ecliptic.
    var moon: V3 {
        let tilt: Float = 0.4091
        let sunLongitude = 2 * Float.pi * (dayOfYear - 80 + hour / 24) / 365.25
        let longitude = sunLongitude + moonAge * 2 * .pi
        func ascension(_ l: Float) -> Float { atan2(cos(tilt) * sin(l), cos(l)) }
        return towards(
            declination: asin(sin(tilt) * sin(longitude)),
            angle: solarAngle + ascension(sunLongitude) - ascension(longitude))
    }

    /// 0 by day, 1 once the moon and stars are the only light.
    var night: Float { simd_smoothstep(0.09, 0.17, -sun.y) }

    /// The body that lights the lake now. It changes in the darkest minute of dusk.
    var light: V3 { sun.y > -0.17 ? sun : moon }

    /// Illuminance above the air. The moon is brighter than life, so that the picture keeps its precision.
    var lightPower: Float {
        sun.y > -0.17
            ? Self.sunPower * (1 - simd_smoothstep(0.14, 0.17, -sun.y))
            : Self.sunPower * 0.0035 * simd_smoothstep(0.17, 0.20, -sun.y)
    }

    /// 1 once the clouds have joined into one roof.
    var closed: Float { simd_smoothstep(0.66, 1.15, clouds) }

    /// Share of the beam left under a sky that has closed. Gaps in open cloud are drawn one by one as shade.
    var beam: Float { 1 - closed }

    /// Base of the clouds in kilometres above the sea. Rain cloud hangs below the summits.
    var cloudBase: Float { 2.45 - 0.75 * simd_smoothstep(0.8, 1.25, clouds) }

    /// Haze as it is now. The wind that runs down the valleys at night leaves a third of it, and it grows again
    /// until midday.
    var dust: Float {
        let day = hour < 12 ? simd_smoothstep(6, 12, hour) : simd_smoothstep(-0.02, 0.08, sun.y)
        return haze * (0.3 + 0.7 * day)
    }

    /// Haze that lies in the valley on top of the rest. A warm day lifts it, wind and the cool of evening clear it.
    var valleyHaze: Float {
        0.42 * haze * simd_smoothstep(12, 15.5, hour) * simd_smoothstep(0.06, 0.36, sun.y) * (1 - closed)
            * (1 - simd_smoothstep(4, 9, windSpeed))
    }

    /// The purple light that comes back to the summits some minutes after they have lost the sun.
    var secondGlow: Float {
        simd_smoothstep(0.03, 0.055, -sun.y) * (1 - simd_smoothstep(0.07, 0.1, -sun.y))
            * (1 - simd_smoothstep(0.5, 0.9, clouds))
    }

    /// Illuminance of the sun above the air. Everything else in the picture is relative to it.
    static let sunPower: Float = 12

    /// Sunlight that reaches the lake through the air, matching the medium in Shaders/Sky/Sky.h.
    var sunlight: V3 { sunlight(above: 0) }

    /// The same some kilometres above the lake. Below the horizon it fades out, still red.
    func sunlight(above height: Float) -> V3 {
        let earth: Float = 6360
        let lake: Float = 0.564
        let sun = light
        guard sun.y > -0.06 else { return .zero }
        let origin = V3(0, earth + lake + height, 0)
        let b = dot(origin, sun)
        let reach = -b + sqrt(b * b - length_squared(origin) + 6440 * 6440)
        let (haze, valley) = (dust, valleyHaze)
        var depth = V3.zero
        var from: Float = 0
        for i in 1...60 {
            let t = reach * pow(Float(i) / 60, 2)
            let altitude = max(0, length(origin + sun * (from + t) * 0.5) - earth)
            let rayleigh = V3(0.005802, 0.013558, 0.0331) * exp(-altitude / 8)
            let height = max(0, altitude - lake)
            let dust =
                haze * exp(-height / 1.2) + valley * simd_smoothstep(-0.8 * 1.3, -0.8 * 0.5, -height)
            let aerosol = 0.050 * V3(0.816, 1.012, 1.326) * dust
            let ozone = V3(0.0028, 0.0019, 0.00002) * max(0, 1 - abs(altitude - 25) / 15)
            depth += (rayleigh + aerosol + ozone) * (t - from)
            from = t
        }
        return V3(exp(-depth.x), exp(-depth.y), exp(-depth.z)) * lightPower
    }
}

/// Days worth going out for, and one or two that are not.
extension Weather {
    enum Kind: String, CaseIterable, Codable {
        case clear, fair, breezy, mist, overcast, rain
    }

    init(_ kind: Kind, hour: Float) {
        self.init()
        self.hour = hour
        switch kind {
        case .clear: (windSpeed, clouds, cirrus, haze) = (1.6, 0.02, 0.62, 0.45)
        // The clouds of a summer day build over the ridges and stand highest in the late afternoon.
        case .fair: clouds += 0.19 * simd_smoothstep(15, 18, hour) * (1 - simd_smoothstep(20, 22, hour))
        case .breezy: (windSpeed, clouds, cirrus, haze) = (7.5, 0.62, 0.4, 0.6)
        case .mist: (windSpeed, clouds, cirrus, haze, mist) = (0.6, 0.35, 0.6, 1.1, 0.9)
        // Rain has washed the air. On photos of the lake under cloud, slopes 5 km away still stand dark and blue.
        case .overcast: (windSpeed, clouds, cirrus, haze) = (3.4, 1.25, 0, 0.25)
        case .rain: (windSpeed, clouds, cirrus, haze, mist, rain) = (4.6, 1.3, 0, 1.4, 0.03, 0.8)
        }
    }

    /// One moment on the way from this weather to another. The hour stays this one's.
    func turning(to next: Weather, by share: Float) -> Weather {
        func mix(_ from: Float, _ to: Float) -> Float { from + (to - from) * share }
        var now = self
        now.fullWind = mix(fullWind, next.fullWind)
        now.windFrom = mix(windFrom, next.windFrom)
        now.haze = mix(haze, next.haze)
        now.clouds = mix(clouds, next.clouds)
        now.cirrus = mix(cirrus, next.cirrus)
        now.mist = mix(mist, next.mist)
        now.rain = mix(rain, next.rain)
        return now
    }
}
