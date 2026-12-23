import EngineCore
import Foundation
import simd

/// Chooses when music plays, which piece, and how many of its players join in. Silence is most of it.
final class Score {
    /// Stems of every piece, in the order Art/Sound/score.py writes them.
    private static let stems = ["keys", "strings", "plucked", "horn"]

    struct Piece {
        var name: String
        /// How well it fits each hour. Hours may run past midnight.
        var hours: ClosedRange<Float>
        /// Played when a place is found.
        var arrival = false
    }

    static let pieces = [
        Piece(name: "FirstLight", hours: 4...10),
        Piece(name: "OpenWater", hours: 9...18),
        Piece(name: "HighMeadow", hours: 10...19),
        Piece(name: "WhiteFalls", hours: 7...21, arrival: true),
        Piece(name: "Afterglow", hours: 17.5...22),
        Piece(name: "NightLake", hours: 21...29),
    ]

    private let folder: URL
    private(set) var playing: MusicStream?
    /// Kept until the audio thread has surely let go of it.
    private var retired: MusicStream?
    private(set) var name: String?
    private var silence: Float
    private var last: String?
    private var wonder: Float = 0
    private var grand = false
    /// Who sits out this time, so a piece that comes back is not the same twice.
    private var cast = SIMD4<Float>(repeating: 1)
    private var heard: [String: Int] = [:]
    private var calm: Float = 0
    private var noise = Noise(431)
    private(set) var levels = SIMD4<Float>.zero
    /// Seconds at which the bars of each piece begin. See Art/Sound/bars.py.
    private let bars: [String: [Float]]

    /// The bar that plays now and how much of it is left, in seconds. Nil in silence.
    var bar: (length: Float, left: Float)? {
        guard let playing, let name, let starts = bars[name],
            let next = starts.firstIndex(where: { $0 > playing.seconds }), next > 0
        else { return nil }
        return (starts[next] - starts[next - 1], starts[next] - playing.seconds)
    }

    init(_ folder: URL) {
        self.folder = folder
        // Without the list the film cuts on the paddle strokes, as it does in silence.
        bars =
            (try? JSONDecoder().decode(
                [String: [Float]].self, from: Data(contentsOf: folder.appendingPathComponent("Bars.json")))) ?? [:]
        silence = 14
    }

    /// Keys, strings, plucked and horn for each return of a piece.
    private static let casts: [SIMD4<Float>] = [
        [1, 1, 1, 1], [1, 0, 0.9, 0], [0.8, 1, 0, 1], [1, 0.8, 0, 0], [0.55, 0.7, 1, 0],
    ]

    /// A landmark or a turn in the tour. The next piece comes sooner, and the horn answers. The Giessbach has its own.
    func arrive(grand: Bool) {
        wonder = 1
        self.grand = grand
        if playing == nil { silence = min(silence, 5) }
    }

    /// Starts one piece now, whatever the hour.
    func play(_ name: String) throws {
        let urls = Self.stems.map { folder.appendingPathComponent("\(name)-\($0).m4a") }
        retired = playing
        playing = try MusicStream(urls)
        self.name = name
        last = name
        let turn = heard[name, default: 0]
        heard[name] = turn + 1
        cast = wonder > 0.5 ? Self.casts[0] : Self.casts[turn % Self.casts.count]
        // The harp carries the harmony under the meadow tune.
        if name == "HighMeadow" { cast.z = 1 }
    }

    func stop() {
        retired = playing
        playing = nil
        name = nil
        silence = noise.between(110, 230)
    }

    private func choose(_ hour: Float) -> String? {
        func fits(_ piece: Piece) -> Bool { piece.hours.contains(hour) || piece.hours.contains(hour + 24) }
        if wonder > 0.5, grand, last != "WhiteFalls" { return "WhiteFalls" }
        let fitting = Self.pieces.filter { fits($0) && !$0.arrival }
        let fresh = fitting.filter { $0.name != last }
        return (fresh.isEmpty ? fitting : fresh).first.map { _ in
            (fresh.isEmpty ? fitting : fresh).any(&noise).name
        }
    }

    /// `journey` is the share of the tour that lies behind, `open` how far out on the lake the boat is.
    func update(hour: Float, speed: Float, open: Float, journey: Float, waiting: Bool, _ dt: Float) {
        wonder *= exp(-dt / 70)
        let still = 1 - min(1, abs(speed) / 1.5)
        calm += (still - calm) * min(1, dt / 9)
        if let playing {
            playing.refill(waiting: waiting)
            if playing.finished { stop() }
        } else {
            silence -= dt
            if silence <= 0, let name = choose(hour) {
                // A missing file must not end the game. The lake is good company.
                do { try play(name) } catch { silence = 600 }
            }
        }
        let evening = min(1, max(0, (hour - 17) / 2))
        // Keys carry the tune. Strings open with the view, plucked strings with the paddling, the horn is rare.
        levels =
            [
                1,
                0.45 + 0.55 * min(1, max(open, wonder, journey * 0.8)),
                0.35 + 0.65 * (1 - calm),
                min(1, max(wonder, evening, journey > 0.85 ? 1 : 0, open * 0.7)),
            ] * cast
    }
}
