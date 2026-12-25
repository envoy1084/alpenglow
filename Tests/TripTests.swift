import EngineCore
import Foundation
import simd

/// The guided day, paddled by players of different kinds.
extension Trials {
    @MainActor static func trip() throws {
        let resources = URL(fileURLWithPath: "App/Resources")
        let trip = try Trip.load(resources)
        let lesson = try Trip.load(resources, "Lesson")
        let written = [trip, lesson].flatMap {
            $0.chapters.flatMap(\.lines).map(\.text) + $0.barks.values.joined().map(\.text)
                + $0.tales.flatMap(\.lines).map(\.text)
        }
        let silent = written.flatMap { line in
            [("left", "right"), ("right", "left")].map { side, far in
                line.replacingOccurrences(of: "{far}", with: far)
                    .replacingOccurrences(of: "\\{(side|turn)\\}", with: side, options: .regularExpression)
            }
        }
        .filter {
            !FileManager.default.fileExists(atPath: "Assets/Sound/Voice/\(LeadVoice.name($0)).wav")
        }
        check("lines nobody has spoken \(silent.first ?? "")", Float(silent.count), 0...0, "")
        let lines = written.map {
            $0.replacingOccurrences(of: "\\{(far|side|turn)\\}", with: "right", options: .regularExpression).split(
                separator: "\n")
        }
        let autumn = trip.on(.october)
        let offs = zip(trip.chapters, autumn.chapters).map { written, moved in
            let (a, b) = (written.sky.weather.sun.y, moved.sky.weather.sun.y)
            // In October the sun climbs less, so only the light near the horizon has to be the same.
            return a < 0.25 ? abs(a - b) : max(0, 0.1 - b)
        }
        check("how far October moves the sun of a dawn or dusk chapter", offs.max() ?? 9, 0...0.09, "")
        check("lines in the longest thing said", Float(lines.map(\.count).max() ?? 0), 1...2, "")
        check("letters in its longest line", Float(lines.joined().map(\.count).max() ?? 0), 20...40, "")

        for kind in try weathers() {
            var willing = try Walker(trip, kind)
            willing.paddle(26 * 60) { $0.follow() }
            let name = kind.map { "\($0)" } ?? "its own weather"
            check("the day in \(name) takes", willing.time / 60, 13...24, "minutes")
            check("chapters it began", Float(willing.began.count), 12...12, "")
            check("Lena came no nearer than", willing.nearest, 4.5...40, "m")
            check("and was never farther than", willing.farthest, 20...60, "m")
            check("times she named a side or a bend", Float(willing.named), 2...9, "")
            check("times it was the wrong one", Float(willing.wrong), 0...0, "")
            check("the steamer came by as near as", willing.steamer, 60...160, "m")
            check("the least depth under it", willing.shallowest, 1.5...300, "m")
            check("things she told", Float(willing.told.count), 7...18, "")
            check("tales that were cut short", Float(willing.cut), 0...0, "")

            var again = try Walker(trip, kind)
            again.heard = Set(willing.told)
            again.paddle(26 * 60) { $0.follow() }
            let fresh = again.told.filter { !again.heard.contains($0) }
            check("of them new on the second day", Float(fresh.count), 5...18, "")
        }

        var pupil = try Walker(lesson, nil)
        pupil.paddle(12 * 60) { $0.follow() }
        check("the lesson takes", pupil.time / 60, 2.5...8, "minutes")
        check(
            "things it teaches", Float(pupil.began.count),
            Float(lesson.chapters.count)...Float(lesson.chapters.count), "")
        check("times she named the wrong side in it", Float(pupil.wrong), 0...0, "")
        check("the least depth under it", pupil.shallowest, 1.5...300, "m")

        var idle = try Walker(trip, nil)
        idle.paddle(180) { _ in }
        check("lines for who does nothing for three minutes", Float(idle.guide.voice.spoken), 5...8, "")
        let before = idle.guide.voice.spoken
        idle.paddle(120) { _ in }
        check("lines after that", Float(idle.guide.voice.spoken - before), 0...0, "")

        var stray = try Walker(trip, nil)
        stray.paddle(40) { $0.follow() }
        stray.paddle(150) { $0.head(for: SIMD2(0, -1400)) }
        check("who paddles away is left in peace", stray.guide.isAway ? 1 : 0, 1...1, "")
        stray.paddle(400) { $0.head(for: SIMD2(-560, 250)) }
        check("and picks the day up again by coming back", stray.guide.isAway ? 1 : 0, 0...0, "")

        let lake = stray.scene.lake
        let ends = (SIMD2<Float>(-840, 380), SIMD2<Float>(3394, -2023))
        let way = TripWay(WaterWay(lake, from: [-1200, -2600], to: [3800, 900]).points(from: ends.0, to: ends.1))
        let depths = stride(from: Float(0), to: way.total, by: 5).map { metres -> Float in
            let place = way.point(metres)
            return -lake.height(place.x, place.y)
        }
        check("the least depth on a way round the headlands", depths.min() ?? 0, 0.5...300, "m")
        check("how far from the landing it ends", simd_distance(way.point(way.total), ends.1), 0...80, "m")
        check("how much longer it is than a bird's", way.total / simd_distance(ends.0, ends.1), 1...1.25, "times")
    }

    /// The day's own weather. TRIP_WEATHERS=all tries it in every other as well, which takes minutes.
    private static func weathers() throws -> [Weather.Kind?] {
        ProcessInfo.processInfo.environment["TRIP_WEATHERS"] == nil ? [nil] : [nil] + Weather.Kind.allCases
    }
}

/// A player with a plan, at the keys of the simple controls.
struct Walker {
    let scene: Scene
    let kind: Weather.Kind?
    var guide: TripGuide
    var began: [Int] = []
    /// What she told, in its order, and what the player knew before.
    var told: [String] = []
    var heard: Set<String> = []
    /// Tales of which the last line never came.
    var cut = 0
    private var telling: String?
    var time: Float = 0
    var shallowest: Float = 300
    var nearest: Float = 100
    var farthest: Float = 0
    /// How near the steamer came in her chapter.
    var steamer: Float = 9999
    /// How often she said left or right, and how often that was not so.
    var named = 0
    var wrong = 0
    private var bends: [(isRight: Bool, heading: Float, due: Float)] = []
    private var line: String?
    private var watcher = TripWatcher()
    private var strokes = StrokeInput()
    private var keeper = HeadingKeeper()
    private var wish = Wish()
    private var gaze: V3?
    private var isTurning = false

    init(_ trip: Trip, _ kind: Weather.Kind?) throws {
        scene = try Trials.calm()
        self.kind = kind
        guide = TripGuide(trip, from: 0, kind: kind)
        begin(trip.chapters[0])
    }

    /// Holds what she says against where her boat lies, and a bend she calls against where the way has led later.
    private mutating func listen(_ facts: TripFacts) {
        if let now = bends.first, time > now.due {
            bends.removeFirst()
            if (angleDelta(facts.heading - now.heading) > 0) != now.isRight {
                wrong += 1; print(now, facts.heading, facts.place)
            }
        }
        guard guide.line != line else { return }
        line = guide.line
        if line == telling { telling = nil }
        guard let line, let side = ["left", "right"].first(where: line.contains) else { return }
        if line.contains("We’re going") {
            named += 1
            bends.append((side == "right", facts.heading, time + 45))
        } else if line.contains("on your \(side).") || line.contains("On your \(side)."), let lead = scene.lead {
            named += 1
            let isRight = angleDelta(facts.bearing(to: lead.spot) - facts.heading) > 0
            if isRight != (side == "right") { wrong += 1 }
        }
    }

    private func begin(_ chapter: Trip.Chapter) {
        scene.weather = guide.sky.weather
        scene.begin(at: chapter.start)
        scene.days.pace = 0
        scene.steamer.rest(at: .iseltwald)
        if let date = guide.steamer { scene.steamer.comeBy(date.place, in: date.seconds) }
        let way = guide.post - guide.way.point(0)
        scene.meet(at: guide.post, heading: atan2(way.x, -way.y) + 0.9)
    }

    /// `play` sets what the hands do, sixty times a second.
    mutating func paddle(_ seconds: Float, _ play: (inout Walker) -> Void) {
        let dt: Float = 1.0 / 60
        for _ in 0..<Int(seconds * 60) where !guide.isFree {
            (wish, gaze) = (Wish(), nil)
            play(&self)
            var controls = strokes.update(dt, wish, kayak: scene.kayak, assist: .natural)
            controls.assist = 0.85
            let steering = guide.steering(.steady)
            if let wind = steering.skegWind, scene.weather.windSpeed > wind, guide.dropsSkeg { controls.skeg = 1 }
            keeper.update(dt, scene.kayak, level: steering.level, sweeps: true, way: guide.course, &controls)
            scene.controls = controls
            scene.fixedEye = Eye(
                position: scene.kayak.position + [0, 0.8, 0], forward: gaze ?? scene.kayak.forward)
            scene.update(dt)
            time += dt
            let facts = watcher.update(dt, scene, isActive: wish.drive != 0 || wish.turn != 0 || gaze != nil)
            shallowest = min(shallowest, -scene.lake.height(facts.place.x, facts.place.y))
            let events = guide.update(dt, facts, heard: heard)
            for event in events {
                switch event {
                case .began(let chapter): began.append(chapter)
                case .cut:
                    guide = TripGuide(guide.trip, from: guide.chapter + 1, kind: kind, told: guide.told)
                    begin(guide.trip.chapters[guide.chapter])
                case .told(let tale):
                    if telling != nil {
                        cut += 1; print("cut", telling ?? "", "in", guide.trip.chapters[guide.chapter].id, time)
                    }
                    told.append(tale)
                    telling = guide.trip.tales.first { $0.id == tale }?.lines.last?.text
                case .finished, .reached, .met, .strayed: break
                }
            }
            listen(facts)
            scene.weather = guide.sky.weather
            scene.steamer.keep(guide.steamer)
            if !guide.isFree, guide.trip.chapters[guide.chapter].meetsSteamer {
                steamer = min(steamer, simd_distance(scene.steamer.place, facts.place))
            }
            guard let lead = scene.lead, !guide.isAway else { continue }
            lead.post = guide.post
            let away = simd_distance(lead.spot, SIMD2(scene.kayak.position.x, scene.kayak.position.z))
            (nearest, farthest) = (min(nearest, away), max(farthest, away))
        }
    }

    /// Holds the key ahead and turns when the spot is well off the bow.
    mutating func head(for spot: SIMD2<Float>) {
        steer(to: guide.facts.bearing(to: spot))
        wish.drive = 1
    }

    private mutating func steer(to bearing: Float) {
        let off = angleDelta(bearing - guide.facts.heading) * 180 / .pi
        isTurning = abs(off) > (isTurning ? 5 : 15)
        if isTurning { wish.turn = off > 0 ? 1 : -1 }
    }

    /// Does what the guide asks, once it has been said.
    mutating func follow() {
        guard !guide.voice.waits(for: .start) else { return }
        switch guide.trip.chapters[guide.chapter].id {
        case "settle" where guide.isLearning: return
        case "quiet" where guide.isLearning, "falls" where guide.isLearning: return
        case "look" where guide.isLearning, "glide" where guide.isLearning: return
        case "back" where guide.isLearning: return wish.drive = -1
        case "left" where guide.isLearning: return wish.turn = -1
        case "right" where guide.isLearning: return wish.turn = 1
        case "lean" where guide.isLearning: return wish.lean = 1
        case "brace" where guide.isLearning: return wish.brace = true
        case "roll" where guide.isLearning: return wish.roll = true
        case "follow" where guide.isLearning: return head(for: guide.post)
        case "turn" where guide.isLearning: return steer(to: guide.facts.bearing(to: guide.post))
        case "glow": return steer(to: 1.5 * .pi)
        case "colour" where guide.isLearning: gaze = normalize([1, -1, 0])
        case "wind" where guide.isLearning: strokes.skeg = true
        default: break
        }
        if let course = guide.course {
            steer(to: course)
            wish.drive = 1
        } else if let next = guide.next {
            head(for: next.at)
        }
    }
}
