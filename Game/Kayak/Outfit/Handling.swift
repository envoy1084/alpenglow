import EngineCore
import Foundation

/// What an outfit does to the boat, in figures a player can compare. Fitted to the boat on the water: the trial
/// "outfit" paddles it and holds these figures against what it does.
struct Handling: Equatable {
    /// Kilograms on board that can come off.
    let carried: Float
    /// Metres a second at a full, steady stroke on calm water.
    let speed: Float
    /// Centimetres deeper than the usual boat.
    let sinkage: Float
    /// Degrees, with the bow up.
    let trim: Float
    /// Square metres that stand in a side wind above the deck.
    let windage: Float
    /// Centimetres by which the weight of boat and paddler lies higher than usual.
    let rise: Float

    /// The usual boat, its paddler and gear.
    private static let mass: Float = 106

    init(_ outfit: Outfit) {
        let load = outfit.load
        carried = outfit.carried
        let blade: Float =
            switch outfit.paddle {
            case .touring: 1
            case .wing: 1.08
            case .greenland: 0.865
            }
        // Its blade starts close to the hands, so every centimetre counts for more.
        let gain: Float = outfit.paddle == .greenland ? 1.3 : 0.86
        let length = pow(outfit.paddleLength / PaddleKind.usualLength, gain)
        speed = 1.743 * blade * length * pow((Self.mass + load.mass) / Self.mass, -0.36)
        sinkage = load.mass * 0.057
        trim = load.moment.z * 0.044
        windage = outfit.gear.reduce(0) { $0 + $1.windage.x }
        // The weight of the usual boat lies about 17 cm above its origin.
        rise = (load.moment.y - load.mass * 0.166) / (Self.mass + load.mass) * 100
    }
}
