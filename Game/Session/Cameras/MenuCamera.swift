import EngineCore
import Foundation
import simd

/// The view behind a menu. It stands on the lake or goes round the boat, and glides from one to the other.
struct MenuCamera {
    /// Angles in degrees, lengths in metres.
    struct Framing: Equatable {
        /// Where the eye stands seen from the aim: 0 off the bow, 90 off the right side. On the lake it is the compass
        /// bearing of the view.
        var around: Float
        /// Above the aim. On the lake it is how far the view looks up.
        var above: Float
        var distance: Float
        /// In the boat's axes.
        var aim: V3
        var fov: Float
        /// Where the aim stands in the picture, from -1 at the left edge to 1 at the right.
        var shift: Float = -0.36
        /// Fixed to the compass instead of the boat.
        var onLake = false
        /// The boat lies in its house, and so the eye stays between the walls.
        var indoors = false

        fileprivate var values: SIMD8<Float> { SIMD8(around, above, distance, aim.x, aim.y, aim.z, fov, shift) }

        fileprivate init(_ v: SIMD8<Float>, like other: Framing) {
            self.init(
                around: v[0], above: v[1], distance: v[2], aim: [v[3], v[4], v[5]], fov: v[6], shift: v[7],
                onLake: other.onLake, indoors: other.indoors)
        }

        init(
            around: Float, above: Float, distance: Float, aim: V3, fov: Float, shift: Float = -0.36,
            onLake: Bool = false, indoors: Bool = false
        ) {
            (self.around, self.above, self.distance, self.aim) = (around, above, distance, aim)
            (self.fov, self.shift, self.onLake, self.indoors) = (fov, shift, onLake, indoors)
        }
    }

    private(set) var target = Framing(around: 60, above: 0, distance: 7, aim: [0, 1.6, 0], fov: 40, onLake: true)
    /// A place in the boathouse to stand at. Then the framing waits.
    private var stand: Boathouse.Camera?
    private var shown: Framing?
    /// What the player added by dragging: degrees around and above, and times the distance.
    private var turned = V3(0, 0, 1)
    /// The picture before the last change of kind, and how much of the way from it is done.
    private var leaving: Eye?
    private var share: Float = 1
    private var last: Eye?
    /// Width of the picture over its height.
    var aspect: Float = 1.54

    static let glide: Float = 1.25

    /// `atOnce` leaves out the way there.
    mutating func show(_ next: Framing, atOnce: Bool = false) {
        guard next != target || stand != nil || atOnce else { return }
        go(atOnce: atOnce, walking: stand != nil || next.onLake != target.onLake)
        stand = nil
        target = next
    }

    /// Walks to a place in the boathouse.
    mutating func stand(at place: Boathouse.Camera, atOnce: Bool = false) {
        guard place != stand || atOnce else { return }
        go(atOnce: atOnce, walking: true)
        stand = place
    }

    private mutating func go(atOnce: Bool, walking: Bool) {
        turned = V3(0, 0, 1)
        if atOnce || walking {
            leaving = atOnce ? nil : last
            share = atOnce ? 1 : 0
            shown = nil
        }
    }

    /// Whether the way to where it was sent is behind it.
    var isThere: Bool { share >= 1 }

    /// Radians, as the look of any camera.
    mutating func turn(_ change: SIMD2<Float>) {
        guard stand == nil, !target.onLake else { return }
        turned.x -= change.x * 90
        turned.y -= change.y * 60
        turned.y = min(80 - target.above, max(2 - target.above, turned.y))
    }

    mutating func zoom(_ amount: Float) {
        guard stand == nil, !target.onLake else { return }
        turned.z = min(2.2, max(0.45, turned.z * exp(-amount * 0.05)))
    }

    mutating func update(_ dt: Float, _ subject: CameraSubject, still: Bool) -> Eye {
        var eye = stand?.eye ?? walk(dt, subject, still: still)
        share = still ? 1 : min(1, share + dt / Self.glide)
        if let leaving, share < 1 {
            let t = ease(share)
            eye.position = simd_mix(leaving.position, eye.position, V3(repeating: t))
            eye.forward = normalize(simd_mix(leaving.forward, eye.forward, V3(repeating: t)))
            eye.fov = mix(leaving.fov, eye.fov, t: t)
            eye.shift = simd_mix(leaving.shift, eye.shift, SIMD2(repeating: t))
        }
        last = eye
        return eye
    }

    private mutating func walk(_ dt: Float, _ subject: CameraSubject, still: Bool) -> Eye {
        var wanted = target
        wanted.around += turned.x
        wanted.above += turned.y
        wanted.distance *= turned.z
        let now: Framing
        if let shown, !still {
            // The short way round.
            let way = (wanted.around - shown.around).truncatingRemainder(dividingBy: 360)
            wanted.around = shown.around + (way > 180 ? way - 360 : way < -180 ? way + 360 : way)
            now = Framing(
                shown.values + (wanted.values - shown.values) * (1 - exp(-dt * 4.2)), like: wanted)
        } else {
            now = wanted
        }
        shown = now
        return Self.eye(now, subject, aspect: aspect)
    }

    private static func eye(_ framing: Framing, _ subject: CameraSubject, aspect: Float) -> Eye {
        let boat = subject.kayak.position
        let course = framing.onLake ? 0 : subject.course
        let ahead = CameraSubject.direction(course, 0)
        let right = CameraSubject.direction(course + .pi / 2, 0)
        // The boat's own height would shake the picture with every wave.
        let aim = V3(boat.x, 0, boat.z) + right * framing.aim.x + V3(0, framing.aim.y, 0) - ahead * framing.aim.z
        let around = framing.around * .pi / 180
        let above = framing.above * .pi / 180
        if framing.onLake {
            let aside = atan(framing.shift * aspect * tan(framing.fov * .pi / 360))
            let view = CameraSubject.direction(around, above)
            // The boat stands where the aim is, so the eye moves aside and the lake stays as it is.
            let place = aim - CameraSubject.direction(around + aside, 0) * framing.distance
            return Eye(position: lifted(place, subject), forward: view, fov: framing.fov)
        }
        var place = aim + CameraSubject.direction(course + around, above) * framing.distance
        var fov = framing.fov
        if framing.indoors {
            // A wall in the way brings the eye nearer, and a wider lens then shows as much as before.
            place = Boathouse.inside(place)
            let share = framing.distance / max(0.4, distance(aim, place))
            fov = min(64, max(framing.fov, 2 * atan(tan(framing.fov * .pi / 360) * share) * 180 / .pi))
        } else {
            place = lifted(place, subject)
        }
        let aside = atan(framing.shift * aspect * tan(fov * .pi / 360))
        let way = normalize(aim - place)
        // Turned to the right, the view leaves the boat on its left, beside the page.
        let turn = simd_quatf(angle: aside, axis: [0, 1, 0])
        return Eye(position: place, forward: turn.act(way), fov: fov)
    }

    private static func lifted(_ place: V3, _ subject: CameraSubject) -> V3 {
        V3(place.x, max(place.y, subject.floor(place.x, place.z, water: 0.18)), place.z)
    }
}
