import EngineCore
import Foundation
import simd

/// Films the trip by itself. A shot is tried against the course of the boat before it is used, and the next one is ready
/// before the cut. Cuts fall on a stroke, or on a bar while music plays.
struct FilmCamera {
    /// Bars of the piece that plays: how long one is, and how long until the next begins.
    struct Beat {
        let bar, left: Float
    }

    /// Set to film one kind of shot over and over, for a capture.
    var only: FilmShot.Kind?
    private(set) var shot: FilmShot?
    private var next: FilmShot?
    private var past: [FilmShot.Kind] = []
    private var bearing: Float = 0
    private var age: Float = 0
    private var length: Float = 0
    private var lost: Float = 0
    private var strokes = 0
    private var waited: Float = 0
    private var tries = 0
    private var line: Float = 1
    private var footing = Footing()
    private var sense = CourseSense()
    private var pace = Glide(SIMD2<Float>.zero)
    private var aim: Glide<V3>?
    private var focus: Glide<SIMD2<Float>>?
    private var hand = Handheld()
    private var spare = ChaseCamera()
    private var seed = Seed(value: 4021)

    /// Starts over, after the boat was put somewhere else.
    mutating func restart() {
        shot = nil
        next = nil
        sense = CourseSense()
    }

    mutating func update(_ dt: Float, _ subject: CameraSubject, beat: Beat?, sway: Float, cut: inout Int) -> Eye {
        let boat = watch(dt, subject)
        age += dt
        if let shot {
            if next == nil, age > length - 2 { next = attempt(subject, boat.after(max(0, length - age))) }
            if isOver(shot, dt, subject, boat, beat) { change(subject, boat, beat, &cut) }
        } else {
            change(subject, boat, beat, &cut)
        }
        guard let shot else { return spare.update(dt, subject, look: .zero, distance: 8, sway: sway) }
        return film(shot, dt, subject, boat, sway)
    }

    /// The boat as a cameraman follows it, without the surge of single strokes.
    private mutating func watch(_ dt: Float, _ subject: CameraSubject) -> Mark {
        let (course, turning) = sense.update(dt, subject.course, speed: 4)
        let now = SIMD2(max(0, subject.kayak.speed), turning)
        if shot == nil { pace = Glide(now) } else { pace.pull(to: now, speed: 1.5, dt) }
        let place = subject.kayak.position
        return Mark(
            place: V3(place.x, place.y * 0.3, place.z), course: course, speed: pace.value.x, turning: pace.value.y)
    }

    // MARK: Operating

    private mutating func film(
        _ shot: FilmShot, _ dt: Float, _ subject: CameraSubject, _ boat: Mark, _ sway: Float
    ) -> Eye {
        let framing = shot.framing(age, boat)
        // A tripod stands where it was put. Leaves around it would only push it to and fro.
        let place = shot.grip == .tripod ? framing.place : footing.move(dt, to: framing.place, subject)
        // The operator follows a moment late, more so with a heavy long lens.
        var aim = self.aim ?? Glide(framing.aim)
        aim.pull(to: framing.aim, speed: shot.grip == .gimbal ? 9 : 5, dt)
        self.aim = aim
        // The focus puller works in steps of closeness, as the ring does.
        let ring = SIMD2(1 / max(0.4, distance(framing.focus, place)), 0)
        var focus = self.focus ?? Glide(ring)
        focus.pull(to: ring, speed: 7, dt)
        self.focus = focus
        let forward = normalize(aim.value - place)
        var eye = Eye(
            position: place, forward: forward, up: framing.top, fov: LensSettings.angle(framing.millimetres))
        eye.lens = LensSettings(focus: 1 / max(0.002, focus.value.x), aperture: framing.aperture)
        Handheld.apply(hand.sway(dt, amount: shot.grip.drift * sway * min(1, 40 / framing.millimetres)), to: &eye)
        return eye
    }

    // MARK: Cutting

    private mutating func isOver(
        _ shot: FilmShot, _ dt: Float, _ subject: CameraSubject, _ boat: Mark, _ beat: Beat?
    ) -> Bool {
        let framing = shot.framing(age, boat)
        let target = shot.subject?(boat) ?? boat.chest
        let way = normalize(framing.aim - framing.place)
        let half = LensSettings.angle(framing.millimetres) * 0.75 * .pi / 180
        let framed = dot(normalize(target - framing.place), way) > cos(half)
        let shown = shot.subject != nil || framed && subject.around.sees(framing.place, target)
        lost = shown ? 0 : lost + dt
        if shot.passing, age > 2, !framed { return lost > 0.45 }
        if lost > 1.1, age > 1.5 { return true }
        // World and camera part ways when something moves in between.
        if age > 1.5, subject.around.clearance(framing.place) < 0.1 { return true }
        let stroke = subject.kayak.paddler.strokes
        defer { strokes = stroke }
        guard age >= length else { return false }
        waited += dt
        if let beat { return beat.left < dt || beat.left > beat.bar - dt * 1.5 || waited > beat.bar + 0.2 }
        return stroke != strokes || waited > 1.4
    }

    private mutating func change(_ subject: CameraSubject, _ boat: Mark, _ beat: Beat?, _ cut: inout Int) {
        var chosen = next.flatMap { isGood($0, subject, boat, from: 0) ? $0 : nil }
        for _ in 0..<(shot == nil && tries > 40 ? 1 : 40) where chosen == nil { chosen = attempt(subject, boat) }
        // With no place for any camera the boat is followed from behind.
        if chosen == nil, shot == nil { return }
        shot = chosen
        next = nil
        tries = 0
        (age, lost, waited) = (0, 0, 0)
        footing = Footing()
        (aim, focus) = (nil, nil)
        spare = ChaseCamera()
        cut += 1
        guard let chosen else { return }
        past = [chosen.kind] + past.prefix(5)
        if chosen.side != 0 { line = chosen.side } else { line = seed.next() < 0.5 ? 1 : -1 }
        bearing = Self.bearing(chosen, boat)
        length = Self.length(chosen, beat)
    }

    /// Whole bars while music plays. The cut waits for the last of them.
    private static func length(_ shot: FilmShot, _ beat: Beat?) -> Float {
        guard let beat, !shot.passing else { return shot.seconds }
        let bars = max(1, ((shot.seconds - beat.left) / beat.bar).rounded())
        return max(3.5, beat.left + bars * beat.bar - 0.05)
    }

    // MARK: Choosing

    /// One try at one shot. Kinds not seen for long come first, then rare ones.
    private mutating func attempt(_ subject: CameraSubject, _ boat: Mark) -> FilmShot? {
        let rare: [FilmShot.Kind] = [.steamer, .falls]
        let kinds = FilmShot.Kind.allCases.filter { !past.prefix(3).contains($0) }
            .map { kind -> (FilmShot.Kind, Float) in
                let since = past.firstIndex(of: kind).map(Float.init) ?? 7
                // A film begins with where it is.
                let opens: Float = past.isEmpty && (kind == .crane || kind == .drone || kind == .bank) ? 5 : 0
                return (kind, since + opens + (rare.contains(kind) && since > 5 ? 9 : 0) + seed.next() * 5)
            }
            .sorted { $0.1 > $1.1 }
        let kind = only ?? kinds[tries / 2 % kinds.count].0
        tries += 1
        let book = ShotBook(subject: subject, boat: boat, side: line)
        guard let shot = book.shot(kind, &seed), isGood(shot, subject, boat, from: 0) else { return nil }
        return shot
    }

    /// The compass bearing from the boat to the camera when the shot begins.
    private static func bearing(_ shot: FilmShot, _ boat: Mark) -> Float {
        let way = shot.framing(0, boat).place - boat.place
        return atan2(way.x, -way.z)
    }

    /// Plays the shot in thought: the camera stays in free air, the boat stays in sight, and it is no repeat.
    private func isGood(_ shot: FilmShot, _ subject: CameraSubject, _ boat: Mark, from: Float) -> Bool {
        if let last = self.shot, only == nil {
            let turned = abs(angleDelta(Self.bearing(shot, boat) - bearing))
            // Two shots of one size from nearly one place look like a mistake.
            if last.size == shot.size, turned < 0.6 { return false }
        }
        let count = 9
        var seen: Float = 0
        for step in 0..<count {
            let age = shot.seconds * (shot.passing ? 0.68 : 1) * Float(step) / Float(count - 1)
            let then = boat.after(age)
            let framing = shot.framing(age, then)
            let floor = subject.lake.height(framing.place.x, framing.place.z) + 0.3
            guard framing.place.y > floor, subject.around.clearance(framing.place) > 0.45 else {
                return false
            }
            let target = shot.subject?(then) ?? then.chest
            if shot.subject != nil || subject.around.sees(framing.place, target) { seen += 1 / Float(count) }
        }
        return seen >= shot.seen - 0.05
    }
}
