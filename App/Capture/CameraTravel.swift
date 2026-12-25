import EngineCore
import Foundation
import simd

/// Moves the camera of a film along a path: --keys "0:-1,4,-215:0,-3,26 2:-2,3.7,-140:0,-3,26".
/// Each key holds the second, the place, and the azimuth, elevation and focal length in millimetres. A fourth number
/// tips the horizon, in degrees.
/// `--frame boat` counts places in metres right, up and ahead of where the kayak lay when the film began, and azimuths
/// from its heading. The camera then goes along with the boat, without its surge. `--follow 0` leaves it behind.
/// `--calm .5` rounds the path off over that many seconds. `--land 4` turns the last four seconds into the view from
/// the seat, and `--lift 3` spends the first three on leaving it.
struct CameraTravel {
    private var places: [V3] = []
    private var views: [V4] = []
    private let follow: Float
    private let landing: Float
    private let lift: Float
    private var isSeated: Bool { landing > 0 || lift > 0 }
    private let over: Float
    private var began: V3?
    private var went: Glide<SIMD2<Float>>?
    /// How far a glide trails something that moves on evenly.
    private var trail = SIMD2<Float>.zero
    private static let ease: Float = 2.5
    private static let rate: Float = 60

    @MainActor init?(_ scene: Scene) throws {
        guard let text = Capture.value("keys") else { return nil }
        let isWithBoat = Capture.value("frame") == "boat"
        let (from, course) = (scene.kayak.position, scene.start.heading)
        var (times, spots, ways, tips): ([Float], [V3], [V3], [V3]) = ([], [], [], [])
        for key in text.split(separator: " ") {
            let parts = key.split(separator: ":").map { $0.split(separator: ",").compactMap { Float($0) } }
            guard parts.count == 3, parts[0].count == 1, parts[1].count == 3, parts[2].count >= 3 else {
                throw BuildError.resource("Cannot read the key \(key).")
            }
            var spot = V3(parts[1][0], parts[1][1], parts[1][2])
            var way = V3(parts[2][0], parts[2][1], parts[2][2])
            if isWithBoat {
                spot =
                    V3(from.x, spot.y, from.z) + CameraSubject.direction(course + .pi / 2, 0) * spot.x
                    + CameraSubject.direction(course, 0) * spot.z
                way.x += course * 180 / .pi
            }
            times.append(parts[0][0])
            spots.append(spot)
            ways.append(way)
            tips.append([parts[2].count > 3 ? parts[2][3] : 0, 0, 0])
        }
        if times.count == 1 {
            (times, spots, ways, tips) = (times + [times[0] + 1], spots + spots, ways + ways, tips + tips)
        }
        follow = Capture.value("follow").flatMap(Float.init) ?? (isWithBoat ? 1 : 0)
        landing = Capture.value("land").flatMap(Float.init) ?? 0
        lift = Capture.value("lift").flatMap(Float.init) ?? 0
        over = times[times.count - 1]
        let (place, view, tip) = (Spline(times, spots), Spline(times, ways), Spline(times, tips))
        let calm = Capture.value("calm").flatMap(Float.init) ?? 0.35
        let steps = 0...Int((over * Self.rate).rounded(.up))
        // The mean of the path around each moment, weighted by a bell. Past the ends the path goes straight on.
        let bell = (-24...24).map {
            (time: Float($0) / 12 * calm, weight: exp(-0.5 * pow(Float($0) / 12 * 1.0, 2)))
        }
        let whole = bell.reduce(0) { $0 + $1.weight }
        func mean(_ spline: Spline, _ time: Float) -> V3 {
            func value(_ time: Float) -> V3 {
                if time < 0 { return spline.value(0) * 2 - spline.value(-time) }
                if time > over { return spline.value(over) * 2 - spline.value(2 * over - time) }
                return spline.value(time)
            }
            guard calm > 0 else { return value(time) }
            return bell.reduce(V3.zero) { $0 + value(time + $1.time) * $1.weight } / whole
        }
        for step in steps {
            let time = Float(step) / Self.rate
            places.append(mean(place, time))
            views.append(V4(mean(view, time), mean(tip, time).x))
        }
    }

    /// Starts and stops without a jolt.
    private static func eased(_ time: Float) -> Float {
        let x = min(1, max(0, time))
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    /// The seat's own camera must keep running, so that there is a view to land in.
    func prepare(_ scene: Scene) { if isSeated { scene.fixedEye = nil } }

    /// Call before the scene moves on, and after it for a film that lands.
    mutating func apply(_ scene: Scene, age: Float, isMoved: Bool) {
        guard isMoved == isSeated else { return }
        let boat = scene.kayak.position
        let began = self.began ?? boat
        self.began = began
        var went =
            self.went
            ?? {
                let pace = SIMD2(scene.kayak.forward.x, scene.kayak.forward.z) * scene.kayak.speed
                trail = pace * (2 / Self.ease)
                var glide = Glide(-trail)
                glide.push(pace)
                return glide
            }()
        went.pull(to: SIMD2(boat.x - began.x, boat.z - began.z), speed: Self.ease, 1 / Self.rate)
        self.went = went
        let ridden = (went.value + trail) * follow
        let index = min(places.count - 1, Int((age * Self.rate).rounded()))
        var spot = places[index] + V3(ridden.x, 0, ridden.y)
        spot.y = max(spot.y, scene.swell.surface(spot.x, spot.z).height + 0.12)
        let view = views[index]
        let forward = CameraSubject.direction(view.x * .pi / 180, view.y * .pi / 180)
        var eye = Eye(position: spot, forward: forward, fov: LensSettings.angle(view.z))
        if view.w != 0 { eye.up = simd_make_float3(rotation(view.w * .pi / 180, forward) * V4(0, 1, 0, 0)) }
        guard isSeated else {
            scene.fixedEye = eye
            return
        }
        let seat = scene.eye
        let share =
            lift > 0 ? 1 - Self.eased(age / lift) : Self.eased((age - over + landing) / landing)
        if share >= 1 { return }
        eye.position = simd_mix(eye.position, seat.position, V3(repeating: share * share))
        eye.forward = normalize(simd_mix(eye.forward, seat.forward, V3(repeating: share)))
        eye.up = normalize(simd_mix(eye.up, seat.up, V3(repeating: share)))
        eye.fov = mix(eye.fov, seat.fov, t: share)
        eye.shot = seat.shot
        scene.eye = eye
    }
}
