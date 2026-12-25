import EngineCore
import Foundation
import simd

/// The first half minute: over the village at first light, down to the water, along the wooded shore, over the
/// paddler's head and into the seat. One move without a cut.
struct OpeningCamera {
    private struct Key {
        let time: Float
        /// World metres. The last ones are from the seat: right, up and ahead.
        let place: V3
        /// Compass degrees, degrees above the horizon, and the lens in millimetres.
        let view: V3
        var aboard = false
    }

    static let seconds: Float = 34
    /// Where the boat lies: off the wooded bank, with the bow to the sunrise.
    static let start = Start(name: "", note: "", place: Start.all[0].place, heading: 0.98)
    /// First light: the peaks have the sun, and the lake hardly stirs.
    static let weather: Weather = {
        var weather = Weather(.fair, hour: 5.9)
        weather.windSpeed = 1.2
        return weather
    }()
    /// Puts the lake back to how the game opens.
    static func set(_ scene: Scene) {
        scene.begin(at: start)
        scene.days.pace = 0
        scene.weather = weather
        scene.camera.select(.title)
    }

    /// The last part turns to where the paddler looks.
    private static let landing: Float = 5

    private static let keys = [
        Key(time: 0, place: [-1230, 96, 560], view: [84, -4, 24]),
        Key(time: 8, place: [-960, 74, 400], view: [76, -7, 25]),
        Key(time: 16, place: [-590, 30, 215], view: [70, -5, 27]),
        Key(time: 23, place: [-4, 5.5, -128], view: [58, -1, 28], aboard: true),
        Key(time: 28.5, place: [-1.2, 2.1, -22], view: [56, -4, 26], aboard: true),
        Key(time: 31.2, place: [-0.1, 1.05, -2.6], view: [56, -10, 22], aboard: true),
        // Over the cap, and down in front of it.
        Key(time: 32.6, place: [0, 0.46, -0.42], view: [56, -14, 19], aboard: true),
        Key(time: 34, place: [0, 0, 0], view: [56, -15, 18], aboard: true),
    ]

    /// Where the first picture is taken.
    static let place = keys[0].place

    /// What the first picture shows.
    static func frame(aspect: Float) -> EyeFrame {
        let view = keys[0].view
        return EyeFrame(
            Eye(
                position: keys[0].place, forward: CameraSubject.direction(view.x * .pi / 180, view.y * .pi / 180),
                fov: LensSettings.angle(view.z)), aspect: aspect)
    }

    private(set) var age: Float = 0
    private var path: (place: Spline, view: Spline)?
    /// Where the seat was and where it headed when the flight began.
    private var start: (seat: V3, course: Float)?
    var isOver: Bool { age >= Self.seconds }

    /// `seat` is the view from the seat now. The flight ends as exactly that.
    mutating func update(_ dt: Float, _ subject: CameraSubject, seat: Eye, still: Bool) -> Eye {
        // Without motion the first picture stays.
        if !still { age = min(Self.seconds, age + dt) }
        let start = self.start ?? (seat.position, subject.course)
        self.start = start
        let path = self.path ?? Self.path(to: start.seat, course: start.course)
        self.path = path
        let view = path.view.value(age)
        // The boat paddles on meanwhile, and the flight goes along with it from the island on.
        var spot = path.place.value(age) + (seat.position - start.seat) * simd_smoothstep(14, 28, age)
        spot.y = max(spot.y, subject.swell.surface(spot.x, spot.z).height + 0.4)
        var eye = Eye(
            position: spot, forward: CameraSubject.direction(view.x * .pi / 180, view.y * .pi / 180),
            fov: LensSettings.angle(view.z))
        let share = simd_smoothstep(0, 1, (age - Self.seconds + Self.landing) / Self.landing)
        guard share > 0 else { return eye }
        eye.forward = normalize(simd_mix(eye.forward, seat.forward, V3(repeating: share)))
        eye.up = normalize(simd_mix(eye.up, seat.up, V3(repeating: share)))
        eye.fov = mix(eye.fov, seat.fov, t: share)
        return eye
    }

    /// What the paddler does during the flight: an easy pace on a straight course, so that the seat is where it ends.
    func helm(_ kayak: Kayak, still: Bool) -> Controls {
        guard let start, !still, !isOver else { return Controls() }
        let off = angleDelta(start.course - atan2(kayak.forward.x, -kayak.forward.z))
        // The skeg keeps a wind from behind from turning the boat out of the light.
        return Controls(drive: 0.5, turn: min(1, max(-1, off * 7)), skeg: 1)
    }

    private static func path(to seat: V3, course: Float) -> (Spline, Spline) {
        let turn = course * 180 / .pi - keys[keys.count - 1].view.x
        let places = keys.map { key -> V3 in
            guard key.aboard else { return key.place }
            return seat + CameraSubject.direction(course + .pi / 2, 0) * key.place.x + V3(0, key.place.y, 0)
                + CameraSubject.direction(course, 0) * key.place.z
        }
        let times = keys.map(\.time)
        return (Spline(times, places), Spline(times, keys.map { $0.view + V3($0.aboard ? turn : 0, 0, 0) }))
    }
}

/// The smoothest curve through some points in time. It comes to rest at the last one.
struct Spline {
    private let times: [Float]
    private let points: [V3]
    /// How the curve bends at each point.
    private var bends: [V3]

    init(_ times: [Float], _ points: [V3]) {
        self.times = times
        self.points = points
        let count = times.count
        bends = [V3](repeating: .zero, count: count)
        var ratio = [Float](repeating: 0, count: count)
        var sum = bends
        for i in 1..<count {
            let before = times[i] - times[i - 1]
            let last = i == count - 1
            let after = last ? 0 : times[i + 1] - times[i]
            let slope = (points[i] - points[i - 1]) / before
            let next = last ? V3.zero : (points[i + 1] - points[i]) / after
            let weight = 2 * (before + after) - before * ratio[i - 1]
            ratio[i] = after / weight
            sum[i] = ((next - slope) * 6 - sum[i - 1] * before) / weight
        }
        bends[count - 1] = sum[count - 1]
        for i in (1..<(count - 1)).reversed() { bends[i] = sum[i] - bends[i + 1] * ratio[i] }
    }

    func value(_ time: Float) -> V3 {
        let index = min(times.count - 2, max(0, (times.lastIndex { $0 <= time } ?? 0)))
        let span = times[index + 1] - times[index]
        let b = min(1, max(0, (time - times[index]) / span))
        let a = 1 - b
        let curve = bends[index] * (a * a * a - a) + bends[index + 1] * (b * b * b - b)
        return points[index] * a + points[index + 1] * b + curve * (span * span / 6)
    }
}
