import Foundation

extension Capture {
    /// Settings for one picture or one run. `--preset low` chooses a look, and --set
    /// "graphics.glare=2,reading.colours=deutan" changes single things of it.
    static var settings: Settings {
        var usual = Settings()
        if let level = value("preset").flatMap(Settings.Graphics.Level.init) { usual.choose(level) }
        return settings(value("set") ?? "", over: usual)
    }

    /// An outfit by the name of a preset, then changes to it:
    /// --wear "Long_tour,-dryBag,+flag,deck=night,pattern=stripe,rear=20"
    static var outfit: Outfit { outfit(value("wear") ?? "") }

    static func outfit(_ words: String) -> Outfit {
        var worn = Outfit()
        var changes: [String: Any] = [:]
        for word in words.split(separator: ",").map(String.init) {
            if let preset = Outfit.presets.first(where: { $0.name == word.replacing("_", with: " ") }) {
                worn = preset.outfit
            } else if let piece = Gear(rawValue: String(word.dropFirst())) {
                if word.hasPrefix("-") { worn.gear.remove(piece) } else { worn.gear.insert(piece) }
            } else if let sides = Optional(word.split(separator: "=").map(String.init)), sides.count == 2 {
                changes[sides[0]] =
                    Double(sides[1]).map { $0 as Any } ?? Bool(sides[1]).map { $0 as Any } ?? sides[1]
            }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: changes) else { return worn }
        return SavedValues.reading(data, over: worn)
    }

    static func settings(_ words: String, over usual: Settings) -> Settings {
        var file: [String: [String: Any]] = [:]
        var top: [String: Any] = [:]
        for word in words.split(separator: ",") {
            let sides = word.split(separator: "=", maxSplits: 1).map(String.init)
            guard sides.count == 2 else { continue }
            let value: Any = Double(sides[1]).map { $0 as Any } ?? Bool(sides[1]).map { $0 as Any } ?? sides[1]
            let path = sides[0].split(separator: ".").map(String.init)
            if path.count == 2 { file[path[0], default: [:]][path[1]] = value } else { top[path[0]] = value }
        }
        let all = top.merging(file) { _, group in group }
        // The words are plain values, which always make a file.
        return (try? JSONSerialization.data(withJSONObject: all)).map { SavedValues.reading($0, over: usual) }
            ?? usual
    }
}
