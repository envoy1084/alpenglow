import EngineCore
import Foundation
import simd

/// One shot of a reel. The camera goes from one place to another and keeps its aim.
struct ReelShot {
    /// Metres. From the boat as it lay when the shot began, right, up and ahead of it, or in the world.
    struct Pose {
        let place: V3
        let aim: V3
        /// Millimetres.
        let lens: Float
    }

    let seconds: Float
    let from: Pose
    let to: Pose
    var isInWorld = false
    /// Where the boat is put for this shot, and the guide's boat ahead and right of it. Nil leaves them where they are.
    var boat: Start?
    var lead = SIMD2<Float>(14, 5)
    /// The sky, and the hours that go by.
    var sky: Weather.Kind?
    var hours: ClosedRange<Float>?
    var wind: Float = 1.6
    var isPaddling = true
    /// Words on the picture.
    var card: String?
}

/// Some shots in a row, told by the game itself.
struct Reel {
    enum Kind { case cut, ending }

    let kind: Kind
    let shots: [ReelShot]

    var seconds: Float { shots.reduce(0) { $0 + $1.seconds } }

    /// For who wants no movement: the last shot, standing still.
    var still: Reel {
        guard let last = shots.last else { return self }
        var shot = ReelShot(seconds: 5, from: last.to, to: last.to, isInWorld: last.isInWorld)
        (shot.boat, shot.lead, shot.sky, shot.hours) = (last.boat, last.lead, last.sky, last.hours)
        (shot.wind, shot.isPaddling, shot.card) = (last.wind, false, last.card)
        return Reel(kind: kind, shots: [shot])
    }
}

/// Plays a reel.
struct ReelCamera {
    let reel: Reel
    private(set) var clock: Float = 0
    /// Where the boat lay at the start of the shot.
    private var origin: (place: V3, course: Float)?
    private(set) var index = -1

    init(_ reel: Reel) { self.reel = reel }

    var isOver: Bool { clock >= reel.seconds }
    var shot: ReelShot { reel.shots[max(0, index)] }
    /// Seconds into the shot.
    private(set) var time: Float = 0
    var hour: Float? {
        shot.hours.map { $0.lowerBound + ($0.upperBound - $0.lowerBound) * min(1, time / shot.seconds) }
    }

    /// Goes on. True when another shot begins.
    mutating func advance(_ dt: Float) -> Bool {
        clock += dt
        var (start, now) = (Float(0), 0)
        while now + 1 < reel.shots.count, clock >= start + reel.shots[now].seconds {
            start += reel.shots[now].seconds
            now += 1
        }
        time = clock - start
        guard now != index else { return false }
        (index, origin) = (now, nil)
        return true
    }

    mutating func update(_ subject: CameraSubject) -> Eye {
        let origin = self.origin ?? (subject.kayak.position, subject.course)
        self.origin = origin
        // Under way from the first frame to the last, so that a cut never lands on a camera that waits.
        let share = min(1, time / shot.seconds)
        let ease = mix(share, simd_smoothstep(0, 1, share), t: 0.35)
        func world(_ p: V3) -> V3 {
            if shot.isInWorld { return p }
            return V3(origin.place.x, 0, origin.place.z) + CameraSubject.direction(origin.course + .pi / 2, 0)
                * p.x
                + V3(0, p.y, 0) + CameraSubject.direction(origin.course, 0) * p.z
        }
        var spot = mix(world(shot.from.place), world(shot.to.place), t: ease)
        spot.y = max(spot.y, subject.swell.surface(spot.x, spot.z).height + 0.25)
        let aim = mix(world(shot.from.aim), world(shot.to.aim), t: ease)
        return Eye(
            position: spot, forward: normalize(aim - spot),
            fov: LensSettings.angle(mix(shot.from.lens, shot.to.lens, t: ease)))
    }
}

extension Reel {
    /// Three shots over which the day goes by: noon along the woods, the clouds of the afternoon, the first low sun.
    static let day = Reel(
        kind: .cut,
        shots: [
            ReelShot(
                seconds: 7, from: .init(place: [-26, 36, 44], aim: [2, 0, 6], lens: 40),
                to: .init(place: [-17, 31, 50], aim: [3, 0, 14], lens: 43),
                boat: Start(name: "", note: "", place: [1418, -922], heading: 1.07), sky: .fair,
                hours: 12.2...12.8),
            ReelShot(
                seconds: 6.5, from: .init(place: [19, 0.9, 1], aim: [0, 1.9, 5], lens: 35),
                to: .init(place: [18, 1.1, 8], aim: [0, 2.1, 12], lens: 35),
                boat: Start(name: "", note: "", place: [2130, -1390], heading: 1.07), lead: [9, -6], sky: .breezy,
                hours: 15...16.3, wind: 3.2),
            ReelShot(
                seconds: 6.5, from: .init(place: [-7, 1.6, 36], aim: [0, 1.4, 0], lens: 50),
                to: .init(place: [-5, 1.2, 27], aim: [0, 1.2, 4], lens: 50),
                boat: Start(name: "", note: "", place: [2760, -1790], heading: 1.05), lead: [9, 6], sky: .clear,
                hours: 18.4...18.9, wind: 1.2, card: "That evening"),
        ])

    /// Up from behind the paddler until the whole wake shows, and then the lake of this day from high above.
    static let ending = Reel(
        kind: .ending,
        shots: [
            ReelShot(
                seconds: 11, from: .init(place: [0.5, 1.5, -3.4], aim: [0, 0.7, 6], lens: 30),
                to: .init(place: [-3, 17, -30], aim: [0, 0, 30], lens: 26), isPaddling: false),
            ReelShot(
                seconds: 13, from: .init(place: [4350, 820, -2760], aim: [900, 0, -700], lens: 32),
                to: .init(place: [4300, 850, -2730], aim: [900, 0, -700], lens: 32), isInWorld: true,
                isPaddling: false),
        ])
}
