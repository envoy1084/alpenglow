import EngineCore
import Foundation

extension Trip {
    /// Something Lena tells while both of you just paddle, or says about an animal that shows up.
    struct Tale: Decodable {
        struct Line: Decodable {
            let text: String
            let seconds: Float
            /// Seconds of quiet after it.
            var gap: Float?
        }

        let id: String
        /// The chapters it belongs to. Nil for anywhere on the way.
        var chapters: [String]?
        /// The animal it is about.
        var sees: AnimalKind?
        /// First and last day of the year on which it is true.
        var days: [Float]?
        /// The tale it goes on from.
        var after: String?
        let lines: [Line]

        var seconds: Float { lines.reduce(0) { $0 + $1.seconds + ($1.gap ?? TripTeller.gap) } }
    }
}

/// Knows what has been told, and what fits here and now. On another day it begins with what is new.
struct TripTeller {
    /// Seconds of quiet between two lines of one tale.
    static let gap: Float = 0.7
    /// Seconds nobody has said a word before a tale begins, before one from an earlier day, and before a word about an
    /// animal.
    private static let (quiet, silent, glance): (Float, Float, Float) = (20, 60, 3)
    /// Seconds an animal has to be in sight. A glimpse is over before the words are.
    private static let look: Float = 1
    /// Seconds between two animals she points out.
    private static let rest: Float = 45

    private(set) var told: Set<String>
    private var seen: (kind: AnimalKind?, seconds: Float) = (nil, 0)
    private var sincePointing: Float = 1000

    init(told: Set<String> = []) { self.told = told }

    /// `left` is the time until the next chapter, and `heard` are the tales of earlier days.
    mutating func update(
        _ dt: Float, _ trip: Trip, _ facts: TripFacts, in chapter: Trip.Chapter, silence: Float, left: Float,
        heard: Set<String>
    ) -> Trip.Tale? {
        seen = facts.animal == seen.kind ? (seen.kind, seen.seconds + dt) : (facts.animal, 0)
        sincePointing += dt
        let known = told.union(heard)
        let open = trip.tales.filter { tale in
            guard !told.contains(tale.id), tale.chapters?.contains(chapter.id) ?? true, tale.seconds < left,
                tale.after.map(known.contains) ?? true,
                tale.days.map({ $0[0]...$0[1] ~= facts.dayOfYear }) ?? true
            else { return false }
            guard let kind = tale.sees else {
                return silence > (heard.contains(tale.id) ? Self.silent : Self.quiet)
            }
            return kind == seen.kind && seen.seconds > Self.look && silence > Self.glance
                && sincePointing > Self.rest
        }
        // An animal does not wait, so it goes first.
        let animals = open.filter { $0.sees != nil }
        let choice = animals.isEmpty ? open : animals
        guard let tale = choice.first(where: { !heard.contains($0.id) }) ?? choice.first else { return nil }
        told.insert(tale.id)
        if tale.sees != nil { sincePointing = 0 }
        return tale
    }
}
