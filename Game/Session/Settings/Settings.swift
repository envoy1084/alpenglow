import Foundation

/// Everything the player can choose. Saved between runs, read by the picture, the boat and the sound.
struct Settings: Codable, Equatable {
    var display = Display()
    var graphics = Graphics()
    var cameras = Cameras()
    var volumes = Volumes()
    var hands = Hands()
    var ride = Ride()
    var reading = Reading()
    var outing = Outing()
    /// Who thinks of the strokes: the game, or the player.
    var controlMode = ControlMode.simple

    enum ControlMode: String, Codable, CaseIterable { case simple, advanced }

    /// Lays a saved file over the defaults, value by value. A setting that is new, or holds something this version
    /// does not know, keeps its default, and the rest of the file still counts.
    static func reading(_ data: Data) -> Settings { SavedValues.reading(data, over: Settings()) }
}

/// Reads files from older and newer versions without losing what they agree on.
enum SavedValues {
    static func reading<Value: Codable>(_ data: Data, over usual: Value) -> Value {
        guard let saved = try? JSONSerialization.jsonObject(with: data),
            let base = (try? JSONEncoder().encode(usual)).flatMap({ try? JSONSerialization.jsonObject(with: $0) })
        else { return usual }
        if let whole: Value = decode(laid(saved, over: base)) { return whole }
        // Something in the file does not fit. Take the values one at a time and leave out those that break it.
        var good = base
        for (path, value) in leaves(saved) {
            let tried = setting(good, path[...], to: value)
            if (decode(tried) as Value?) != nil { good = tried }
        }
        return decode(good) ?? usual
    }

    private static func decode<Value: Decodable>(_ object: Any) -> Value? {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: .fragmentsAllowed) else {
            return nil
        }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    private static func laid(_ top: Any, over base: Any) -> Any {
        guard let top = top as? [String: Any], let base = base as? [String: Any] else { return top }
        return base.merging(top) { laid($1, over: $0) }
    }

    private static func leaves(_ object: Any, at path: [String] = []) -> [([String], Any)] {
        guard let group = object as? [String: Any] else { return [(path, object)] }
        return group.sorted { $0.key < $1.key }.flatMap { leaves($0.value, at: path + [$0.key]) }
    }

    private static func setting(_ object: Any, _ path: ArraySlice<String>, to value: Any) -> Any {
        guard let first = path.first else { return value }
        var group = object as? [String: Any] ?? [:]
        group[first] = setting(group[first] ?? [String: Any](), path.dropFirst(), to: value)
        return group
    }
}
