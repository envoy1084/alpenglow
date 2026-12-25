import EngineCore
import Foundation

/// What taps, holds and the tour do for a player, on calm water.
extension Trials {
    static func input() throws {
        let scene = try calm()
        var strokes = StrokeInput()
        func paddle(_ seconds: Float, _ wish: Wish) {
            run(scene, seconds) { _ in
                scene.controls = strokes.update(1.0 / 60, wish, kayak: scene.kayak, assist: .natural)
            }
        }
        paddle(1, Wish())
        paddle(0.05, Wish(drive: 1))
        paddle(4, Wish())
        check("a tap is one stroke", Float(scene.kayak.paddler.strokes), 1...1, "strokes")
        paddle(0.4, Wish(drive: 1))
        paddle(0.3, Wish())
        paddle(0.05, Wish(drive: 1))
        paddle(5, Wish())
        check("a tap during a stroke adds one", Float(scene.kayak.paddler.strokes), 3...3, "strokes")
        paddle(10, Wish(drive: 1))
        check("holding keeps a rhythm", Float(scene.kayak.paddler.strokes - 3), 7...15, "strokes")

        let straight = heading(scene.kayak)
        paddle(6, Wish(drive: 1, turn: 1))
        let turned = remainder(heading(scene.kayak) - straight, 2 * .pi) * 180 / .pi
        check("turns right on the move", turned, 40...120, "degrees")
        paddle(4, Wish(drive: 1))
        let cruising = scene.kayak.speed
        paddle(1.5, Wish(drive: -1))
        check("backing brakes at once", scene.kayak.speed / cruising, -0.3...0.6, "of its speed")
    }

    /// Advanced controls: every press does the stroke it names, on the side it names.
    static func strokes() throws {
        /// Holds the keys for some seconds, then lets go. Returns what the boat and the paddler did.
        func call(
            _ row: DirectWish.Row, held: Float = 0.1, then: Float = 3, way: Bool = false,
            _ place: (inout DirectWish) -> Void = { _ in }
        ) throws -> (turn: Float, aside: Float, speed: Float, strokes: Int, first: Paddler.Stroke?) {
            let scene = try calm()
            if way {
                scene.controls = Controls(drive: 1)
                run(scene, 8)
                scene.controls = Controls()
                run(scene, 0.7)
            }
            var board = StrokeBoard()
            var wish = DirectWish()
            place(&wish)
            wish[row, .right] = 1
            let start = scene.kayak.paddler.strokes
            let place = scene.kayak.position
            let bow = scene.kayak.forward
            let course = heading(scene.kayak)
            var first: Paddler.Stroke?
            for keys in [(wish, held), (DirectWish(), then)] {
                run(scene, keys.1) { _ in
                    scene.controls = board.update(1.0 / 60, keys.0, kayak: scene.kayak, assist: .natural)
                    if first == nil, scene.controls.order != nil { first = scene.controls.order?.choice.stroke }
                }
            }
            let way = scene.kayak.position - place
            return (
                angleDelta(heading(scene.kayak) - course) * 180 / .pi, way.z * bow.x - way.x * bow.z,
                scene.kayak.speed,
                scene.kayak.paddler.strokes - start, first
            )
        }
        let pull = try call(.pull)
        check("one press is one stroke", Float(pull.strokes), 1...1, "strokes")
        check("a stroke on the right turns left", pull.turn, -40 ... -4, "degrees")
        check("a push on the right turns right", try call(.push).turn, 4...40, "degrees")
        let sweep = try call(.pull) { $0.wide = true }
        check("a wide pull is a sweep", sweep.first == .sweep ? 1 : 0, 1...1, "")
        check("a draw moves the boat to the blade", try call(.side, held: 3).aside, 0.12...1.5, "m")
        check("a pry moves it away", try call(.side, held: 3) { $0.wide = true }.aside, -1.5 ... -0.02, "m")
        check("a hanging draw slips aside on the move", try call(.side, held: 3, way: true).aside, 0.15...3, "m")
        let still = try call(.push, held: 2.5, then: 0.1, way: true) { ($0.ahead, $0.behind) = (true, true) }
        check("a still blade brakes", still.speed, -0.2...0.9, "m/s")
        let cut = try call(.pull, held: 0.45, then: 2)
        check(
            "letting go lifts the blade out", cut.speed / max(0.01, pull.speed), -0.5...0.85, "of a whole stroke")

        // The menu tells the player which keys to hold. They have to give the stroke it shows.
        let (rest, way) = (try calm(), try calm())
        way.controls = Controls(drive: 1)
        run(way, 8)
        let wrong = StrokeLesson.all.flatMap { lesson in
            Side.allCases.filter { side in
                let kayak = (lesson.needsSpeed ? way : rest).kayak
                return StrokeBoard.stroke(lesson.row, side, lesson.wish(side), kayak) != lesson.stroke
            }.map { "\(lesson.title) \($0)" }
        }
        check("the keys of every lesson call its stroke \(wrong)", Float(wrong.count), 0...0, "wrong")
    }

    static func keys() throws {
        check("help keeps a wild beginner upright", try mashed(.natural), 0...65, "degrees")
        check("without help the boat goes over", try mashed(.full), 80...180, "degrees")
    }

    /// Two minutes of keys at random in a fresh wind. Returns the most heel, in degrees.
    static func mashed(_ assist: Settings.Assist) throws -> Float {
        let scene = try calm()
        scene.weather.windSpeed = 7
        var strokes = StrokeInput()
        var seed = Seed(value: 2)
        func pick() -> Float { (seed.next() * 3 - 1.5).rounded() }
        var most: Float = 0
        for _ in 0..<80 {
            let wish = Wish(drive: pick(), turn: pick(), lean: pick(), brace: seed.next() < 0.1)
            run(scene, 1.5) { _ in
                scene.controls = strokes.update(1.0 / 60, wish, kayak: scene.kayak, assist: assist)
                most = max(most, abs(scene.kayak.heel) * 180 / .pi)
            }
        }
        return most
    }

    static func tour() throws {
        let tour = try Tour.load(URL(fileURLWithPath: "App/Resources"))
        var guide = TourGuide(tour, from: 0)
        var arrivals = 0
        for stop in tour.stops.dropFirst() {
            if guide.update(1.0 / 60, at: stop.spot) { arrivals += 1 }
        }
        check("every lantern on the tour is reached in turn", Float(arrivals), 7...7, "stops")
        for _ in 0..<(60 * 120) { _ = guide.update(1.0 / 60, at: .zero) }
        let lines = tour.stops.flatMap(\.lines).flatMap(Subtitle.pieces).map { $0.split(separator: "\n") }
        check("lines of a subtitle", Float(lines.map(\.count).max() ?? 0), 1...2, "")
        check("letters in its longest line", Float(lines.joined().map(\.count).max() ?? 0), 20...43, "")
        check("the tour ends once its last words are said", guide.complete ? 1 : 0, 1...1, "")
    }
}
