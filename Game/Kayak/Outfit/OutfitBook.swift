/// The outfit the player wears now and those they kept under a name.
struct OutfitBook: Codable, Equatable {
    struct Kept: Codable, Equatable {
        var name: String
        var outfit: Outfit
    }

    static let places = 8

    var worn = Outfit()
    private(set) var kept: [Kept] = []

    /// Keeps what is worn under a name of its own. Nil when all places are taken.
    @discardableResult
    mutating func keep() -> String? {
        guard kept.count < Self.places else { return nil }
        let used = Set(kept.map(\.name))
        guard let name = (1...Self.places).map({ "Outfit \($0)" }).first(where: { !used.contains($0) }) else {
            return nil
        }
        kept.append(Kept(name: name, outfit: worn))
        return name
    }

    mutating func wear(_ index: Int) { worn = kept[index].outfit }

    mutating func replace(_ index: Int) { kept[index].outfit = worn }

    mutating func rename(_ index: Int, _ name: String) { if !name.isEmpty { kept[index].name = name } }

    mutating func drop(_ index: Int) { kept.remove(at: index) }
}
