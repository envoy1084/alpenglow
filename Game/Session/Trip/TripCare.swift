import EngineCore
import simd

/// Notices when it goes differently, and knows what a good guide would say then. Each word at most twice.
struct TripCare {
    enum Bark: String {
        case over, swimming, aground, tired, blown, wander
        case late = "late:25"
        case laterStill = "late:70"
        case astray = "astray:1"
        case farAstray = "astray:2"
        case far = "far:250"
        case bend
        /// Rolled back up.
        case up

        var name: String { rawValue }
        var isRescue: Bool { self == .over || self == .swimming || self == .aground }
    }

    /// The player went their own way. The guide waits, and the trip goes on when they come back.
    var isAway = false
    /// Share of the wind that is left. It drops when it has pushed the boat off the way.
    private(set) var calm: Float = 1
    /// Seconds until the keys show.
    private(set) var promptAfter: Float = 6

    /// Times the boat went over.
    private(set) var falls = 0
    private var isOver = false
    private var rolls = 0

    private var count: [Bark: Int] = [:]
    /// What was said since the thing it is about began.
    private var recent: Set<Bark> = []
    private var astray: Float = 0
    private var far: Float = 0
    private var blown: Float = 0
    private var stones: Float = 0

    mutating func newLesson() { recent.subtract([.late, .laterStill]) }

    func times(_ bark: Bark) -> Int { count[bark, default: 0] }

    mutating func said(_ bark: Bark) {
        count[bark, default: 0] += 1
        recent.insert(bark)
    }

    /// `course` is the bearing along the way and `off` the metres beside it. `isBusy` is a player who has to stand still or turn.
    mutating func update(_ dt: Float, _ facts: TripFacts, course: Float?, off: Float, isBusy: Bool) -> Bark? {
        calm = min(1, calm + (blown > 0 ? 0 : dt / 60))
        blown = max(0, blown - dt)
        stones = facts.isAground ? stones + dt : 0
        if facts.isOver, !isOver { falls += 1 }
        isOver = facts.isOver
        if !facts.isOver { recent.remove(.over) }
        if !facts.isSwimming { recent.remove(.swimming) }
        if stones == 0 { recent.remove(.aground) }
        if facts.idle < 1 { recent.subtract([.late, .laterStill]) }
        if facts.rolls > rolls {
            rolls = facts.rolls
            recent.remove(.up)
            return fresh(.up)
        }
        if facts.isSwimming { return fresh(.swimming) }
        if facts.isOver { return fresh(.over) }
        if stones > 3 { return fresh(.aground) }
        if isAway {
            far = off > 250 ? far + dt : 0
            if off < 60, course == nil || !isTurnedAway(facts, course, most: 90) { comeBack() }
            return far > 60 ? fresh(.far) : nil
        }
        if off > 60, facts.wind > 3, astray < 5, blown == 0 {
            (blown, calm) = (60, 0.5)
            return fresh(.blown)
        }
        if let bark = lose(dt, facts, course) { return bark }
        if facts.isTired { return fresh(.tired) }
        guard !isBusy, astray < 1 else { return nil }
        if facts.idle > 70 { return fresh(.laterStill) }
        return facts.idle > 25 ? fresh(.late) : nil
    }

    private func isTurnedAway(_ facts: TripFacts, _ course: Float?, most: Float) -> Bool {
        course.map { abs(angleDelta($0 - facts.heading)) * 180 / .pi > most } ?? false
    }

    private mutating func lose(_ dt: Float, _ facts: TripFacts, _ course: Float?) -> Bark? {
        if course != nil, isTurnedAway(facts, course, most: 70) {
            // Who only drifts and looks around is not going anywhere.
            if facts.speed > 0.5 { astray += dt }
        } else {
            astray = max(0, astray - 3 * dt)
            if astray == 0 { recent.subtract([.astray, .farAstray]) }
        }
        if astray > 60 {
            isAway = true
            return fresh(.wander)
        }
        return astray > 25 ? fresh(.farAstray) : astray > 12 ? fresh(.astray) : nil
    }

    private mutating func comeBack() {
        (isAway, astray, far) = (false, 0, 0)
        recent.subtract([.astray, .farAstray, .wander, .far])
    }

    private func fresh(_ bark: Bark) -> Bark? {
        recent.contains(bark) || count[bark, default: 0] >= 2 ? nil : bark
    }
}
