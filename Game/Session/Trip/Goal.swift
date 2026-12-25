import EngineCore
import simd

/// Something the player does in a chapter, without being told that it counts.
enum Goal: Decodable {
    /// Degrees the head turned away from the bow.
    case looked(Float)
    /// Degrees below the horizon, for some seconds.
    case lookedDown(Float, hold: Float)
    case strokes(Int)
    /// The bow within some degrees of the guide's boat, or of a compass bearing, for some seconds.
    case facing(Target, within: Float, hold: Float)
    /// The bow has come round by so many degrees, to the left below zero.
    case turned(Float)
    /// The boat moves backwards.
    case backward
    /// The boat runs at so many metres a second.
    case pace(Float)
    /// Metres to the guide's boat.
    case close(Float)
    /// The blade lies flat on the water, or the boat on its side, for some seconds.
    case brace(Float)
    case lean(Float)
    /// Went over and came back up.
    case rolled
    /// Metres past the place along the way.
    case passed(Float)
    /// Seconds without a stroke.
    case still(Float)
    case skeg
    /// Metres from the bank.
    case bank(Float)
    /// The steamer's waves have gone by.
    case wake
    /// Seconds in the chapter.
    case seconds(Float)

    enum Target: Equatable {
        case lead
        case bearing(Float)
    }

    struct Group: Decodable {
        let isAny: Bool
        let goals: [Goal]

        private enum Key: String, CodingKey { case any, all }

        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: Key.self)
            isAny = box.contains(.any)
            goals = try box.decode([Goal].self, forKey: isAny ? .any : .all)
        }
    }

    private enum Key: String, CodingKey {
        case turned, rolled, backward, pace, close, brace, lean, looked, lookedDown, strokes, facing, passed,
            still, skeg,
            bank, wake, seconds, within, hold = "for"
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        func number(_ key: Key) throws -> Float? { try box.decodeIfPresent(Float.self, forKey: key) }
        if let degrees = try number(.looked) {
            self = .looked(degrees)
        } else if let degrees = try number(.lookedDown) {
            self = .lookedDown(degrees, hold: try number(.hold) ?? 1)
        } else if let count = try number(.strokes) {
            self = .strokes(Int(count))
        } else if box.contains(.facing) {
            let bearing = try? box.decode(Float.self, forKey: .facing)
            self = .facing(
                bearing.map(Target.bearing) ?? .lead, within: try number(.within) ?? 15,
                hold: try number(.hold) ?? 1)
        } else if let degrees = try number(.turned) {
            self = .turned(degrees)
        } else if box.contains(.rolled) {
            self = .rolled
        } else if box.contains(.backward) {
            self = .backward
        } else if let speed = try number(.pace) {
            self = .pace(speed)
        } else if let metres = try number(.close) {
            self = .close(metres)
        } else if let seconds = try number(.brace) {
            self = .brace(seconds)
        } else if let seconds = try number(.lean) {
            self = .lean(seconds)
        } else if let metres = try number(.passed) {
            self = .passed(metres)
        } else if let seconds = try number(.still) {
            self = .still(seconds)
        } else if let metres = try number(.bank) {
            self = .bank(metres)
        } else if let seconds = try number(.seconds) {
            self = .seconds(seconds)
        } else if box.contains(.skeg) {
            self = .skeg
        } else if box.contains(.wake) {
            self = .wake
        } else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Nobody knows this goal."))
        }
    }

    /// Whether nothing has to be done for it but to wait.
    fileprivate var isRest: Bool {
        switch self {
        case .still, .seconds, .looked: true
        default: false
        }
    }

    /// Whether it stays open for as long as the player likes. A place on the way does not run off.
    fileprivate var isPatient: Bool {
        switch self {
        case .strokes, .passed, .bank: true
        default: false
        }
    }

    /// Whether it comes by itself to who just paddles on.
    fileprivate var isOnTheWay: Bool {
        switch self {
        case .passed, .bank: true
        default: false
        }
    }

    fileprivate var isFacing: Bool { if case .facing = self { true } else { false } }

    /// Whether the boat does something else for it than follow the way.
    fileprivate var leavesCourse: Bool {
        switch self {
        case .facing, .turned, .backward, .close: true
        default: false
        }
    }
}

/// Watches the goals of one chapter. What was met once stays met.
struct GoalWatch {
    private let group: Goal.Group
    private var met: [Bool]
    /// Seconds each goal has been held without a break.
    private var held: [Float]
    /// The bow points where it should right now.
    private(set) var isFacing = false

    init(_ group: Goal.Group) {
        self.group = group
        met = group.goals.map { _ in false }
        held = group.goals.map { _ in 0 }
    }

    var isMet: Bool { group.isAny ? met.contains(true) : !met.contains(false) }
    var isRest: Bool { group.goals.contains(where: \.isRest) }
    var isOnTheWay: Bool { group.goals.allSatisfy(\.isOnTheWay) }
    var isPatient: Bool { group.goals.contains(where: \.isPatient) }
    /// Whether the player has to turn away from the course for it.
    var turnsAway: Bool { group.goals.contains(where: \.isFacing) }
    /// The player comes up to the guide's boat.
    var wantsClose: Bool { group.goals.contains { if case .close = $0 { true } else { false } } }
    var leavesCourse: Bool { group.goals.contains(where: \.leavesCourse) }

    /// `lead` is where the guide's boat lies, and `past` is how far the boat is past the place of the chapter.
    mutating func update(
        _ dt: Float, _ facts: TripFacts, since begun: TripFacts, time: Float, past: Float, lead: SIMD2<Float>
    ) {
        for (index, goal) in group.goals.enumerated() where !met[index] {
            func hold(_ holds: Bool, for seconds: Float) -> Bool {
                held[index] = holds ? held[index] + dt : 0
                return held[index] >= seconds
            }
            switch goal {
            case .looked(let degrees): met[index] = facts.looked >= degrees
            case .lookedDown(let degrees, let seconds):
                met[index] = hold(facts.lookedDown >= degrees, for: seconds)
            case .strokes(let count): met[index] = facts.strokes - begun.strokes >= count
            case .facing(let target, let within, let seconds):
                let bearing: Float
                switch target {
                case .lead: bearing = facts.bearing(to: lead)
                case .bearing(let degrees): bearing = degrees * .pi / 180
                }
                isFacing = abs(angleDelta(bearing - facts.heading)) * 180 / .pi <= within
                met[index] = hold(isFacing, for: seconds)
            case .turned(let degrees):
                let turned = angleDelta(facts.heading - begun.heading) * 180 / .pi
                met[index] = degrees < 0 ? turned <= degrees : turned >= degrees
            case .backward: met[index] = hold(facts.speed < -0.25, for: 0.6)
            case .pace(let speed): met[index] = hold(facts.speed >= speed, for: 1)
            case .close(let metres):
                met[index] = facts.lead.map { simd_distance($0, facts.place) < metres } ?? true
            case .brace(let seconds): met[index] = hold(facts.isBracing, for: seconds)
            case .lean(let seconds): met[index] = hold(facts.isLeaning, for: seconds)
            case .rolled: met[index] = facts.rolls > begun.rolls
            case .passed(let metres): met[index] = past >= metres
            case .still(let seconds): met[index] = hold(facts.idleStrokes > 1.5, for: seconds)
            case .skeg: met[index] = facts.skegDown
            case .bank(let metres): met[index] = facts.bank <= metres
            case .wake: met[index] = facts.wakesPassed > begun.wakesPassed
            case .seconds(let seconds): met[index] = time >= seconds
            }
        }
    }
}
