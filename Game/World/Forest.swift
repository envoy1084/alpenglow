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
    static let kinds = pictured + bank.map(\.mesh)

    static func conifer(_ name: String) -> Bool {
        name.hasPrefix("Spruce") || name.hasPrefix("Fir") || name.hasPrefix("Larch") || name.hasPrefix("Snag")
            || name.hasPrefix("Yew")
    }

    static let levels = 4
    /// Bytes per plant. Mirrors `Plant` in Shaders/Forest.h.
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
