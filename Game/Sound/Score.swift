import EngineCore
import Foundation
import simd

/// Chooses when music plays, which piece, and how many of its players join in. Silence is most of it.
final class Score {
    /// What a guided day wants to hear now.
    struct Programme: Equatable {
        var piece: String?
        var ending = false
    }

    private static let stems = ["keys", "strings", "plucked", "horn"]
    private let folder: URL
    private(set) var playing: MusicStream?
    /// Kept until the audio thread has let go of it.
    private var retired: MusicStream?
    private(set) var name: String?
    private var heard: Set<String> = []
    private var moments = MusicMoments()
    private var rest: Float = 90
    private var credit: Float = 0
    private var rehearsal = false
    /// Seconds since the guided day asked for the piece that is not playing yet.
    private var called: Float = 0
    private var requested: String?
    private var arrival: SIMD2<Float>?
    private var hornAt: Float?
    private var leaveAt: Float?
    private var stopAt: Float?
    private var overboard: Float = 0
    private var rescue: Float = 1
    private var cast = SIMD4<Float>(repeating: 1)
    private var needs = SIMD4<Float>.zero
    private var settled = SIMD4<Float>.zero
    private var noise = Noise(431)
    private(set) var levels = SIMD4<Float>.zero
    private let bars: [String: [Float]]

    /// Keep the short discovery call out of the opening silence and the score.
    var canAnswer: Bool { playing == nil && rest <= 0 }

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
    }

    func endTrip() {
        stop()
        heard.removeAll()
        moments = MusicMoments()
        requested = nil
        called = 0
        rest = 90
        credit = 0
        rescue = 1
        overboard = 0
    }

    /// The capture tool can audition a particular arrangement regardless of the trip.
    func play(_ name: String, turn: Int? = nil) throws {
        try start(name)
        rehearsal = true
        let casts: [SIMD4<Float>] = [
            [1, 1, 1, 1], [1, 0, 1.7, 0], [0.6, 2.2, 0, 1], [1, 1.5, 0, 0], [0.45, 1.6, 1.7, 0],
        ]
        cast = pointwiseMax(needs, casts[max(0, turn ?? 0) % casts.count])
        cast.replace(with: pointwiseMin(cast, SIMD4(repeating: 1.1)), where: needs .> 0.6)
    }

    private func start(_ name: String, guided: Bool = false) throws {
        let urls = Self.stems.map { folder.appendingPathComponent("\(name)-\($0).m4a") }
        if let playing { retired = playing }
        // The files have two seconds of lead-in before the first downbeat.
        playing = try MusicStream(urls, from: guided ? bars[name]?.first ?? 0 : 0)
        heard.insert(name)
        self.name = name
        needs = Piece.all.first { $0.name == name }?.needs ?? .zero
        cast = SIMD4(repeating: 1)
        settled = .zero
        levels = .zero
        leaveAt = nil
        stopAt = nil
        hornAt = nil
        arrival = nil
    }

    private func stop() {
        if let playing { retired = playing }
        playing = nil
        name = nil
        levels = .zero
        rehearsal = false
        rest = 90
    }

    /// A guided day is written like a film. A free one earns its music.
    private func next(_ moment: MusicMoments.Cue?, _ mood: Mood) -> String? {
        if let programme = mood.programme {
            guard !programme.ending, let piece = programme.piece, !heard.contains(piece), called > 6 else {
                return nil
            }
            return piece
        }
        guard let moment, rest <= 0, credit >= 20 else { return nil }
        return choose(moment, mood)
    }

    private func choose(_ moment: MusicMoments.Cue, _ mood: Mood) -> String? {
        switch moment {
        case .storm: return heard.contains(Piece.storm) ? nil : Piece.storm
        case .arrival where mood.goal?.falls == true:
            return heard.contains(Piece.falls) ? nil : Piece.falls
        case .lastLight where !heard.contains(Piece.theme): return Piece.theme
        default: break
        }
        let fitting = Piece.all.filter { !heard.contains($0.name) && $0.suits(mood) > 0 }
        var pick = noise.unit() * fitting.reduce(0) { $0 + $1.suits(mood) }
        for piece in fitting {
            pick -= piece.suits(mood)
            if pick <= 0 { return piece.name }
        }
        return fitting.last?.name
    }

    func update(_ mood: Mood, waiting: Bool, _ dt: Float) {
        let moment = moments.update(mood, dt)
        if requested != mood.programme?.piece {
            requested = mood.programme?.piece
            called = 0
        }
        if requested != nil && requested != name { called += dt }
        // Save 32 seconds in every hundred. Reserve the next bar and the whole exit before spending the last.
        credit += dt * (playing == nil ? 0.32 : -0.68)
        rest -= dt
        overboard = mood.overboard ? overboard + dt : 0
        rescue += ((mood.overboard ? 0 : 1) - rescue) * (1 - exp(-dt / (mood.overboard ? 0.12 : 3)))

        if let playing {
            playing.refill(waiting: waiting)
            if playing.finished { return stop() }
            let seconds = playing.seconds
            let next = bar?.left ?? 0
            let interrupted = mood.hush > 0 || overboard > 10 || (mood.storm > 0.6 && name != Piece.storm)
            if let programme = mood.programme, let name, let starts = bars[name], let last = starts.last {
                // Leave room for the next downbeat and a whole number of bars of release, even at the file end.
                if leaveAt == nil {
                    if interrupted || programme.ending || programme.piece != name {
                        let first = seconds + next
                        leaveAt = first
                        stopAt = starts.first { $0 >= first + 6 } ?? last
                    } else if seconds >= last - 12 {
                        leaveAt = starts.last { $0 <= last - 6 } ?? last - 6
                        stopAt = last
                    }
                }
            } else if leaveAt == nil, interrupted || (!rehearsal && credit <= (8 + next) * 0.68) {
                leaveAt = seconds + next
            }
            if let leaveAt, seconds >= (stopAt ?? leaveAt + 8) { return stop() }
        } else {
            guard !mood.overboard, mood.hush == 0, let name = next(moment, mood) else { return }
            do {
                try start(name, guided: mood.programme != nil)
                if mood.programme == nil, moment == .arrival { arrival = mood.goal?.spot }
            } catch {
                // A missing recording must not interrupt the trip or send us to disk at every flash.
                heard.insert(name)
                return
            }
        }
        balance(mood, dt)
    }

    private func balance(_ mood: Mood, _ dt: Float) {
        guard let playing else { return }
        let seconds = playing.seconds
        let evening = min(1, max(0, (mood.hour - 17) / 2))
        var goal = SIMD4<Float>(
            1, 0.45 + 0.55 * max(mood.open, mood.journey * 0.8), 0.35 + 0.65 * min(1, abs(mood.speed) / 1.5),
            max(evening, mood.journey > 0.85 ? 1 : 0, mood.open * 0.7))
        goal = pointwiseMax(goal * cast, needs)
        if name == Piece.storm { goal *= 0.55 + 0.65 * mood.storm }
        if let arrival {
            if let target = mood.goal, target.spot == arrival {
                if target.revealed, hornAt == nil { hornAt = seconds + (bar?.left ?? 0) }
                goal = [1, target.distance <= 150 ? 1 : 0, 0, seconds >= (hornAt ?? .infinity) ? 1 : 0]
            } else if hornAt == nil {
                leaveAt = leaveAt ?? seconds + (bar?.left ?? 0)
            }
        }
        settled += (goal - settled) * (1 - exp(-dt / 1.6))
        levels = settled * rescue
        if let leaveAt {
            // The horn goes first. Keys carry the last two seconds alone.
            let duration = max(0.01, (stopAt ?? leaveAt + 8) - leaveAt)
            let elapsed = SIMD4<Float>(repeating: (seconds - leaveAt) * 8 / duration)
            levels *= simd_clamp((SIMD4(8, 6, 5, 3) - elapsed) / 3, .zero, SIMD4(repeating: 1))
        }
    }
}
