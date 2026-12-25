import EngineCore
import simd

/// Where things lie on the planks beside the slip while the boat goes without them.
struct GearAshore {
    /// In the room: metres right and towards the doors.
    let spot: SIMD2<Float>
    /// Degrees about the upright, against the boat's own axes.
    let turn: Float
    /// What stands up on the boat is laid down here.
    var lies = false

    /// Height of the planks over the lake.
    static let floor: Float = 0.42

    /// Nil for what is fitted to the deck, and only vanishes.
    static func place(_ piece: Gear) -> GearAshore? {
        switch piece {
        case .dryBag: GearAshore(spot: [1.92, -1.70], turn: 24)
        case .deckBag: GearAshore(spot: [1.80, -1.07], turn: -14)
        case .bottle: GearAshore(spot: [1.72, -0.67], turn: 62)
        case .paddleFloat: GearAshore(spot: [2.05, -0.63], turn: 12)
        case .mapCase: GearAshore(spot: [1.78, -0.23], turn: 38)
        case .towLine: GearAshore(spot: [1.76, 0.21], turn: 0)
        case .lantern: GearAshore(spot: [1.72, 0.60], turn: 0)
        case .bilgePump: GearAshore(spot: [2.12, -0.07], turn: 74)
        case .sparePaddle: GearAshore(spot: [2.42, -0.75], turn: 7)
        case .fishingRod: GearAshore(spot: [2.62, -0.35], turn: -4, lies: true)
        case .flag: GearAshore(spot: [2.1, 0.70], turn: 20, lies: true)
        case .compass, .deckLines: nil
        }
    }

    /// The middle of the thing in the world.
    var middle: V3 { Boathouse.world(V3(spot.x, spot.y, Self.floor + 0.07)) }

    /// Takes the thing from its place on the boat to the planks. `low` and `high` are the corners of its box there.
    func moved(low: V3, high: V3) -> Matrix {
        let attitude =
            rotation(-Boathouse.bearing - turn * .pi / 180, [0, 1, 0])
            * (lies ? rotation(-.pi / 2, [1, 0, 0]) : identity)
        let middle = (low + high) / 2
        let half = (high - low) / 2
        // How far it reaches down from its middle, turned as it lies.
        let depth = lies ? half.z : half.y
        let place = Boathouse.world(V3(spot.x, spot.y, Self.floor + depth))
        return translation(place) * attitude * translation(-middle)
    }
}
