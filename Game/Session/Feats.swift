import EngineCore
import Foundation
import simd

/// Small things a paddler gets better at. Nobody asks for them: who beats their own best hears so in one sentence.
struct Feats {
    enum Kind: String, Codable {
        /// Metres on nothing but the last strokes.
        case glide
        /// Seconds from the water closing overhead to sitting up again.
        case roll
        /// Seconds on one course with the wind from the side.
        case line
    }

    struct Best: Equatable {
        let kind: Kind
        let value: Float
    }

    /// Below these nobody would call it a feat.
    private static let least: [String: Float] = ["glide": 24, "roll": 9, "line": 60]
    private static let strokes = 3
    /// Radians the bow may stray from its line, and how far across the wind must blow.
    private static let stray: Float = 0.09
    private static let sideWind: Float = 3.5

    private(set) var bests: [String: Float]
    private var from: SIMD2<Float>?
    private var pulled = 0
    private var under: Float?
    private var course: Float = 0
    private var held: Float = 0

    init(_ bests: [String: Float] = [:]) { self.bests = bests }

    struct Moment {
        var place: SIMD2<Float> = .zero
        var speed: Float = 0
        var heading: Float = 0
        /// Strokes since the trip began.
        var strokes = 0
        var isPulling = false
        var isOver = false
        /// Metres a second across the boat.
        var sideWind: Float = 0
    }

    /// Something done better than ever before, once it is over.
    mutating func update(_ dt: Float, _ now: Moment) -> Best? {
        if let time = under {
            under = now.isOver ? time + dt : nil
            if !now.isOver { return beat(.roll, time) }
        } else if now.isOver {
            under = 0
        }
        guard !now.isOver else {
            (from, held) = (nil, 0)
            return nil
        }
        return glide(now) ?? hold(dt, now)
    }

    private mutating func glide(_ now: Moment) -> Best? {
        if now.isPulling {
            from = nil
            return nil
        }
        guard let start = from else {
            // The way begins where the last blade leaves the water.
            if now.strokes >= pulled + Self.strokes { (from, pulled) = (now.place, now.strokes) }
            return nil
        }
        guard now.speed < 0.3 else { return nil }
        from = nil
        return beat(.glide, simd_distance(start, now.place))
    }

    private mutating func hold(_ dt: Float, _ now: Moment) -> Best? {
        let isOn =
            abs(angleDelta(now.heading - course)) < Self.stray && now.speed > 0.9
            && abs(now.sideWind) > Self.sideWind
        guard !isOn else {
            held += dt
            return nil
        }
        defer { (course, held) = (now.heading, 0) }
        return beat(.line, held)
    }

    private mutating func beat(_ kind: Kind, _ value: Float) -> Best? {
        let least = Self.least[kind.rawValue] ?? 0
        let isLess = kind == .roll
        let before = bests[kind.rawValue] ?? least
        guard isLess ? value < before : value > before else { return nil }
        bests[kind.rawValue] = value
        return Best(kind: kind, value: value)
    }
}
