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
    /// Lens shift in sensor heights.
    var shift = SIMD2<Float>.zero
    /// How a film camera's lens is set. Nil leaves it to the player.
    var lens: LensSettings?
    /// Changes when the view cuts, so nothing blends across the cut.
    var shot = 0
    /// Seen with the paddler's own eyes. They follow what moves close by, and they blink drops away.
    var naked = false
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
        case beside
        case menu
        case reel

        /// The ones the player steps through on the water.
        static let riding: [View] = [.seated, .chase, .bow, .beside, .film]
    }

    private(set) var view = View.chase
    /// Look offsets in radians: right and up.
    private(set) var look = SIMD2<Float>.zero
    private var idle: Float = 0
    private var shot = 0
    private var chase = ChaseCamera()
    private var seated = SeatedCamera()
    private var bow = BowCamera()
    private var beside = BesideCamera()
    var film = FilmCamera()
    private(set) var opening = OpeningCamera()
    private(set) var reel: ReelCamera?
    var photo = PhotoCamera()
    var menu = MenuCamera()

    /// Distance of the chase view, in metres.
    var distance: Float = 5.6 {
        didSet { distance = min(14, max(3.2, distance)) }
    }
    /// How the player likes the cameras.
    var taste = Settings.Cameras() {
        didSet { if taste.distance != oldValue.distance { distance = taste.distance } }
    }
    var reduceMotion = false
    /// The player holds the eyes on the deck.
    var glancing = false
    /// Radians to the right, so that a menu page beside the picture leaves the boat in sight.
    var aside: Float = 0
    /// Something worth seeing. The view of who rests leans towards it, a little.
    var lure: V3?
    private var drawn: Float = 0
    /// Radians the view leans at most.
    private static let lean: Float = 0.07

    /// The bars of the music, so that the film cuts with them. Nil in silence.
    var beat: FilmCamera.Beat?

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
        beside = BesideCamera()
        film.restart()
        if view == .title { opening = OpeningCamera() }
    }

    /// Leaves the opening for the seat it ended in. Nothing on screen changes.
    mutating func sitDown() {
        shot += opening.cuts
        view = .seated
    }

    /// Somebody takes the paddle before the opening is over. False while it is too early for that.
    mutating func hurryDown() -> Bool { opening.land() }

    /// Plays some shots in a row. The view stays on the last one.
    mutating func play(_ reel: Reel) {
        self.reel = ReelCamera(reduceMotion ? reel.still : reel)
        select(.reel)
    }

    /// Goes on with the reel. True when another shot begins.
    mutating func advanceReel(_ dt: Float) -> Bool {
        guard view == .reel, reel?.advance(dt) == true else { return false }
        shot += 1
        return true
    }

    mutating func next() {
        let index = View.riding.firstIndex(of: view) ?? -1
        select(View.riding[(index + 1) % View.riding.count])
    }

    mutating func turn(_ change: SIMD2<Float>) {
        guard change != .zero else { return }
        if view == .photo { return photo.turn(change) }
        if view == .menu { return menu.turn(change) }
        look += change
        look.y = min(1.2, max(-1.1, look.y))
        if view == .seated { look.x = min(2.5, max(-2.5, look.x)) }
        idle = 0
    }

    mutating func recentre() { idle = 100 }

    mutating func update(_ dt: Float, _ subject: CameraSubject) -> Eye {
        idle += dt
        // The view drifts back ahead once the player stops looking around and the boat is moving.
        if idle > 99 {
            look *= exp(-dt * 7)
        } else if taste.recentre > 0, idle > taste.recentre, view != .film {
            look *= exp(-dt * 0.9 * min(1, abs(subject.kayak.speed)))
        }
        let sway: Float = reduceMotion ? 0 : taste.shake
        drawn += (pull(subject) - drawn) * (1 - exp(-dt * 0.9))
        var eye: Eye
        switch view {
        case .chase:
            eye = chase.update(
                dt, subject, look: look, distance: distance, height: taste.height, stiffness: taste.stiffness,
                sway: sway)
        case .seated:
            eye =
                seated.update(
                    dt, subject, look: look + [drawn, 0], fov: taste.seatAngle, down: glancing, sway: sway)
        case .bow: eye = bow.update(dt, subject, look: look, sway: sway)
        case .beside:
            eye = beside.update(
                dt, subject, look: look, distance: distance, stiffness: taste.stiffness, sway: sway)
        case .film: eye = film.update(dt, subject, beat: beat, sway: sway, cut: &shot)
        case .photo: eye = photo.eye(subject)
        case .menu: eye = menu.update(dt, subject, still: reduceMotion)
        case .reel: eye = reel?.update(subject) ?? Eye(position: subject.eyes, forward: subject.kayak.forward)
        case .title:
            let seat = seated.update(
                dt, subject, look: .zero, fov: taste.seatAngle, down: false, sway: sway)
            opening.isStill = reduceMotion
            eye = opening.update(dt, subject, seat: widened(levelled(seat, subject), .seated))
        }
        if view == .seated || view == .bow { eye = levelled(eye, subject) }
        if ![.photo, .title, .film, .menu, .reel].contains(view) { eye = widened(eye, view) }
        if aside != 0, view != .menu {
            eye.forward = simd_quatf(angle: -aside, axis: eye.up).act(eye.forward)
        }
        eye.shot = shot + (view == .title ? opening.cuts : 0)
        return eye
    }

    /// Any look of the player's own ends it, and so does a stroke.
    private func pull(_ subject: CameraSubject) -> Float {
        guard let lure, view == .seated, !reduceMotion, idle > 2, abs(subject.kayak.speed) < 0.6 else { return 0 }
        let way = lure - subject.kayak.position
        let off = angleDelta(atan2(way.x, -way.z) - subject.course - look.x)
        return abs(off) < 1.2 ? min(Self.lean, max(-Self.lean, off * 0.3)) : 0
    }

    /// Turns the horizon level as far as the player asks. Past forty degrees the boat is going over, and it shows.
    private func levelled(_ eye: Eye, _ subject: CameraSubject) -> Eye {
        let share = taste.levelHorizon * (1 - simd_smoothstep(0.7, 1.4, abs(subject.kayak.heel)))
        guard share > 0 else { return eye }
        var eye = eye
        eye.up = normalize(mix(eye.up, V3(0, 1, 0), t: share))
        return eye
    }

    private func widened(_ eye: Eye, _ view: View) -> Eye {
        var eye = eye
        eye.fov = min(100, eye.fov * taste.width(view))
        return eye
    }
}
