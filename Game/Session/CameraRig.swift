import EngineCore
import Foundation
import simd

/// Where the picture is taken from.
struct Eye {
    var position: V3
    var forward: V3
    var up: V3 = [0, 1, 0]
    /// Vertical angle of view in degrees.
    var fov: Float = 48
    /// Changes when the view cuts, so nothing blends across the cut.
    var shot = 0
}

/// Chooses between the cameras and turns them where the player looks.
struct CameraRig {
    enum View: Int, CaseIterable, Codable {
        case chase = 0
        case seated
        case bow
        case film
        case photo
        case title

        /// The ones the player steps through on the water.
        static let riding: [View] = [.chase, .seated, .bow, .film]
    }

    private(set) var view = View.chase
    /// Look offsets in radians: right and up.
    private(set) var look = SIMD2<Float>.zero
    private var idle: Float = 0
    private var shot = 0
    private var chase = ChaseCamera()
    private var seated = SeatedCamera()
    private var bow = BowCamera()
    private var film = FilmCamera()
    private var title = TitleCamera()
    var photo = PhotoCamera()

    /// Distance of the chase view, in metres.
    var distance: Float = 5.6 {
        didSet { distance = min(14, max(3.2, distance)) }
    }
    /// Widens or narrows every riding view.
    var width: Float = 1
    var reduceMotion = false
    /// How much of the title picture shows: it dips to black between two shots.
    var titleLight: Float { title.light }

    mutating func select(_ view: View) {
        self.view = view
        // The photo camera starts from the picture on screen.
        if view != .photo { cut() }
    }

    /// Starts the current view afresh, after the boat was put somewhere else.
    mutating func cut() {
        look = .zero
        shot += 1
        chase = ChaseCamera()
        seated = SeatedCamera()
        bow = BowCamera()
        film.restart()
        if view == .title { title = TitleCamera() }
    }

    mutating func next() {
        let index = View.riding.firstIndex(of: view) ?? -1
        select(View.riding[(index + 1) % View.riding.count])
    }

    mutating func turn(_ change: SIMD2<Float>) {
        guard change != .zero else { return }
        if view == .photo {
            photo.turn(change)
            return
        }
        look += change
        look.y = min(1.2, max(-1.1, look.y))
        if view == .seated { look.x = min(2.5, max(-2.5, look.x)) }
        idle = 0
    }

    mutating func recentre() { idle = 100 }

    mutating func update(_ dt: Float, kayak: Kayak, swell: Swell, lake: LakeSurvey) -> Eye {
        idle += dt
        // The view drifts back ahead once the player stops looking around and the boat is moving.
        if idle > 99 {
            look *= exp(-dt * 7)
        } else if idle > 3, view != .film {
            look *= exp(-dt * 0.9 * min(1, abs(kayak.speed)))
        }
        let subject = CameraSubject(kayak: kayak, swell: swell, lake: lake)
        let sway: Float = reduceMotion ? 0 : 1
        var eye: Eye
        switch view {
        case .chase: eye = chase.update(dt, subject, look: look, distance: distance, sway: sway)
        case .seated: eye = seated.update(dt, kayak, look: look)
        case .bow: eye = bow.update(dt, subject, look: look)
        case .film: eye = film.update(dt, subject, sway: sway, cut: &shot)
        case .photo: eye = photo.eye(subject)
        case .title: eye = title.update(dt, subject, still: reduceMotion, cut: &shot)
        }
        if view != .photo, view != .title { eye.fov = min(95, eye.fov * width) }
        eye.shot = shot
        return eye
    }
}

/// What the cameras look at, and the ground and water they must stay above.
struct CameraSubject {
    let kayak: Kayak
    let swell: Swell
    let lake: LakeSurvey

    /// Compass course of the boat in radians.
    var course: Float { atan2(kayak.forward.x, -kayak.forward.z) }

    static func direction(_ yaw: Float, _ pitch: Float) -> V3 {
        [sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)]
    }

    /// Lowest height a lens may have here.
    func floor(_ x: Float, _ z: Float, water: Float = 0.25, ground: Float = 0.6) -> Float {
        max(swell.surface(x, z).height + water, lake.height(x, z) + ground)
    }

    /// Lifts a view over banks that would stand between it and what it looks at.
    func clear(_ spot: V3, seeing aim: V3) -> V3 {
        var raised = spot
        raised.y = max(spot.y, floor(spot.x, spot.z))
        for share in [Float(0.25), 0.5, 0.75] {
            let ground = lake.height(mix(aim.x, spot.x, t: share), mix(aim.z, spot.z, t: share)) + 0.35
            raised.y = max(raised.y, aim.y + (ground - aim.y) / share)
        }
        return raised
    }
}

/// The small movements of a camera held by a person, as turns in radians.
struct Handheld {
    private var clock: Float = 0

    mutating func sway(_ dt: Float, amount: Float) -> SIMD3<Float> {
        clock += dt
        func drift(_ a: Float, _ b: Float, _ c: Float) -> Float {
            sin(clock * a) * 0.55 + sin(clock * b + 1.3) * 0.3 + sin(clock * c + 4.1) * 0.15
        }
        return SIMD3(drift(0.61, 1.37, 3.9), drift(0.73, 1.71, 4.6), drift(0.39, 0.97, 2.3)) * amount
    }

    static func apply(_ sway: SIMD3<Float>, to eye: inout Eye) {
        let right = normalize(cross(eye.forward, eye.up))
        let up = cross(right, eye.forward)
        eye.forward = normalize(eye.forward + right * sway.x + up * sway.y)
        eye.up = normalize(eye.up + right * sway.z)
    }
}
