import EngineCore
import Foundation
import simd

/// What the guide knows about the player at one moment.
struct TripFacts {
    var place = SIMD2<Float>.zero
    /// Compass bearing of the bow in radians.
    var heading: Float = 0
    var speed: Float = 0
    /// Degrees the head is turned from the bow, and degrees it looks below the horizon.
    var looked: Float = 0
    var lookedDown: Float = 0
    /// Strokes since the trip began, and seconds since the last one ended.
    var strokes = 0
    var idleStrokes: Float = 0
    /// Seconds since the player did anything at all.
    var idle: Float = 0
    var skegDown = false
    /// Metres to dry land, and never more than `farthestBank`.
    var bank: Float = Self.farthestBank
    var wind: Float = 0
    /// Metres until the waves of the steamer arrive. Below zero they are here.
    var wake: Float?
    var wakesPassed = 0
    var isOver = false
    var isSwimming = false
    var isAground = false
    var isTired = false
    /// Times the paddler came back up.
    var rolls = 0
    var isBracing = false
    var isLeaning = false
    /// The boat never goes over.
    var staysUpright = false
    /// The player calls every stroke.
    var isAdvanced = false
    /// Where the guide's boat is, and not only where it should be.
    var lead: SIMD2<Float>?

    static let farthestBank: Float = 40

    func bearing(to spot: SIMD2<Float>) -> Float {
        let way = spot - place
        return atan2(way.x, -way.y)
    }
}

/// Reads the facts off the scene, and counts what takes time.
struct TripWatcher {
    private(set) var facts = TripFacts()
    private var wet = [false, false]
    private var wasInWake = false
    private var untilBank: Float = 0

    /// `isActive` tells that a key, a stick or the mouse was used.
    mutating func update(_ dt: Float, _ scene: Scene, isActive: Bool) -> TripFacts {
        let kayak = scene.kayak
        facts.place = SIMD2(kayak.position.x, kayak.position.z)
        facts.heading = atan2(kayak.forward.x, -kayak.forward.z)
        facts.speed = kayak.speed
        let gaze = scene.eye.forward
        facts.looked = abs(angleDelta(atan2(gaze.x, -gaze.z) - facts.heading)) * 180 / .pi
        facts.lookedDown = -asin(min(1, max(-1, gaze.y))) * 180 / .pi
        count(dt, kayak)
        facts.idle = isActive ? 0 : facts.idle + dt
        let controls = scene.controls
        facts.skegDown = controls.skeg > 0.5
        facts.isBracing = controls.brace || controls.order?.choice.stroke.isBrace == true
        facts.isLeaning = abs(controls.edge) > 0.4
        facts.staysUpright = kayak.staysUpright
        facts.isAdvanced = controls.direct
        facts.lead = scene.lead?.spot
        facts.wind = scene.weather.windSpeed
        untilBank -= dt
        if untilBank <= 0 {
            untilBank = 0.5
            facts.bank = Self.bank(from: facts.place, scene.lake)
        }
        follow(scene.steamer.wash)
        let isOver = kayak.capsized && kayak.crew == .aboard
        if facts.isOver, !isOver, kayak.crew == .aboard { facts.rolls += 1 }
        facts.isOver = isOver
        facts.isSwimming = kayak.crew != .aboard
        facts.isAground = kayak.aground && abs(kayak.speed) < 0.15
        facts.isTired = kayak.paddler.endurance.reserve < 0.25
        return facts
    }

    /// A stroke counts when a blade goes in with force behind it. A blade that only rests does not.
    private mutating func count(_ dt: Float, _ kayak: Kayak) {
        facts.idleStrokes += dt
        for side in 0..<2 {
            let isWet = kayak.bladeDepth[side] > 0.05
            if isWet, !wet[side], kayak.paddler.pulled != nil { facts.strokes += 1 }
            if isWet, kayak.paddler.pulled != nil { facts.idleStrokes = 0 }
            wet[side] = isWet
        }
    }

    private mutating func follow(_ wash: Wash) {
        facts.wake = wash.gap(facts.place)
        let isIn = facts.wake.map { $0 < -6 } ?? false
        if wasInWake, !isIn || (facts.wake ?? 0) < -45 {
            facts.wakesPassed += 1
            wasInWake = false
        } else if isIn, (facts.wake ?? 0) > -45 {
            wasInWake = true
        }
    }

    static func bank(from place: SIMD2<Float>, _ lake: LakeSurvey) -> Float {
        for reach in stride(from: Float(2), to: TripFacts.farthestBank, by: 2) {
            for turn in 0..<24 {
                let angle = Float(turn) / 24 * 2 * .pi
                let spot = place + SIMD2(cos(angle), sin(angle)) * reach
                if lake.height(spot.x, spot.y) > 0 { return reach }
            }
        }
        return TripFacts.farthestBank
    }
}

extension Paddler.Stroke {
    fileprivate var isBrace: Bool {
        switch self {
        case .lowBrace, .highBrace, .lowBraceTurn, .scullingBrace: true
        default: false
        }
    }
}
