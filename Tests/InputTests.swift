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
        check("the tour ends once its last words are said", guide.complete ? 1 : 0, 1...1, "")
    }
}
