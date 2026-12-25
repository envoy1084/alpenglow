/// Steers the share of the display's width that is drawn, by what each frame took. It falls within a few frames, or
/// the player sees them come late. It climbs slowly, since nobody misses a sharper picture for a second.
struct DrawnShare {
    static let step: Float = 0.03
    /// Part of a frame's time that stays when nothing is drawn: the simulation, the vertices and the rebuild.
    /// Measured from .33 to .50 of 3024 pixels.
    private static let lasting: Double = 0.6
    /// Frames that say how it goes now, and how it has gone for a while.
    private static let (few, many) = (10, 45)
    /// Frames of one share before it may fall again. Heavy passes take turns of three.
    private static let least = 4
    /// Frames at the smallest share before mirror and shade have to wait longer, and the longest wait.
    private static let (strained, mostRelief) = (120, 2)

    private(set) var share: Float
    /// Frames by which the lake's mirror and the shade on the bank come later than asked for, when a smaller share is
    /// not allowed.
    private(set) var relief = 0
    private var recent: [Double] = []
    /// Frames since the last change, and since a climb that has not been taken back so far.
    private var settled = 0
    private var climbed: Int?
    /// Frames a climb must last to count as right, which is also the longest wait for the next.
    private static let proven = 10 * many
    /// Frames from a change to a climb. Doubled when a climb was a mistake, so that the picture does not swing.
    private var patience = DrawnShare.many

    init(_ share: Float = 0.5) { self.share = share }

    /// `seconds` is what a frame drawn at `share` with `relief` cost. Late news of another size is left out.
    mutating func add(_ seconds: Double, share: Float, relief: Int) {
        guard share == self.share, relief == self.relief else { return }
        recent.append(seconds)
        if recent.count > Self.many { recent.removeFirst() }
    }

    /// Call once a frame. `aim` is what nine of ten frames should stay under.
    mutating func steer(within range: ClosedRange<Float>, aim: Double) {
        settled += 1
        climbed = climbed.map { $0 + 1 }
        if let climbed, climbed > Self.proven { (self.climbed, patience) = (nil, Self.many) }
        if !range.contains(share) { return change(to: min(range.upperBound, max(range.lowerBound, share))) }
        guard recent.count >= Self.least else { return }
        let now = Self.slow(recent.suffix(Self.few))
        if now > aim {
            fall(range, aim, now)
        } else if recent.count == Self.many, settled > patience {
            climb(range, aim)
        }
    }

    private mutating func fall(_ range: ClosedRange<Float>, _ aim: Double, _ now: Double) {
        guard share > range.lowerBound else {
            // Fewer mirrors leave a dear frame as dear as it was, and only help when there are too many of them.
            if settled > Self.strained, recent.count == Self.many, mean > aim, relief < Self.mostRelief {
                relief += 1
                takeBack()
                restart()
            }
            return
        }
        takeBack()
        // Two steps at most: a single hitch must not cost the whole picture its sharpness.
        let next = max(range.lowerBound, share - Self.step)
        let isEnough = now * Self.cost(from: share, to: next) < aim
        change(to: isEnough ? next : max(range.lowerBound, next - Self.step))
    }

    private mutating func takeBack() {
        guard climbed != nil else { return }
        (climbed, patience) = (nil, min(patience * 2, Self.proven))
    }

    private mutating func climb(_ range: ClosedRange<Float>, _ aim: Double) {
        if relief > 0 {
            // The mirror is worth more than a sharper picture. What its turns cost shows only once they are back.
            guard mean < aim * 0.93 else { return }
            relief -= 1
            climbed = 0
            return restart()
        }
        let next = min(range.upperBound, share + Self.step)
        guard next > share, Self.slow(recent[...]) * Self.cost(from: share, to: next) < aim * 0.95 else { return }
        change(to: next)
        climbed = 0
    }

    private mutating func change(to next: Float) {
        share = next
        restart()
    }

    private mutating func restart() {
        settled = 0
        recent = []
    }

    /// How many times as long a frame takes at another share.
    private static func cost(from old: Float, to new: Float) -> Double {
        lasting + (1 - lasting) * Double((new * new) / (old * old))
    }

    private var mean: Double { recent.reduce(0, +) / Double(recent.count) }

    /// The time nine of ten frames stay under. One hitch alone does not raise it.
    private static func slow(_ times: ArraySlice<Double>) -> Double {
        times.sorted()[times.count * 9 / 10 - 1]
    }
}
