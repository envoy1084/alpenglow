import EngineCore
import simd

/// Everything the player chose about the boat, the paddle and the clothes.
struct Outfit: Codable, Equatable {
    /// What the boat carried before the player could choose. Its handling was measured with this on board.
    static let usualGear: Set<Gear> = [
        .deckBag, .mapCase, .compass, .bottle, .paddleFloat, .bilgePump, .dryBag, .sparePaddle, .towLine,
        .deckLines,
    ]

    /// What the boat carries at first. With the fore deck clear the lake is in sight from the seat.
    static let dayGear = usualGear.subtracting([.deckBag, .bottle, .paddleFloat])

    enum Pattern: String, Codable, CaseIterable {
        case plain, stripe, bow, chevron, ridge, fade

        /// As Shaders/Models/Models.metal counts them.
        var number: Int { Self.allCases.firstIndex(of: self) ?? 0 }

        var title: String {
            switch self {
            case .plain: "Plain"
            case .stripe: "Centre stripe"
            case .bow: "Bow and stern"
            case .chevron: "Chevrons"
            case .ridge: "Coloured edge"
            case .fade: "Fade"
            }
        }
    }

    /// What the paddler wears under the vest.
    enum Top: String, Codable, CaseIterable {
        case jacket, shirt

        var title: String {
            switch self {
            case .jacket: "Touring jacket"
            case .shirt: "Short sleeves"
            }
        }
    }

    var gear = Outfit.dayGear
    var hull = Paint.shell
    var deck = Paint.orange
    var accent = Paint.white
    var pattern = Pattern.plain
    var paddle = PaddleKind.touring
    /// Metres from tip to tip.
    var paddleLength: Float = PaddleKind.usualLength
    var blades = Paint.asMade
    var bags = Paint.asMade
    var top = Top.jacket
    /// Of the jacket or the shirt.
    var shirt = Paint.asMade
    var vest = Paint.asMade
    var cap = Paint.asMade
    var sunglasses = true
    var gloves = false
    var sprayDeck = true
    /// Kilograms packed into the front hatch, the day hatch behind the seat and the rear hatch.
    var front: Float = 0
    var day: Float = 0
    var rear: Float = 0

    /// Kilograms and place of all that differs from the usual boat.
    var load: Load {
        gear.reduce(Load()) { $0 + $1.load } - Self.usualLoad + Load(front, at: [0, 0.06, -1.25])
            + Load(day, at: [-0.05, 0.04, 0.70]) + Load(rear, at: [0, 0.05, 1.25])
    }
    private static let usualLoad = usualGear.reduce(Load()) { $0 + $1.load }

    /// Places and areas in the wind that differ from the usual boat. What is missing counts below zero.
    var windage: [(at: V3, area: V3)] {
        Gear.allCases.compactMap { piece in
            guard piece.windage != .zero, gear.contains(piece) != Self.usualGear.contains(piece) else {
                return nil
            }
            return (piece.load.moment / piece.load.mass, piece.windage * (gear.contains(piece) ? 1 : -1))
        }
    }

    /// Kilograms on and in the boat that the player can take off.
    var carried: Float { gear.reduce(front + day + rear) { $0 + $1.load.mass } }

    /// Outfits to start from.
    static let presets: [(name: String, outfit: Outfit)] = [
        ("Day trip", Outfit()),
        (
            "Bare boat",
            Outfit(gear: [.deckLines], deck: .white, accent: .orange, pattern: .stripe, vest: .red, cap: .white)
        ),
        (
            "Long tour",
            Outfit(
                gear: usualGear.union([.lantern]), hull: .white, deck: .forest, accent: .amber, pattern: .ridge,
                shirt: .rust, vest: .forest, cap: .rust, front: 12, day: 4, rear: 16)
        ),
        (
            "Fast and light",
            Outfit(
                gear: [.compass, .deckLines], hull: .white, deck: .graphite, accent: .red, pattern: .chevron,
                paddle: .wing, paddleLength: 2.1, top: .shirt, shirt: .graphite, vest: .red, cap: .white)
        ),
        (
            "Greenland",
            Outfit(
                gear: [.deckLines, .mapCase, .compass, .bilgePump], hull: .white, deck: .night, accent: .white,
                pattern: .plain, paddle: .greenland, shirt: .graphite, vest: .night, cap: .graphite)
        ),
        (
            "Evening fishing",
            Outfit(
                gear: [.lantern, .fishingRod, .dryBag, .bottle, .bilgePump, .deckLines, .flag], hull: .sand,
                deck: .lake, accent: .sand, pattern: .bow, paddleLength: 2.3, shirt: .forest, vest: .amber,
                cap: .forest, sunglasses: false, sprayDeck: false)
        ),
    ]
}

/// A colour of the paint shop.
enum Paint: String, Codable, CaseIterable {
    case asMade, white, shell, sand, amber, orange, red, rust, forest, mint, lake, night, violet, graphite

    var title: String {
        switch self {
        case .asMade: "As made"
        case .lake: "Lake blue"
        case .night: "Night blue"
        case .shell: "Off white"
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }

    /// sRGB.
    var hex: UInt32 {
        switch self {
        case .asMade: 0xFFFFFF
        case .white: 0xEDEFEE
        case .shell: 0xDEDFD2
        case .sand: 0xB9AE97
        case .amber: 0xD99A22
        case .orange: 0xE8420E
        case .red: 0xB81D1B
        case .rust: 0x8A3B22
        case .forest: 0x2C5240
        case .mint: 0x86BFA8
        case .lake: 0x3E6C86
        case .night: 0x1B2C4A
        case .violet: 0x5B4478
        case .graphite: 0x2B2F34
        }
    }

    var linear: V3 {
        let c = V3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
        return simd.pow(c, V3(repeating: 2.2))
    }

    /// What a hull or a shirt can have. A blade can also stay as it came.
    static let solid = allCases.filter { $0 != .asMade }
}

extension Outfit {
    /// What an older file does not name stays as usual, so that kept outfits outlive new choices.
    init(from decoder: Decoder) throws {
        self.init()
        let file = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ value: inout Value) {
            // A colour or a piece that this version does not know is left out in the same way.
            if let saved = try? file.decode(Value.self, forKey: key) { value = saved }
        }
        read(.gear, &gear)
        read(.hull, &hull)
        read(.deck, &deck)
        read(.accent, &accent)
        read(.pattern, &pattern)
        read(.paddle, &paddle)
        read(.paddleLength, &paddleLength)
        read(.blades, &blades)
        read(.bags, &bags)
        read(.top, &top)
        read(.shirt, &shirt)
        read(.vest, &vest)
        read(.cap, &cap)
        read(.sunglasses, &sunglasses)
        read(.gloves, &gloves)
        read(.sprayDeck, &sprayDeck)
        read(.front, &front)
        read(.day, &day)
        read(.rear, &rear)
        paddleLength = min(PaddleKind.lengths.upperBound, max(PaddleKind.lengths.lowerBound, paddleLength))
    }
}
