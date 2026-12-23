import Foundation

/// Small JSON files in Application Support/Alpenglow.
struct SaveFolder {
    let folder: URL

    static var standard: SaveFolder {
        SaveFolder(folder: URL.applicationSupportDirectory.appendingPathComponent("Alpenglow", isDirectory: true))
    }

    /// Nil when nothing was saved yet or the file cannot be read any more. The game then starts fresh.
    func read<Value: Decodable>(_ name: String) -> Value? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".json")) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    /// The same, but what the file does not say, or says in a way this version cannot read, stays as in `usual`.
    func read<Value: Codable>(_ name: String, over usual: Value) -> Value {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(name + ".json")) else { return usual }
        return SavedValues.reading(data, over: usual)
    }

    func write<Value: Encodable>(_ value: Value, as name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(value).write(to: folder.appendingPathComponent(name + ".json"), options: .atomic)
    }
}

/// What the player has done so far.
struct Progress: Codable, Equatable {
    /// Furthest stop reached on the tour.
    var tourStop: Int?
    /// Metres paddled over all trips.
    var distance: Float = 0
    /// Controls already used, so their hints stay away.
    var learned: Set<Action> = []
}
