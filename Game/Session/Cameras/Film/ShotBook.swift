import EngineCore
import Foundation
import simd

/// The shots the crew knows. Each function sets one up for a boat as it will be when the cut comes, or gives up when the
/// place does not offer it. Lenses and stops are ones a crew would carry.
struct ShotBook {
    let subject: CameraSubject
    let boat: Mark
    /// The side of the boat to stay on, 1 for the right.
    let side: Float

    func shot(_ kind: FilmShot.Kind, _ seed: inout Seed) -> FilmShot? {
        switch kind {
        case .dolly: dolly(&seed)
        case .crane: crane(&seed)
        case .bank: bank(&seed)
        case .drone: drone(&seed)
        case .steamer: steamer(&seed)
        case .falls: falls(&seed)
        case .lockedOff: lockedOff(&seed)
        case .portrait: portrait(&seed)
        case .lead: lead(&seed)
        case .overhead: overhead(&seed)
        }
    }

    /// Slides along the hull a hand above the water, from behind the stern past the blade to the foredeck, or back.
    private func dolly(_ seed: inout Seed) -> FilmShot? {
        let seconds = 7 + seed.next() * 3
        let forward = seed.next() < 0.65
        let out = 2.25 + seed.next() * 0.5
        let side = side
        return FilmShot(kind: .dolly, size: .close, grip: .gimbal, seconds: seconds, side: side) { age, boat in
            let share = ease(age / (seconds + 1))
            let along = mix(-3.3, 1.6, t: forward ? share : 1 - share)
            let place = boat.place + boat.ahead * along + boat.right * (side * out) + V3(0, 0.34, 0)
            let aim = boat.place + boat.ahead * (0.35 - along * 0.18) + V3(0, 0.42, 0)
            return Framing(place: place, aim: aim, focus: aim, millimetres: 28, aperture: 2.8)
        }
    }

    /// Starts low behind the boat and rises until the lake and its mountains fill the frame.
    private func crane(_ seed: inout Seed) -> FilmShot? {
        guard let view = openView(&seed) else { return nil }
        let seconds = 10 + seed.next() * 3
        let ahead = CameraSubject.direction(view, 0)
        return FilmShot(kind: .crane, size: .wide, grip: .gimbal, seconds: seconds) { age, boat in
            let rise = ease(age / (seconds + 0.5))
            let place = boat.place - ahead * mix(5.2, 19, t: rise) + V3(0, mix(0.8, 8.5, t: rise * rise), 0)
            let near = boat.chest + ahead * 1.5
            let far = boat.place + ahead * 70 - V3(0, 3, 0)
            let way = simd_mix(normalize(near - place), normalize(far - place), V3(repeating: ease(rise * 1.1)))
            return Framing(place: place, aim: place + way * 20, focus: boat.chest, millimetres: 26, aperture: 5.6)
        }
    }

    /// A long lens on the bank, with leaves in front of it where there are any.
    private func bank(_ seed: inout Seed) -> FilmShot? {
        let seconds = 8 + seed.next() * 4
        let middle = boat.after(seconds / 2)
        var best: (place: V3, leaf: Float)?
        for _ in 0..<12 {
            let way = CameraSubject.direction(middle.course + side * (0.5 + seed.next() * 2.1), 0)
            // The first ground that way where a tripod can stand, if only in the shallows.
            guard
                let edge = stride(from: Float(14), through: 170, by: 2).first(where: {
                    let spot = middle.place + way * $0
                    return subject.lake.height(spot.x, spot.z) > -0.5
                })
            else { continue }
            for step in 0..<5 {
                var spot = middle.place + way * (edge + Float(step) * 1.3 - 2.4)
                spot.y = max(0, subject.lake.height(spot.x, spot.z)) + 1.3
                guard spot.y < 7, subject.around.clearance(spot) > 0.45 else { continue }
                guard subject.around.sees(spot, middle.chest) else { continue }
                let leaf = leaves(from: spot, to: middle.chest)
                if best == nil || leaf > best?.leaf ?? 0 { best = (spot, leaf) }
            }
        }
        guard let best else { return nil }
        let far = distance(best.place, middle.chest)
        // Long enough that the hull fills a good third of the frame.
        let millimetres =
            [70, 85, 100, 135, 200, 300, 400].min { abs($0 - far * 3.4) < abs($1 - far * 3.4) } ?? 100
        let framed = best.leaf > 0.3
        return FilmShot(
            kind: .bank, size: .medium, grip: .tripod, seconds: seconds, side: side, seen: framed ? 0.7 : 0.9
        ) { age, boat in
            // With leaves in frame the focus puller finds them first, then the boat.
            let pull = framed ? ease((age - 0.9) / 1.5) : 1
            let near = best.place + normalize(boat.chest - best.place) * 2.2
            return Framing(
                place: best.place, aim: boat.chest + V3(0, 0.15, 0),
                focus: pull < 1 ? simd_mix(near, boat.chest, V3(repeating: pull * pull * pull)) : boat.chest,
                millimetres: millimetres, aperture: millimetres > 200 ? 4 : 2.8)
        }
    }

    /// How well leaves close to the lens would frame the view: 0 none, 1 just beside the line to the boat.
    private func leaves(from spot: V3, to aim: V3) -> Float {
        let way = normalize(aim - spot)
        let near = [Float(1.2), 2, 3, 4.5].map { subject.around.clearance(spot + way * $0) / $0 }.min() ?? 1
        return near < 0.02 ? 0 : 1 - simd_smoothstep(0.05, 0.3, near)
    }

    /// Circles slowly, high enough to see the wake.
    private func drone(_ seed: inout Seed) -> FilmShot? {
        let seconds = 9 + seed.next() * 4
        let radius = 17 + seed.next() * 8
        let height = 3.5 + seed.next() * 4.5
        let start = boat.course + .pi + side * (0.4 + seed.next() * 1.2)
        let pace: Float = 0.075 * (seed.next() < 0.5 ? 1 : -1)
        return FilmShot(kind: .drone, size: .wide, grip: .gimbal, seconds: seconds, side: 0) { age, boat in
            let way = CameraSubject.direction(start + pace * age, 0)
            let place = boat.place + way * (radius - age * 0.25) + V3(0, height + age * 0.12, 0)
            return Framing(
                place: place, aim: boat.place - way * 24 + V3(0, 0.8, 0), focus: boat.chest, millimetres: 35,
                aperture: 4)
        }
    }

    /// Runs with the steamer, her wheel in front, the kayak beyond when it is there.
    private func steamer(_ seed: inout Seed) -> FilmShot? {
        let ship = subject.steamer
        let to = V3(ship.place.x, 0, ship.place.y) - boat.place
        guard ship.speed > 2.5, length(to) < 330, length(to) > 30 else { return nil }
        let right = V3(-ship.ahead.y, 0, ship.ahead.x)
        // From the kayak's side of her, so that nobody crosses to the far one.
        let side: Float = dot(-to, right) > 0 ? 1 : -1
        let seconds = 9 + seed.next() * 3
        let from = V3(ship.place.x, 0, ship.place.y)
        let ahead = V3(ship.ahead.x, 0, ship.ahead.y)
        let pace = ship.speed
        let out = 30 + seed.next() * 9
        let middle: (Float) -> V3 = { from + ahead * (pace * $0) }
        var shot = FilmShot(kind: .steamer, size: .wide, grip: .gimbal, seconds: seconds) { age, _ in
            let slide = mix(-30, 24, t: ease(age / (seconds + 1)))
            let place = middle(age) + ahead * slide + right * (side * out) + V3(0, 2.1, 0)
            let aim = middle(age) + ahead * (slide * 0.25) + V3(0, 3.8, 0)
            return Framing(place: place, aim: aim, focus: aim, millimetres: 28, aperture: 5.6)
        }
        shot.subject = { _ in from + V3(0, 3.4, 0) }
        return shot
    }

    /// The Giessbach: past the boat to its last fall, or up in the ravine from the foot of one of the high ones.
    private func falls(_ seed: inout Seed) -> FilmShot? {
        guard let mouth = subject.around.falls.last, distance(mouth, boat.place) < 450 else { return nil }
        return seed.next() < 0.5 ? lastFall(mouth, &seed) : highFall(&seed)
    }

    private func lastFall(_ mouth: V3, _ seed: inout Seed) -> FilmShot? {
        let height: Float = 13
        let away = normalize(V3(mouth.x - boat.place.x, 0, mouth.z - boat.place.z))
        let far = distance(mouth, boat.place)
        guard far > 70, subject.around.sees(boat.chest, mouth + V3(0, height, 0)) else { return nil }
        // Long enough to bring the fall up behind the boat, which then needs room in front.
        let millimetres = min(135, max(35, far * 0.62))
        let back = 5 + millimetres * 0.13
        let aside = V3(-away.z, 0, away.x) * (side * back * 0.10)
        let seconds = 9 + seed.next() * 3
        return FilmShot(kind: .falls, size: .wide, grip: .gimbal, seconds: seconds, seen: 0.9) { age, boat in
            let place = boat.place - away * back + aside * (1 - age * 0.06) + V3(0, 0.7 + age * 0.05, 0)
            let start = normalize(boat.chest - place)
            let end = normalize(mouth + V3(0, height * 0.4, 0) - place)
            let way = normalize(simd_mix(start, end, V3(repeating: 0.35 + 0.5 * ease((age - 1.5) / 5))))
            // From the paddler to the white water, once.
            let focus = age < seconds * 0.55 ? boat.chest : mouth
            return Framing(
                place: place, aim: place + way * 30, focus: focus, millimetres: millimetres, aperture: 4)
        }
    }

    private func highFall(_ seed: inout Seed) -> FilmShot? {
        let line = subject.around.falls
        for _ in 0..<24 {
            let index = Int(seed.next() * Float(line.count))
            let spot = line[index] + V3(0, 2.4, 0)
            guard index > 40, spot.y < 280, subject.around.clearance(spot) > 1.5 else { continue }
            // The stream runs quietly up to the lens, so the fall stands well behind it.
            guard line[index - 16].y - line[index].y < 2.5 else { continue }
            let above = stride(from: max(0, index - 160), to: index, by: 3).map { line[$0] }
            let top = above.first {
                let rise = $0.y - spot.y
                // From right below, a fall is a wall of foam without a shape.
                return rise > 20 && rise < distance($0, spot) * 0.55 && distance($0, spot) < 90
                    && subject.around.sees(spot, $0 + V3(0, 1.5, 0))
            }
            if let top, top.y - spot.y < 48 { return highFall(from: spot, to: top, &seed) }
        }
        return nil
    }

    private func highFall(from spot: V3, to top: V3, _ seed: inout Seed) -> FilmShot {
        let rise = top.y - spot.y
        let upstream = normalize(V3(top.x - spot.x, 0, top.z - spot.z))
        let foot = V3(top.x, spot.y + rise * 0.25, top.z)
        let seconds = 8 + seed.next() * 3
        var shot = FilmShot(kind: .falls, size: .wide, grip: .gimbal, seconds: seconds) { age, _ in
            let share = ease(age / (seconds + 1))
            let place = spot + V3(0, share * 2.6, 0) + upstream * (share * 2)
            let aim = simd_mix(foot, top - V3(0, rise * 0.22, 0), V3(repeating: share))
            return Framing(place: place, aim: aim, focus: top, millimetres: 28, aperture: 5.6)
        }
        shot.subject = { _ in top }
        return shot
    }

    /// Nobody touches the camera. The kayak comes, passes close and is gone.
    private func lockedOff(_ seed: inout Seed) -> FilmShot? {
        guard boat.speed > 0.9, abs(boat.turning) < 0.12 else { return nil }
        let seconds = 7 + seed.next() * 2
        let out = 2.1 + seed.next() * 1.1
        let pass = boat.after(seconds - 1)
        let place = pass.place + boat.right * (side * out) + V3(0, 0.36, 0)
        let aim = boat.after(seconds * 0.45).chest - V3(0, 0.05, 0)
        let millimetres: Float = 35
        return FilmShot(
            kind: .lockedOff, size: .medium, grip: .tripod, seconds: seconds + 3, side: side, passing: true
        ) { _, boat in
            Framing(place: place, aim: aim, focus: boat.chest, millimetres: millimetres, aperture: 2)
        }
    }

    /// The paddler through a portrait lens from a second boat.
    private func portrait(_ seed: inout Seed) -> FilmShot? {
        let seconds = 6 + seed.next() * 3
        let angle = 0.6 + seed.next() * 0.7
        let far = 6.5 + seed.next() * 1.5
        let side = side
        return FilmShot(kind: .portrait, size: .close, grip: .hand, seconds: seconds, side: side) { age, boat in
            let way = CameraSubject.direction(boat.course + side * (angle + age * 0.03), 0)
            let place = boat.place + way * far + V3(0, 0.95, 0)
            let aim = boat.place + V3(0, 0.62, 0) + boat.ahead * 0.25
            return Framing(
                place: place, aim: aim, focus: boat.place + V3(0, 0.75, 0), millimetres: 85, aperture: 2)
        }
    }

    /// Goes ahead of the bow and lets the boat come up to the lens.
    private func lead(_ seed: inout Seed) -> FilmShot? {
        let seconds = 7 + seed.next() * 3
        let off = side * (0.12 + seed.next() * 0.2)
        return FilmShot(kind: .lead, size: .medium, grip: .gimbal, seconds: seconds) { age, boat in
            let way = CameraSubject.direction(boat.course + off, 0)
            let place = boat.place + way * (15 - age * 0.55) + V3(0, 0.5, 0)
            return Framing(
                place: place, aim: boat.place + V3(0, 0.72, 0), focus: boat.chest + boat.ahead * 0.5,
                millimetres: 100,
                aperture: 2.8)
        }
    }

    /// Straight down on the hull and its wake.
    private func overhead(_ seed: inout Seed) -> FilmShot? {
        let seconds = 7 + seed.next() * 3
        let turn = boat.course + side * (0.6 + seed.next() * 0.5)
        let pace = side * -0.03
        return FilmShot(kind: .overhead, size: .wide, grip: .gimbal, seconds: seconds) { age, boat in
            let aim = boat.place - boat.ahead * 1.2
            return Framing(
                place: aim + V3(0, 11 + age * 0.45, 0), aim: aim, focus: boat.chest, millimetres: 35, aperture: 4,
                top: CameraSubject.direction(turn + pace * age, 0))
        }
    }

    /// The bearing with the longest water and the highest mountains behind it.
    private func openView(_ seed: inout Seed) -> Float? {
        let lake = subject.lake
        var best: (bearing: Float, worth: Float)?
        for step in 0..<16 {
            let bearing = (Float(step) + seed.next() * 0.5) / 16 * 2 * .pi
            let way = CameraSubject.direction(bearing, 0)
            func height(_ far: Float) -> Float {
                let spot = boat.place + way * far
                return lake.height(spot.x, spot.z)
            }
            guard height(60) < 0, height(-20) < 0 else { continue }
            let water = stride(from: Float(150), through: 3500, by: 150).first { height($0) > 0 } ?? 3500
            let slope = stride(from: Float(500), through: 9000, by: 500).map { height($0) / $0 }.max() ?? 0
            let worth = water / 3500 + min(0.35, slope) * 2 + seed.next() * 0.3
            if best == nil || worth > best?.worth ?? 0 { best = (bearing, worth) }
        }
        return best?.bearing
    }
}
