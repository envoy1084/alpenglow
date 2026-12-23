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
