import EngineCore
import Foundation
import simd

/// Chooses when things happen: a small one every minute, one to tell of every few minutes, and quiet after each.
/// It never decides whether something could be. Season, hour and place do that.
struct EventDirector {
    struct Entry {
        let event: StagedEvent
        /// Seconds since the start of the trip.
        let time: Float
        let place: V3
    }

    /// Seconds between two events of a rank.
    private static let small: ClosedRange<Float> = 20...55
    private static let middle: ClosedRange<Float> = 170...280
    /// Seconds before the first one to tell of.
    private static let settling: Float = 75
    /// Seconds in which nothing else happens after a middle and after a large one.
    private static let quiet: (middle: Float, large: Float) = (40, 90)
    /// Seconds until another try when nothing could be staged.
    private static let again: Float = 6
    /// Seconds a resting view leans towards an event, and the far sound stays low for a large one.
    private static let attention: Float = 7
    private static let hushed: Float = 45

    private let events: [StagedEvent]
    private(set) var log: [Entry] = []
    private var time: Float = 0
    private var seed: Seed
    private var untilSmall: Float
    private var untilMiddle: Float
    private var untilOpen: Float = 0
    /// Events that found no place, and when they may try again.
    private var tried: [StagedEvent.Kind: Float] = [:]

    init(_ events: [StagedEvent] = [], seed: UInt32 = 7) {
        self.events = events
        self.seed = Seed(value: seed)
        untilSmall = Self.small.lowerBound
        untilMiddle = Self.settling
    }

    /// 1 while a large one plays. The far sounds make room for it.
    var hush: Float {
        guard let last = log.last, last.event.rank == .large, time - last.time < Self.hushed else { return 0 }
        return 1
    }

    /// Where a resting eye is drawn to.
    var lure: V3? {
        guard let last = log.last, last.event.rank != .small, time - last.time < Self.attention else { return nil }
        return last.place
    }

    /// Goes on with the clock, and names what should happen now. Whoever stages it calls `took` or `missed`.
    mutating func next(_ dt: Float, _ now: Circumstances) -> StagedEvent? {
        time += dt
        untilOpen -= dt
        untilSmall -= dt
        untilMiddle -= dt
        guard untilOpen <= 0 else { return nil }
        if let large = choose(.large, now) { return large }
        if untilMiddle <= 0 {
            if let middle = choose(.middle, now) { return middle }
            untilMiddle = Self.again
        }
        if untilSmall <= 0 {
            if let small = choose(.small, now) { return small }
            untilSmall = Self.again
        }
        return nil
    }

    private mutating func choose(_ rank: StagedEvent.Rank, _ now: Circumstances) -> StagedEvent? {
        let fitting = events.filter { event in
            guard event.rank == rank, event.fits(now), time >= tried[event.id] ?? 0 else { return false }
            let last = log.last { $0.event.id == event.id }
            return last.map { time - $0.time > event.pause } ?? true
        }
        var roll = seed.next() * fitting.reduce(0) { $0 + $1.share }
        return fitting.first {
            roll -= $0.share
            return roll <= 0
        } ?? fitting.last
    }

    mutating func took(_ event: StagedEvent, at place: V3) {
        log.append(Entry(event: event, time: time, place: place))
        untilSmall = max(untilSmall, seed.between(Self.small.lowerBound, Self.small.upperBound))
        switch event.rank {
        case .small: break
        case .middle:
            untilMiddle = seed.between(Self.middle.lowerBound, Self.middle.upperBound)
            untilOpen = Self.quiet.middle
        case .large:
            untilMiddle = max(untilMiddle, Self.quiet.large)
            untilOpen = Self.quiet.large
        }
    }

    mutating func missed(_ event: StagedEvent) { tried[event.id] = time + Self.again * 3 }
}
