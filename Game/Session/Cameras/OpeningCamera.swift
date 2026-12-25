import EngineCore
import Foundation
import simd

/// The guided day begins with 52 seconds in one move: water in the dark, the first summit that takes the sun, down over
/// the sleeping village, out of the mist behind a kayak, over the paddler's shoulder and into the seat.
struct OpeningCamera {
    private struct Key {
        let time: Float
        /// World metres. The last ones are from the seat: right, up and ahead.
        let place: V3
        /// Compass degrees, degrees above the horizon, and the lens in millimetres.
        let view: V3
        var aboard = false
    }

    static let seconds: Float = 52
    /// From here on a stroke of the paddle takes over.
    static let handover: Float = 38
    /// Where the trip begins, and where the boat comes from.
    static let start: Start = {
        let (end, heading): (SIMD2<Float>, Float) = ([-790, 345], 70 * .pi / 180)
        return Start(name: "", note: "", place: end - SIMD2(sin(heading), -cos(heading)) * 26, heading: heading)
    }()
    /// Until then one only hears the water.
    private static let dark: Float = 4.6
    /// The strokes one sees from afar. Before and after them the boat glides.
    private static let strokes: ClosedRange<Float> = 22...45.5
    /// The clock at some seconds: slow while the sun comes down the first summit, and half past six at the end.
    private static let hours: [(time: Float, hour: Float)] = [
        (0, 5.93), (7, 5.97), (14, 6.12), (26, 6.26), (40, 6.4), (50, 6.5),
    ]
    /// The sun lifts the mist while the kayak comes near.
    private static let mists: [(time: Float, mist: Float)] = [(32, 0.45), (46, 0.12)]
    /// The picture as a share of full light at some seconds.
    private static let lights: [(time: Float, light: Float)] = [
        (4.6, 0), (7, 0.2), (12, 0.34), (22, 0.5), (32, 0.74), (42, 1),
    ]

    private static let keys = [
        Key(time: 0, place: [-1236, 112, 566], view: [321, 16.5, 70]),
        Key(time: 5, place: [-1230, 110, 560], view: [322.5, 16.5, 70]),
        Key(time: 12, place: [-1206, 103, 540], view: [331, 13.5, 58]),
        Key(time: 20, place: [-1120, 72, 490], view: [18, -7, 28]),
        Key(time: 28, place: [-985, 24, 432], view: [60, -5, 26]),
        Key(time: 34, place: [-7, 3.6, -47], view: [69, -2, 27], aboard: true),
        Key(time: 41, place: [-2.2, 1.35, -9], view: [70, -4, 28], aboard: true),
        Key(time: 45.5, place: [-0.75, 0.72, -1.7], view: [72, -8, 26], aboard: true),
        Key(time: 48, place: [-0.5, 0.3, -0.5], view: [71, -7, 21], aboard: true),
        Key(time: 50, place: [0, 0, 0], view: [70, -6, 18], aboard: true),
        Key(time: 52, place: [0, 0, 0], view: [70, -6, 18], aboard: true),
    ]
    /// The last part turns to where the paddler looks.
    private static let landing: ClosedRange<Float> = 45...50
    /// Three moments of the move for those who want none, and how long each one stands.
    private static let stills: (at: [Float], seconds: Float) = ([11, 27, 42], 4)
    /// Seconds into the seat for who takes the paddle early.
    private static let hurry: Float = 1.4

    /// Seconds into the move.
    private(set) var age: Float = 0
    private var clock: Float = 0
    private var path: (place: Spline, view: Spline)?
    /// Where the seat was and where it headed when the flight began.
    private var start: (seat: V3, course: Float)?
    /// The last picture, from the seat, once somebody took the paddle, and the seconds since then.
    private var left: (eye: Eye, hour: Float, since: Float)?
    private var shown: Eye?

    var isOver: Bool { left.map { $0.since >= Self.hurry } ?? (age >= Self.seconds) }
    /// Goes up with every cut.
    private(set) var cuts = 0
    var isStill = false

    /// The share of its light that the picture has.
    var light: Float { left == nil ? Self.value(Self.lights.map { ($0.time, $0.light) }, age) : 1 }

    var hour: Float {
        let end = Self.hours[Self.hours.count - 1].hour
        if let left { return mix(left.hour, end, t: simd_smoothstep(0, Self.hurry, left.since)) }
        return Self.value(Self.hours.map { ($0.time, $0.hour) }, age)
    }

    var mist: Float { Self.value(Self.mists.map { ($0.time, $0.mist) }, left == nil ? age : Self.seconds) }

    private static func value(_ points: [(Float, Float)], _ time: Float) -> Float {
        guard let after = points.firstIndex(where: { $0.0 > time }) else { return points[points.count - 1].1 }
        guard after > 0 else { return points[0].1 }
        let (from, to) = (points[after - 1], points[after])
        return mix(from.1, to.1, t: (time - from.0) / (to.0 - from.0))
    }

    /// Somebody wants to paddle. True when the move goes to the seat at once.
    mutating func land() -> Bool {
        guard age >= Self.handover, left == nil, !isStill, let shown else { return false }
        left = (shown, hour, 0)
        return true
    }

    /// `seat` is the view from the seat now. The move ends as exactly that.
    mutating func update(_ dt: Float, _ subject: CameraSubject, seat: Eye) -> Eye {
        let start = self.start ?? (seat.position, subject.course)
        self.start = start
        if let left {
            self.left!.since += dt
            let share = simd_smoothstep(0, Self.hurry, left.since + dt)
            var eye = seat
            eye.position = seat.position + left.eye.position * (1 - share)
            return Self.turned(eye, left.eye, share)
        }
        clock += dt
        if isStill {
            let index = Int(clock / Self.stills.seconds)
            let now = index < Self.stills.at.count ? Self.stills.at[index] : Self.seconds
            if now != age { (age, cuts) = (now, cuts + 1) }
        } else {
            if age < Self.dark, clock >= Self.dark { cuts += 1 }
            age = min(Self.seconds, clock)
        }
        // In the dark one sits in the boat already, and hears it.
        guard age >= Self.dark else { return seat }
        let path = self.path ?? Self.path(to: start.seat, course: start.course)
        self.path = path
        let view = path.view.value(age)
        // The boat paddles on meanwhile, and the move goes along with it once it is over the water.
        var spot = path.place.value(age) + (seat.position - start.seat) * simd_smoothstep(24, 34, age)
        spot.y = max(spot.y, subject.swell.surface(spot.x, spot.z).height + 0.4)
        var eye = Eye(
            position: spot, forward: CameraSubject.direction(view.x * .pi / 180, view.y * .pi / 180),
            fov: LensSettings.angle(view.z))
        let share = simd_smoothstep(Self.landing.lowerBound, Self.landing.upperBound, age)
        if share > 0 { eye = Self.turned(seat, eye, share, at: spot) }
        shown = eye
        shown?.position -= seat.position
        return eye
    }

    /// `seat` seen from `spot`, turned back towards `other` as far as `share` is short of 1.
    private static func turned(_ seat: Eye, _ other: Eye, _ share: Float, at spot: V3? = nil) -> Eye {
        var eye = seat
        eye.position = spot ?? seat.position
        eye.forward = normalize(simd_mix(other.forward, seat.forward, V3(repeating: share)))
        eye.up = normalize(simd_mix(other.up, seat.up, V3(repeating: share)))
        eye.fov = mix(other.fov, seat.fov, t: share)
        return eye
    }

    /// What the paddler does during the move: an easy pace on a straight course, so that the seat is where it ends.
    func helm(_ kayak: Kayak) -> Controls {
        guard let start, !isStill, left == nil, Self.strokes.contains(age) else { return Controls(skeg: 1) }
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
        // The compass goes on past north.
        let views = keys.map { key in
            V3(key.view.x > 180 ? key.view.x - 360 : key.view.x, key.view.y, key.view.z)
                + V3(key.aboard ? turn : 0, 0, 0)
        }
        return (Spline(times, places), Spline(times, views))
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
