import Foundation

extension Capture {
    /// Settings for one picture or one run, over the usual ones: --set "graphics.glare=2,reading.colours=deutan"
    static var settings: Settings { settings(value("set") ?? "") }

    static func settings(_ words: String) -> Settings {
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
        return (try? JSONSerialization.data(withJSONObject: all)).map(Settings.reading) ?? Settings()
    }
}
