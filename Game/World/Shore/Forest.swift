import Foundation

/// What grows on the shore and the slopes. See Art/Forest/plant.py.
struct Forest {
    /// Names in Assets/Forest, in the order of `KINDS` in Art/Forest/grow.py. Each has levels 0 to 3.
    static let pictured = [
        "SpruceA", "SpruceB", "SpruceC", "SpruceYoung", "BeechA", "BeechB", "BeechC", "BeechYoung", "MapleA",
        "MapleB", "AshA", "AshB", "HazelA", "HazelB", "Overhang", "Thicket",
        "FirA", "FirB", "FirC", "FirD", "LarchA", "LarchB", "LarchC", "LarchD", "MapleC", "MapleD", "AshC", "AshD",
        "HazelC", "WillowA", "WillowB", "WillowC", "WillowD", "AlderA", "AlderB", "AlderC", "AlderD", "SnagA",
        "SnagB", "LimeA", "LimeB", "LimeC", "LimeD", "WhitebeamA", "WhitebeamB", "WhitebeamC",
        "WhitebeamD", "YewA", "YewB", "YewC", "YewD",
    ]
    /// These lower forks use the last plant byte for boat contact. See Art/Forest/overhangs.py.
    static let overhangs: [(mesh: String, species: String)] = [
        ("BeechWall", "BankBeech"), ("AlderCove", "BankAlder"), ("HazelFalls", "BankHazel"),
        ("SpruceStream", "BankSpruce"), ("AlderRavine", "BankAlder"), ("BeechRavine", "BankBeech"),
        ("SpruceIsland", "BankSpruce"), ("HazelCastle", "BankHazel"),
    ]
    /// Art/Forest/bank.py stores four species for each growth habit. Only the meshes vary.
    static let bank =
        ["", "B", "C", "D"].flatMap { suffix in
            ["BankAlder", "BankBeech", "BankAsh", "BankHazel"].map { (mesh: $0 + suffix, species: $0) }
        } + overhangs
    /// Planted in the village, in the order of `TREES` in Art/Gardens/plants.py. These have pictures too.
    static let gardenTrees = [
        "AppleA", "AppleB", "PearA", "PearB", "WalnutA", "WalnutB", "WalnutC", "WalnutD", "GlobeA", "GlobeB",
        "CopperA", "CopperB",
    ]
    /// Hedges, shrubs and beds, in the order of `PLANTS` there. They keep a mesh at every distance.
    static let gardenPlants =
        ["Beech", "Thuja", "Laurel"].flatMap { kind in
            ["LowA", "LowB", "TallA", "TallB"].map { "Hedge\(kind)\($0)" }
        } + [
            "LaurelA", "LaurelB", "TopiaryBall", "TopiaryCone", "HydrangeaA", "HydrangeaB", "HydrangeaC",
            "HydrangeaD", "BedSalad", "BedBeans", "BedCabbage", "BedMixed", "BorderA", "BorderB", "BorderC",
        ]
    /// Mirrors `firstBank` and `firstGarden` in Shaders/Forest/Forest.h, which finds the pictures of a kind by them.
    static let kinds = pictured + bank.map(\.mesh) + gardenTrees + gardenPlants
    /// The kinds that have pictures, in the order of the pictures.
    static let photographed =
        Array(pictured.indices) + (0..<gardenTrees.count).map { pictured.count + bank.count + $0 }

    static func conifer(_ name: String) -> Bool {
        ["Spruce", "Fir", "Larch", "Snag", "Yew", "HedgeThuja", "Topiary"].contains { name.hasPrefix($0) }
    }

    static let levels = 4
    /// Bytes per plant. Mirrors `Plant` in Shaders/Forest/Forest.h.
    static let stride = 24

    let folder: URL
    let plants: Data
    var count: Int { plants.count / Self.stride }
    /// How many of each kind there are.
    let tally: [Int]

    init(assets: URL) throws {
        folder = assets.appendingPathComponent("Forest")
        let file = folder.appendingPathComponent("Plants.bin")
        guard let data = try? Data(contentsOf: file, options: .alwaysMapped), !data.isEmpty,
            data.count.isMultiple(of: Self.stride)
        else { throw BuildError.resource("Plants.bin is missing. Run make assets.") }
        plants = data
        var tally = [Int](repeating: 0, count: Self.kinds.count)
        data.withUnsafeBytes { raw in
            for start in Swift.stride(from: 16, to: raw.count, by: Self.stride) { tally[Int(raw[start])] += 1 }
        }
        self.tally = tally
    }
}
