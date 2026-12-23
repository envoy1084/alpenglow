import EngineCore
import Foundation
import simd

/// Chooses when music plays, which piece, and how many of its players join in. Silence is most of it.
final class Score {
    /// Stems of every piece, in the order Art/Sound/score.py writes them.
    private static let stems = ["keys", "strings", "plucked", "horn"]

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
    private var needs = SIMD4<Float>.zero
    private var calm: Float = 0
    /// Seconds in the water.
    private var overboard: Float = 0
    private var hush: Float = 1
    private var fade: Float = 1
    private var leaving = false
    private var settled = SIMD4<Float>.zero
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

    /// Keys, strings, plucked and horn for each return of a piece. Strings and harp are written to sit behind the
    /// keys, so they step forward when they take over.
    private static let casts: [SIMD4<Float>] = [
        [1, 1, 1, 1], [1, 0, 1.7, 0], [0.6, 2.2, 0, 1], [1, 1.5, 0, 0], [0.45, 1.6, 1.7, 0],
    ]

    /// A landmark or a turn in the tour. The next piece comes sooner, and the horn answers. The Giessbach has its own.
    func arrive(grand: Bool) {
        wonder = 1
        self.grand = grand
        if playing == nil { silence = min(silence, 5) }
    }

    /// Starts one piece now, whatever the hour. `turn` counts how often it has been heard.
    func play(_ name: String, turn: Int? = nil) throws {
        let urls = Self.stems.map { folder.appendingPathComponent("\(name)-\($0).m4a") }
        retired = playing
        playing = try MusicStream(urls)
        self.name = name
        last = name
        let turn = turn ?? heard[name, default: 0]
        heard[name] = turn + 1
        let needs = Piece.all.first { $0.name == name }?.needs ?? .zero
        cast = pointwiseMax(needs, wonder > 0.5 ? Self.casts[0] : Self.casts[turn % Self.casts.count])
        // Who carries the tune plays as written.
        cast.replace(with: pointwiseMin(cast, SIMD4(repeating: 1.1)), where: needs .> 0.6)
        self.needs = needs
        fade = 1
        leaving = false
    }

    private func stop(silence: ClosedRange<Float>) {
        retired = playing
        playing = nil
        name = nil
        self.silence = noise.between(silence.lowerBound, silence.upperBound)
    }

    private func choose(_ mood: Mood) -> String? {
        if wonder > 0.5, grand, last != Piece.falls, mood.storm < 0.5 { return Piece.falls }
        let fitting = Piece.all.map { ($0.name, $0.suits(mood) * ($0.name == last ? 0.15 : 1)) }.filter {
            $0.1 > 0
        }
        var pick = noise.unit() * fitting.reduce(0) { $0 + $1.1 }
        for (name, weight) in fitting {
            pick -= weight
            if pick <= 0 { return name }
        }
        return fitting.last?.0
    }

    func update(_ mood: Mood, waiting: Bool, _ dt: Float) {
        wonder *= exp(-dt / 70)
        let still = 1 - min(1, abs(mood.speed) / 1.5)
        calm += (still - calm) * min(1, dt / 9)
        turnTo(mood, dt)
        if let playing {
            playing.refill(waiting: waiting)
            if playing.finished {
                stop(silence: mood.storm > 0.5 ? 25...60 : 110...230)
            } else if fade < 0.004 {
                stop(silence: mood.storm > 0.5 ? 2...5 : 18...35)
            }
        } else {
            silence -= dt
            if silence <= 0, let name = choose(mood) {
                // A missing file must not end the game. The lake is good company.
                do { try play(name) } catch { silence = 600 }
            }
        }
        balance(mood, dt)
    }

    /// A storm or a capsize does not wait for the last bar.
    private func turnTo(_ mood: Mood, _ dt: Float) {
        overboard = mood.overboard ? overboard + dt : 0
        // The water closes over the music at once. It finds its way back slowly, or not at all after a long swim.
        hush += ((mood.overboard ? 0 : 1) - hush) * (1 - exp(-dt / (mood.overboard ? 0.12 : 3)))
        if overboard > 10 { leaving = true }
        if mood.storm > 0.6, name != nil, name != Piece.storm { leaving = true }
        if leaving { fade *= exp(-dt / 1.1) }
        guard playing == nil else { return }
        let theme = (Piece.all.first { $0.name == Piece.theme }?.suits(mood) ?? 0) > 25
        if mood.storm > 0.6, last != Piece.storm { silence = min(silence, 6) }
        if theme, last != Piece.theme { silence = min(silence, 12) }
        if mood.overboard { silence = max(silence, 12) }
    }

    private func balance(_ mood: Mood, _ dt: Float) {
        let evening = min(1, max(0, (mood.hour - 17) / 2))
        // Keys carry the tune. Strings open with the view, plucked strings with the paddling, the horn is rare.
        var goal = SIMD4<Float>(
            1, 0.45 + 0.55 * min(1, max(mood.open, wonder, mood.journey * 0.8)), 0.35 + 0.65 * (1 - calm),
            min(1, max(wonder, evening, mood.journey > 0.85 ? 1 : 0, mood.open * 0.7)))
        goal = pointwiseMax(goal * cast, needs)
        // The storm piece grows with the storm.
        if name == Piece.storm { goal *= 0.55 + 0.65 * mood.storm }
        settled += (goal - settled) * (1 - exp(-dt / 1.6))
        levels = settled * hush * fade
    }
}
