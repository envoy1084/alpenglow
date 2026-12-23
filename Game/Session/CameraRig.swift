import EngineCore
import Foundation
import simd

/// Seated, chase and filming views of the kayak.
struct CameraRig {
    enum View: Int, CaseIterable {
        case chase = 0
        case seated
        case bow
        case film
    }

    private(set) var view = View.chase
    /// Look offsets in radians: right and up.
    private(set) var look = SIMD2<Float>.zero
    private var idle: Float = 0
    private var shot = 0
    private var heading: Float?
    private var place = V3.zero
    private var bob = V3.zero
    private var clock: Float = 0
    /// Distance of the chase view, in metres.
    var distance: Float = 5.6

    mutating func select(_ view: View) {
        self.view = view
        look = .zero
        heading = nil
        shot += 1
    }

    mutating func next() { select(View(rawValue: (view.rawValue + 1) % View.allCases.count) ?? .chase) }

    mutating func turn(_ change: SIMD2<Float>) {
        guard change != .zero else { return }
        look += change
        look.y = min(1.2, max(-1.1, look.y))
        if view == .seated { look.x = min(2.5, max(-2.5, look.x)) }
        idle = 0
    }

    mutating func update(_ dt: Float, kayak: Kayak, swell: Swell) -> Eye {
        clock += dt
        idle += dt
        // The view drifts back ahead once the player stops looking around and the boat is moving.
        if idle > 3, view != .film { look *= exp(-dt * 0.9 * min(1, abs(kayak.speed))) }
        let ahead = kayak.forward
        let course = atan2(ahead.x, -ahead.z)
        switch view {
        case .chase: return chase(dt, kayak, course, swell)
        case .seated: return seated(dt, kayak)
        case .bow: return low(kayak, course, swell)
        case .film: return film(dt, kayak, swell)
        }
    }

    private static func direction(_ yaw: Float, _ pitch: Float) -> V3 {
        [sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)]
    }

    private mutating func chase(_ dt: Float, _ kayak: Kayak, _ course: Float, _ swell: Swell) -> Eye {
        let old = heading ?? course
        let now = old + angleDelta(course - old) * min(1, dt * 1.7)
        heading = now
        let yaw = now + look.x
        let pitch = -0.17 + look.y
        let aim = kayak.position * V3(1, 0.4, 1) + V3(0, 0.62, 0) + Self.direction(now, 0) * 0.9
        var spot = aim - Self.direction(yaw, pitch) * distance
        spot.y = max(spot.y, swell.surface(spot.x, spot.z).height + 0.28)
        return Eye(position: spot, forward: normalize(aim - spot), fov: 46, shot: shot)
    }

    private mutating func seated(_ dt: Float, _ kayak: Kayak) -> Eye {
        // The head stays level and calm while the hull moves under it.
        let trunk = kayak.paddler.trunk * .pi / 180
        let sway = V3(sin(kayak.paddler.lean * .pi / 180) * 0.62, 0, 0)
        let seat = V3(-sin(trunk) * 0.03, 0.80, 0.10 - 0.04 * cos(trunk)) + sway
        bob += (seat - bob) * min(1, dt * 9)
        let level = simd_slerp(
            kayak.attitude, simd_quatf(angle: -atan2(kayak.forward.x, -kayak.forward.z), axis: [0, 1, 0]), 0.62)
        let yaw = look.x - trunk * 0.05
        let pitch = -0.13 + look.y
        let up = level.act([0, 1, 0])
        return Eye(
            position: kayak.point(bob), forward: level.act(Self.direction(yaw, pitch)), up: up, fov: 62, shot: shot
        )
    }

    private func low(_ kayak: Kayak, _ course: Float, _ swell: Swell) -> Eye {
        let yaw = course + look.x + 2.7
        let aim = kayak.position + V3(0, 0.45, 0)
        var spot = aim + Self.direction(yaw + .pi, 0.03 + look.y) * -4.2
        spot.y = max(spot.y, swell.surface(spot.x, spot.z).height + 0.16)
        return Eye(position: spot, forward: normalize(aim - spot), fov: 40, shot: shot)
    }

    /// A long lens that waits ahead, pans with the kayak, then moves on.
    private mutating func film(_ dt: Float, _ kayak: Kayak, _ swell: Swell) -> Eye {
        let ahead = kayak.forward
        let course = atan2(ahead.x, -ahead.z)
        if heading == nil || simd_distance(place, kayak.position) > 34 {
            heading = course
            shot += 1
            let sides: [Float] = [1, -1, 1, -1]
            let side = sides[shot % 4]
            let across = V3(-ahead.z, 0, ahead.x) * side
            place = kayak.position + ahead * (12 + Float(shot % 3) * 5) + across * (6 + Float(shot * 7 % 5) * 2.2)
            place.y = [0.35, 1.5, 0.8, 3.4][shot % 4]
        }
        var spot = place + V3(sin(clock * 0.31), sin(clock * 0.47) * 0.4, cos(clock * 0.27)) * 0.03
        spot.y = max(spot.y, swell.surface(spot.x, spot.z).height + 0.2)
        let aim = kayak.position + V3(0, 0.5, 0)
        let away = simd_distance(aim, spot)
        return Eye(position: spot, forward: normalize(aim - spot), fov: min(50, max(14, 360 / away)), shot: shot)
    }
}
