import EngineCore
import simd

/// A piece the player can take off the boat, with what it weighs and where it lies.
/// Weights are of common products filled and packed for a day out. Places are middles in the boat's axes.
enum Gear: String, Codable, CaseIterable {
    case deckBag, mapCase, compass, bottle, paddleFloat, bilgePump, dryBag, sparePaddle, towLine, deckLines
    case lantern, flag, fishingRod

    /// How the models name it. See Art/Gear/export.py.
    var part: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    var title: String {
        switch self {
        case .deckBag: "Deck bag"
        case .mapCase: "Map"
        case .compass: "Compass"
        case .bottle: "Water bottle"
        case .paddleFloat: "Paddle float"
        case .bilgePump: "Bilge pump"
        case .dryBag: "Dry bag"
        case .sparePaddle: "Spare paddle"
        case .towLine: "Tow line"
        case .deckLines: "Deck lines"
        case .lantern: "Bow lantern"
        case .flag: "Stern flag"
        case .fishingRod: "Fishing rod"
        }
    }

    var note: String {
        switch self {
        case .deckBag: "Food and a jacket within reach. It catches side wind on the bow"
        case .mapCase: "The lake in a clear case ahead of the cockpit"
        case .compass: "On the foredeck, where you see it without looking down"
        case .bottle: "Three quarters of a litre under the front cords"
        case .paddleFloat: "Turns the paddle into an outrigger for climbing back in"
        case .bilgePump: "Empties a flooded cockpit in a minute and a half. Without it you bail by hand"
        case .dryBag: "Dry clothes behind the seat. The heaviest thing on deck"
        case .sparePaddle: "Two halves on the rear deck"
        case .towLine: "Fifteen metres of floating line in a bag"
        case .deckLines: "Ropes round the edge to hold on to from the water"
        case .lantern: "Shines by itself when it gets dark"
        case .flag: "The Swiss flag at the stern. It catches the wind and turns the bow into it"
        case .fishingRod: "In a holder behind the seat"
        }
    }

    /// Kilograms and metres.
    var load: Load {
        switch self {
        case .deckBag: Load(1.1, at: [0, 0.29, -1.25])
        case .mapCase: Load(0.25, at: [0, 0.27, -0.85])
        case .compass: Load(0.35, at: [0, 0.29, -0.58])
        case .bottle: Load(0.75, at: [-0.07, 0.25, -1.57])
        case .paddleFloat: Load(0.4, at: [0.055, 0.26, -1.57])
        case .bilgePump: Load(0.6, at: [-0.085, 0.18, 1.47])
        case .dryBag: Load(2.0, at: [-0.13, 0.23, 0.86])
        case .sparePaddle: Load(0.95, at: [0.065, 0.21, 1.27])
        case .towLine: Load(0.35, at: [0, 0.16, 0.6])
        case .deckLines: Load(0.4, at: [0, 0.17, 0])
        case .lantern: Load(0.5, at: [0, 0.30, -1.85])
        case .flag: Load(0.25, at: [0, 0.40, 1.93])
        case .fishingRod: Load(0.45, at: [0.20, 0.55, 0.62])
        }
    }

    /// Side, top and front areas in square metres that stand in the wind above the deck.
    var windage: V3 {
        switch self {
        case .deckBag: [0.045, 0, 0.022]
        case .dryBag: [0.075, 0, 0.035]
        case .bottle, .paddleFloat: [0.018, 0, 0.007]
        case .sparePaddle: [0.030, 0, 0.012]
        case .bilgePump: [0.022, 0, 0.005]
        case .lantern: [0.010, 0, 0.010]
        case .flag: [0.060, 0, 0.004]
        case .fishingRod: [0.012, 0, 0.010]
        case .mapCase, .compass, .towLine, .deckLines: .zero
        }
    }
}

/// Weights fixed to the boat, added up so that any number of them costs the same.
struct Load: Equatable {
    var mass: Float = 0
    /// Mass times place.
    var moment = V3.zero
    /// Second moments about the boat's origin, for pitch, yaw and roll.
    var spread = V3.zero

    init() {}

    init(_ mass: Float, at place: V3) {
        self.mass = mass
        moment = mass * place
        spread = mass * Load.square(place)
    }

    /// Squared distance of a place from each axis.
    static func square(_ r: V3) -> V3 {
        let s = r * r
        return V3(s.y + s.z, s.x + s.z, s.x + s.y)
    }

    static func + (a: Load, b: Load) -> Load {
        var sum = a
        sum.mass += b.mass
        sum.moment += b.moment
        sum.spread += b.spread
        return sum
    }

    static func - (a: Load, b: Load) -> Load {
        var rest = a
        rest.mass -= b.mass
        rest.moment -= b.moment
        rest.spread -= b.spread
        return rest
    }
}
