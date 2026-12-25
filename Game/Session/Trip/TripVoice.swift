import Foundation

/// Says one line at a time. What matters more goes first, and a line that was cut off comes back once.
struct TripVoice {
    enum Rank: Int, Comparable {
        case chat, story, teaching, rescue
        static func < (a: Rank, b: Rank) -> Bool { a.rawValue < b.rawValue }
    }

    struct Speech {
        let text: String
        let seconds: Float
        var gap: Float = 0.8
        var rank = Rank.story
        /// The moment it belongs to. Nil for one that stands alone.
        var cue: Trip.Cue?
        fileprivate var wasCut = false

        init(_ line: Trip.Line, _ rank: Rank) {
            (text, seconds, gap, cue) = (line.text, line.seconds, line.gap, line.on)
            self.rank = rank
        }

        init(_ bark: Trip.Bark, _ rank: Rank) {
            (text, seconds) = (bark.text, bark.seconds)
            self.rank = rank
        }

        init(_ line: Trip.Tale.Line) {
            (text, seconds, gap) = (line.text, line.seconds, line.gap ?? TripTeller.gap)
            rank = .chat
        }
    }

    /// What is being said now.
    private(set) var line: String?
    private(set) var spoken = 0
    private var now: Speech?
    private var queue: [Speech] = []
    private var left: Float = 0
    private var pause: Float = 1
    /// Seconds since the last word.
    private(set) var silence: Float = 0

    var isIdle: Bool { now == nil && queue.isEmpty }
    /// Idle, and the quiet after the last line is over as well.
    var isResting: Bool { isIdle && pause <= 0 }
    func waits(for cue: Trip.Cue) -> Bool { queue.contains { $0.cue == cue } }
    func isSaying(_ cue: Trip.Cue) -> Bool { now?.cue == cue }

    /// Says nothing for a while, so that the listener can see what it is about.
    mutating func wait(_ seconds: Float) { pause = max(pause, seconds) }

    mutating func say(_ speech: Speech) {
        if let now, speech.rank > now.rank, speech.rank == .rescue {
            // It is only worth hearing again if most of it was lost.
            if !now.wasCut, left > now.seconds * 0.3 {
                var again = now
                again.wasCut = true
                queue.insert(again, at: 0)
            }
            stop(gap: 0.1)
        }
        let place = queue.firstIndex { $0.rank < speech.rank } ?? queue.count
        queue.insert(speech, at: place)
    }

    /// Forgets what has not been said yet, as far as it is about the lake or a lesson.
    mutating func forget(_ isPast: (Speech) -> Bool = { _ in true }) {
        queue.removeAll { $0.rank != .rescue && isPast($0) }
    }

    /// `patience` stretches the time to read. `words` stand in for names in braces.
    mutating func update(_ dt: Float, patience: Float = 1, words: [String: String]) {
        silence = now == nil ? silence + dt : 0
        if let now {
            left -= dt / max(0.1, patience)
            if left <= 0 { stop(gap: now.gap) }
            return
        }
        pause -= dt
        guard pause <= 0, !queue.isEmpty else { return }
        let next = queue.removeFirst()
        now = next
        left = next.seconds
        spoken += 1
        line = words.reduce(next.text) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
    }

    private mutating func stop(gap: Float) {
        (now, line, pause) = (nil, nil, gap)
    }
}
