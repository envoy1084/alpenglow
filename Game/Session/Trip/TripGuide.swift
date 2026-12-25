import EngineCore
import Foundation
import simd

/// Leads through the guided day: watches what the player does, waits, helps and never scolds. It only ever offers.
/// Nothing in here moves the boat or keeps the player from going elsewhere.
struct TripGuide {
    enum Event: Equatable {
        case began(Int)
        /// The boat came by the lantern of a chapter.
        case reached(Int)
        /// The player did what a chapter asks for.
        case met(Int)
        /// The player went another way and is out there alone.
        case strayed
        /// The morning is over. The next chapter waits somewhere else, in another light.
        case cut
        /// She has begun to tell something.
        case told(String)
        /// The guide goes home, and the lake belongs to the player.
        case finished
    }

    private enum Stage { case running, done, cutting, free }

    /// Metres the guide's boat stays ahead.
    static let ahead: Float = 17
    /// From the doors of the boathouse round to the middle of the open lake, in radians.
    private static let openWater: Float = 1.2
    /// Metres a second of somebody who paddles on without a break.
    private static let brisk: Float = 1.6
    /// How far beside the way still counts as on it.
    private static let reach: Float = 80

    let trip: Trip
    /// The chapter that is going on, or the last one that was.
    private(set) var chapter: Int
    private(set) var voice = TripVoice()
    private(set) var sky: TripSky
    /// Where the guide's boat should be.
    private(set) var post: SIMD2<Float>
    private(set) var facts = TripFacts()
    private var stage = Stage.running
    private var watch: GoalWatch
    private var begun = TripFacts()
    private var time: Float = 0
    private var asked: Set<Int> = []
    private var ending: Float = 0
    private(set) var way: TripWay
    /// The chapter this part began with.
    let first: Int
    /// Metres along the way at which each chapter lies, from the first of this part.
    private(set) var marks: [Int: Float] = [:]
    private(set) var along: Float = 0
    /// Seconds since the boat came by the lantern of a chapter.
    private(set) var passed: [Int: Float] = [:]
    private var off: Float = 0
    private var needsBegin = true
    private var care = TripCare()
    private var teller: TripTeller
    private var heard: Set<String> = []
    /// The player has been out with her before.
    private var isAgain = false
    /// Metres along the way of the last bend that was called.
    private var bend: Float = -1000

    /// `told` is what she has told earlier this day.
    init(
        _ trip: Trip, from chapter: Int, at place: SIMD2<Float>? = nil, kind: Weather.Kind? = nil,
        told: Set<String> = []
    ) {
        teller = TripTeller(told: told)
        self.trip = trip
        let chapter = min(max(0, chapter), trip.chapters.count - 1)
        self.chapter = chapter
        first = chapter
        let first = trip.chapters[chapter]
        watch = GoalWatch(first.goal)
        sky = TripSky(first.sky, kind: kind)
        let start = place ?? first.at
        post = start
        var points = [start]
        var length: Float = 0
        let last = trip.end(of: chapter)
        for index in chapter...last {
            let spot = trip.chapters[index].at
            // Who goes on from beyond the first place is not sent back to it.
            if index == chapter, !Self.isAhead(spot, of: start, next: trip.chapters[min(last, index + 1)].at) {
                marks[index] = 0
                continue
            }
            length += simd_distance(points[points.count - 1], spot)
            marks[index] = length
            points.append(spot)
        }
        way = TripWay(points)
        post = berth(0)
    }

    /// Where the guide's boat belongs when the player is so far along. Past the last chapter it lies beyond, and not
    /// where the player comes to rest.
    private func berth(_ along: Float) -> SIMD2<Float> {
        let beyond = max(0, along + Self.ahead - way.total)
        let course = trip.chapters[trip.end(of: chapter)].start.heading
        return way.point(along + Self.ahead) + SIMD2(sin(course), -cos(course)) * beyond
    }

    private static func isAhead(_ spot: SIMD2<Float>, of place: SIMD2<Float>, next: SIMD2<Float>) -> Bool {
        simd_distance(place, spot) > 30 && (next == spot || dot(spot - place, next - place) > 0)
    }

    // MARK: What others want to know

    var isFree: Bool { stage == .free }
    /// The player should turn to where she waits.
    var isCalling: Bool { stage == .running && watch.turnsAway }
    var isAway: Bool { care.isAway }
    /// The chapter still waits for something.
    var isLearning: Bool { stage == .running }
    var line: String? { voice.line }
    var isTalking: Bool { voice.line != nil }
    var told: Set<String> { teller.told }
    /// Share of the whole day that lies behind, 0 to 1.
    var progress: Float { isFree ? 1 : (Float(leg.index) + leg.share) / Float(trip.chapters.count) }
    /// The chapter whose lantern comes next. Nil at the end of a part.
    var goal: Int? {
        isFree || trip.isLesson ? nil : marks.keys.filter { $0 > first && passed[$0] == nil }.min()
    }
    var next: Trip.Chapter? { goal.map { trip.chapters[$0] } }
    /// The keys to show. The words come first, and only who takes long sees the keys.
    var prompt: Trip.Prompt? {
        guard stage == .running, !isAway, !voice.waits(for: .start), trip.isLesson || time > care.promptAfter
        else { return nil }
        return trip.chapters[chapter].prompt
    }
    /// No music, no hints and no numbers now.
    var isHushed: Bool { stage != .free && trip.chapters[chapter].hush }
    /// The piece of music that belongs to this part of the way.
    var music: String? { isFree ? nil : trip.chapters[chapter].music }
    /// Not even music. A hushed chapter with a piece of its own plays it.
    var isSilent: Bool { isHushed && music == nil }

    /// Compass bearing along the way. Nil while the player should look elsewhere, or may.
    var course: Float? {
        guard !isFree, !isAway, stage != .running || !watch.leavesCourse, along < way.total - 15 else {
            return nil
        }
        return facts.bearing(to: way.point(along + 40))
    }

    /// The steamer comes by a little beyond her chapter, some seconds after it has begun. Nil when she has no part.
    var steamer: (place: SIMD2<Float>, seconds: Float)? {
        guard !isFree, let index = trip.chapters.firstIndex(where: \.meetsSteamer), let mark = marks[index],
            chapter == index || chapter == index - 1
        else { return nil }
        let wait: Float = 20
        let seconds =
            chapter == index ? wait - time : max(0, mark - along - trip.chapters[index].radius) / 1.35 + wait
        return seconds > 0 ? (way.point(mark + 12), seconds) : nil
    }

    /// The help with the course. Who steers without any keeps it that way.
    func steering(_ chosen: Settings.Steering) -> Settings.Steering {
        guard !isFree, chosen != .off else { return chosen }
        // In the chapter about the wind one should feel the pull.
        return hasSkegLesson && stage == .running ? .light : .firm
    }

    /// Who has gone over twice sits steadier for the rest of the day, unless they want no help.
    func balance(_ chosen: Float) -> Float { isFree || chosen == 0 || care.falls < 2 ? chosen : 1 }

    /// The skeg stays up until the player has heard of it.
    var dropsSkeg: Bool {
        isFree || chapter > (trip.chapters.firstIndex { $0.prompt == .skeg } ?? -1)
    }
    private var hasSkegLesson: Bool { trip.chapters[chapter].prompt == .skeg }

    /// The place last passed, and the share of the way from there to the next one.
    private var leg: (index: Int, share: Float) {
        let last = trip.end(of: chapter)
        let index = marks.filter { $0.value <= along + 0.1 }.keys.max() ?? marks.keys.min() ?? chapter
        guard index < last, let from = marks[index], let to = marks[index + 1], to > from else {
            return (index, 0)
        }
        return (index, min(1, max(0, (along - from) / (to - from))))
    }

    // MARK: Every frame

    /// `patience` stretches the time to read. `heard` are the tales of all days, and `isAgain` tells that the two have
    /// met before.
    mutating func update(
        _ dt: Float, _ facts: TripFacts, patience: Float = 1, heard: Set<String> = [], isAgain: Bool = false
    ) -> [Event] {
        (self.heard, self.isAgain) = (heard, isAgain)
        self.facts = facts
        var events: [Event] = []
        if needsBegin {
            needsBegin = false
            begin(chapter)
            events.append(.began(chapter))
        }
        let (now, off) = way.locate(facts.place)
        self.off = off
        if off < Self.reach { along = max(along, now) }
        for (index, mark) in marks where index > first && !trip.isLesson {
            if let since = passed[index] {
                passed[index] = since + dt
            } else if along > mark - 1 || simd_distance(facts.place, trip.chapters[index].at) < 12 {
                passed[index] = 0
                events.append(.reached(index))
            }
        }
        if isCalling, isComing { voice.wait(0.3) }
        if stage == .running || stage == .done { follow(dt, &events) }
        let wasAway = isAway
        if stage != .free,
            let bark = care.update(dt, facts, course: course, off: off, isBusy: isWaiting || isEnding)
        {
            if let line = word(for: bark), bark.isRescue || voice.isIdle {
                voice.say(TripVoice.Speech(line, bark.isRescue ? .rescue : .chat))
                care.said(bark)
            }
        }
        if isAway, !wasAway { events.append(.strayed) }
        if stage == .free { care.isAway = false }
        place(dt)
        if stage != .free { light(dt) }
        callBend()
        if let tale = tell(dt) { events.append(.told(tale.id)) }
        voice.update(dt, patience: patience, words: words)
        return events
    }

    /// She is still on her way to where she waits. A word about her place would come too early.
    private var isComing: Bool {
        guard let lead = facts.lead, time < 14, voice.waits(for: .start) else { return false }
        return simd_distance(lead, post) > 9 || abs(angleDelta(facts.bearing(to: lead) - facts.heading)) < 0.3
    }

    /// Left and right as the player sees them at this moment. Said when she is there, and never where she only means to go.
    private var words: [String: String] {
        let isRight = angleDelta(facts.bearing(to: facts.lead ?? post) - facts.heading) > 0
        return [
            "side": isRight ? "right" : "left", "far": isRight ? "left" : "right",
            "turn": turnAhead > 0 ? "right" : "left",
        ]
    }

    /// How far the way swings round between here and a little beyond the guide's boat, in radians, to the right.
    private var turnAhead: Float {
        func course(_ from: Float, _ to: Float) -> Float {
            let step = way.point(min(way.total, to)) - way.point(min(way.total - 1, from))
            return atan2(step.x, -step.y)
        }
        return angleDelta(course(along + 40, along + 60) - course(along, along + 15))
    }

    /// Where the way bends, she says so before she turns.
    private mutating func callBend() {
        guard course != nil, stage != .free, voice.isIdle, along > bend + 90, along < way.total - 70,
            abs(turnAhead) > 24 * .pi / 180, let line = word(for: .bend)
        else { return }
        bend = along
        care.said(.bend)
        voice.say(TripVoice.Speech(line, .chat))
    }

    /// She has more than one way to say it, and does not begin every day with the same.
    private func word(for bark: TripCare.Bark) -> Trip.Bark? {
        guard let ways = trip.barks[bark.name], !ways.isEmpty else { return nil }
        return ways[(care.times(bark) + heard.count) % ways.count]
    }

    /// The waves of the steamer are here or soon will be.
    private var isRocking: Bool { facts.wake.map { $0 < 60 && $0 > -45 } ?? false }

    /// While both just paddle along there is time for more than the lake. Nobody who stops to listen to the water is
    /// talked at.
    private mutating func tell(_ dt: Float) -> Trip.Tale? {
        let now = trip.chapters[chapter]
        let isOpen = stage == .done && !isEnding || stage == .running && watch.isOnTheWay
        guard isOpen, !now.hush, !isAway, voice.isIdle, facts.idleStrokes < 4, !isRocking else {
            return nil
        }
        // What happens at the next place cuts her short, so a tale has to end before it.
        let next: Float?
        if stage == .running {
            next = marks[chapter].map { $0 - along - 15 }
        } else {
            next = marks[chapter + 1].map { mark in
                let start = trip.chapters[chapter + 1]
                return mark - (start.from ?? start.radius) - along
            }
        }
        let tale = teller.update(
            dt, trip, facts, in: now, silence: voice.silence,
            left: next.map { $0 / max(Self.brisk, facts.speed) } ?? .infinity, heard: heard)
        for line in tale?.lines ?? [] { voice.say(TripVoice.Speech(line)) }
        return tale
    }

    private mutating func light(_ dt: Float) {
        let last = trip.end(of: chapter)
        // The last chapter has a clock of its own.
        let (index, share) = chapter == last ? (last, 0) : leg
        sky.update(
            dt, from: trip.chapters[index].sky, to: index < last ? trip.chapters[index + 1].sky : nil,
            share: share, left: marks[index + 1].map { $0 - along } ?? 0,
            time: time, calm: care.calm)
    }

    /// The player only has to let time go by, or is on the way in their own time.
    private var isWaiting: Bool { stage == .running && (watch.isRest || watch.turnsAway) }

    private var isEnding: Bool { stage == .done && trip.chapters[chapter].then != nil }

    private mutating func begin(_ index: Int) {
        voice.forget()
        chapter = index
        stage = .running
        (begun, time, asked) = (facts, 0, [])
        watch = GoalWatch(trip.chapters[index].goal)
        care.newLesson()
        for line in trip.chapters[index].lines where line.on == .start { say(line) }
        if trip.isLesson, index != first { goOnAhead() }
        if watch.turnsAway {
            // The guide's boat waits to one side, so that there is something to turn to.
            // She stays on the side she is on, so that nobody sees her cross while she says where she is.
            let now = facts.lead.map { angleDelta(facts.bearing(to: $0) - facts.heading) } ?? 0
            let turn = abs(now) > 0.06 ? now : angleDelta(facts.bearing(to: way.point(along + 60)) - facts.heading)
            let bearing = facts.heading + (turn < 0 ? -1 : 1) * 34 * .pi / 180
            post = facts.place + SIMD2(sin(bearing), -cos(bearing)) * 26
        }
    }

    /// The way of a lesson leads from the bow over deep water, so that the player always has her in sight.
    private mutating func goOnAhead() {
        let open = trip.chapters[0].start.heading + Self.openWater
        let course = open + min(1.2, max(-1.2, angleDelta(facts.heading - open)))
        way = TripWay([facts.place, facts.place + SIMD2(sin(course), -cos(course)) * 400])
        along = 0
    }

    private mutating func say(_ line: Trip.Line) {
        guard line.isAdvanced ?? facts.isAdvanced == facts.isAdvanced, line.isAgain ?? isAgain == isAgain
        else { return }
        voice.say(TripVoice.Speech(line, trip.chapters[chapter].prompt == nil ? .story : .teaching))
    }

    private mutating func follow(_ dt: Float, _ events: inout [Event]) {
        let now = trip.chapters[chapter]
        if !isAway { time += dt }
        for (index, line) in now.lines.enumerated() where !asked.contains(index) && isDue(line.on, of: now) {
            // Two of a kind come one after the other.
            asked.insert(index)
            say(line)
            break
        }
        if stage == .running {
            watch.update(dt, facts, since: begun, time: time, past: past, lead: facts.lead ?? post)
            if watch.isMet {
                complete(now, isMet: true)
                events.append(.met(chapter))
            } else if hasLapsed {
                complete(now, isMet: false)
            }
        } else if let then = now.then, voice.isResting {
            ending += dt
            if ending > 1.5 {
                stage = then == .cut ? .cutting : .free
                events.append(then == .cut ? .cut : .finished)
            }
            return
        }
        if trip.isLesson {
            guard stage == .done, voice.isResting, chapter + 1 < trip.chapters.count else { return }
            // Where the boat cannot go over there is nothing to roll.
            let isDry = facts.staysUpright && trip.chapters[chapter + 1].prompt == .roll
            begin(chapter + (isDry ? 2 : 1))
            return events.append(.began(chapter))
        }
        guard let to = marks[chapter + 1] else { return }
        let next = trip.chapters[chapter + 1]
        let isAtIt = along > to - next.radius && off < Self.reach
        let isNear = along > to - (next.from ?? next.radius) && off < Self.reach
        let isNext = isAtIt || stage == .done && isNear && voice.isIdle
        if isNext {
            begin(chapter + 1)
            events.append(.began(chapter))
        }
    }

    private func isDue(_ cue: Trip.Cue, of now: Trip.Chapter) -> Bool {
        switch cue {
        case .start, .done, .known: false
        case .facing: stage == .running && watch.isFacing && !voice.waits(for: .start)
        case .strokes(let count):
            stage == .running && facts.strokes - begun.strokes >= count && !voice.waits(for: .start)
        case .near(let metres): simd_distance(facts.place, now.at) < metres
        case .wake(let metres): facts.wake.map { $0 < metres && $0 > -20 } ?? false
        case .slow(let seconds):
            stage == .running && time > seconds && voice.isIdle && !facts.isOver && !facts.isSwimming
        case .quiet(let seconds): voice.silence > seconds && voice.isIdle && !isAway && facts.idleStrokes < 4
        }
    }

    private mutating func complete(_ now: Trip.Chapter, isMet: Bool) {
        let isLesson = now.prompt != nil
        // Someone who did it before a word was over has done it before.
        let known = now.lines.filter { $0.on == .known }
        let isKnown = isMet && time < (now.lines.first?.seconds ?? 0) + 1
        stage = .done
        ending = 0
        if isLesson { voice.forget() }
        // Who did not do it hears no praise. The last words of the day come either way.
        let after = isKnown && !known.isEmpty ? known : now.lines.filter { $0.on == .done }
        if isMet || now.then == .free { after.forEach { say($0) } }
    }

    /// Metres past the place of this chapter.
    private var past: Float {
        let now = trip.chapters[chapter].at
        let isLast = chapter == trip.end(of: chapter)
        let leg =
            isLast && chapter > 0 && trip.chapters[chapter - 1].then == nil
            ? now - trip.chapters[chapter - 1].at : isLast ? .zero : trip.chapters[chapter + 1].at - now
        guard length(leg) > 1 else { return 0 }
        return dot(facts.place - now, normalize(leg))
    }

    /// Nobody has to pass. A lesson that does not work out ends without a word.
    private var hasLapsed: Bool { !trip.isLesson && !watch.isPatient && time > 100 }

    /// The guide's boat keeps ahead on the way.
    private mutating func place(_ dt: Float) {
        guard !isFree, !isAway else { return }
        if stage == .running, watch.turnsAway {
            let away = post - facts.place
            let gap = length(away)
            if !watch.wantsClose, gap < 14, gap > 0.1 { post = facts.place + away / gap * 14 }
            return
        }
        post += (berth(along) - post) * (1 - exp(-dt / 2))
    }
}
