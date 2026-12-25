import Foundation

/// How the lens is set. Without an aperture everything is sharp.
struct LensSettings: Equatable {
    /// Metres to the plane in focus.
    var focus: Float = 6
    /// The f number of a full frame camera. Nil is a pinhole.
    var aperture: Float?
    /// Blur of the whole view behind menus, as a share of the picture's height.
    var veil: Float = 0

    /// Height of the picture on a full frame sensor, in metres.
    static let sensor: Float = 0.024

    /// Vertical angle of view in degrees through a lens of this many millimetres.
    static func angle(_ millimetres: Float) -> Float {
        2 * atan(sensor * 500 / millimetres) * 180 / .pi
    }

    /// Diameter of the blur of a point infinitely far away, as a share of the picture's height.
    func blur(fov: Float) -> Float {
        guard let aperture else { return 0 }
        let sensor = Self.sensor
        let length = sensor * 0.5 / tan(fov * .pi / 360)
        return length * length / (aperture * max(0.05, focus - length) * sensor)
    }
}

/// The film the picture is printed on. Mirrors `Grade` in Shaders/Picture/Grade.h.
struct Grade: Equatable, BitwiseCopyable {
    /// Stops of light.
    var exposure: Float = 0
    var contrast: Float = 1
    var saturation: Float = 1
    /// 1 is warm, -1 is cool.
    var warmth: Float = 0
    /// Rose in the light and blue in the shade.
    var split: Float = 0
    var grain: Float = 0
    /// Raises black, as on an old print.
    var fade: Float = 0
    /// 0 is a black screen, 1 the full picture.
    var light: Float = 1
}

/// How the finished picture is fitted to the display and the eyes in front of it. Mirrors `Finish` in Shaders/Picture/Finish.h.
struct Finish: Equatable, BitwiseCopyable {
    /// -1 to 1.
    var brightness: Float = 0
    var contrast: Float = 1
    var saturation: Float = 1
    var sharpening: Float = 0.2
    /// Glare, dark corners and motion blur against the usual amount.
    var glare: Float = 1
    var vignette: Float = 1
    var grain: Float = 0
    var blur: Float = 0.5
    var drops: Float = 1
    /// 0 is none, 1 to 3 help weak red, green and blue sight, 4 is grey.
    var filter: Float = 0
    var strength: Float = 1
    /// Brightest light against paper white. Above 1 the output is linear light.
    var peak: Float = 1
    /// -1 is cool, 1 is warm.
    var warmth: Float = 0
    var blurSamples: Int32 = 8
}

enum FilmLook: Int, CaseIterable {
    case natural, slide, print, silver, alpenglow

    var name: String {
        switch self {
        case .natural: "Natural"
        case .slide: "Slide"
        case .print: "Old print"
        case .silver: "Silver"
        case .alpenglow: "Alpenglow"
        }
    }

    var grade: Grade {
        switch self {
        case .natural: Grade()
        case .slide: Grade(contrast: 1.14, saturation: 1.18, warmth: 0.06, grain: 0.15)
        case .print: Grade(contrast: 0.92, saturation: 0.82, warmth: 0.28, grain: 0.5, fade: 0.045)
        case .silver: Grade(contrast: 1.18, saturation: 0, grain: 0.7)
        case .alpenglow: Grade(contrast: 1.04, saturation: 1.04, warmth: 0.08, split: 0.6, grain: 0.2)
        }
    }
}
