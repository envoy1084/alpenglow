import EngineCore
import Foundation
import simd

/// Boats, buoys and the bathing raft at their moorings. Columns of water lift them, lines and chains hold them.
final class Moorings {
    struct Hull {
        /// Half length, half width, draft and height above the water.
        let long, wide, draft, freeboard: Float
        let mass: Float
        /// Above water, as seen by the wind.
        let windage: Float

        static let known: [String: Hull] = [
            "RowLake": Hull(long: 2.1, wide: 0.66, draft: 0.14, freeboard: 0.42, mass: 130, windage: 1.1),
            "RowLakeCovered": Hull(long: 2.1, wide: 0.68, draft: 0.14, freeboard: 0.55, mass: 135, windage: 1.6),
            "RowClassic": Hull(long: 2.35, wide: 0.70, draft: 0.14, freeboard: 0.44, mass: 145, windage: 1.2),
            "MotorBoat": Hull(long: 2.8, wide: 1.02, draft: 0.28, freeboard: 1.0, mass: 780, windage: 4.0),
            "SailingDinghy": Hull(long: 2.4, wide: 0.85, draft: 0.18, freeboard: 0.6, mass: 190, windage: 2.6),
            "FishingBoat": Hull(long: 3.7, wide: 1.04, draft: 0.20, freeboard: 0.75, mass: 900, windage: 4.2),
            "BathingRaft": Hull(long: 1.8, wide: 1.8, draft: 0.25, freeboard: 0.48, mass: 620, windage: 1.0),
            "BuoyYellow": Hull(long: 0.29, wide: 0.29, draft: 0.18, freeboard: 0.42, mass: 14, windage: 0.15),
            "BuoyMooring": Hull(long: 0.24, wide: 0.24, draft: 0.28, freeboard: 0.35, mass: 16, windage: 0.12),
        ]
        var round: Bool { long < 0.5 }
        /// Fixing points for lines, forward and aft.
        var chocks: [V3] { [V3(0, freeboard * 0.85, -long * 0.94), V3(0, freeboard * 0.75, long * 0.94)] }
    }

    struct Body {
        let model: String
        let hull: Hull
        var position: V3
        var attitude: simd_quatf
        var velocity = V3.zero
        /// About its own axes.
        var spin = V3.zero
        /// Where a chain or fenders and springs keep it.
        let home: SIMD2<Float>
        let heading: Float
        let hold: Hold

        func point(_ local: V3) -> V3 { position + attitude.act(local) }
        func velocity(at local: V3) -> V3 { velocity + attitude.act(cross(spin, local)) }

        mutating func push(_ force: V3, at local: V3, for dt: Float) {
            velocity += force / hull.mass * dt
            let turn = hull.round ? V3(repeating: hull.mass * 0.04) : hull.inertia
            spin += cross(local, attitude.inverse.act(force)) / turn * dt
        }
    }

    enum Hold { case chain, berth, line }

    /// A rope from a boat to a buoy or to something ashore.
    struct Line {
        enum End {
            case shore(V3)
            case body(Int, V3)
        }
        let body: Int
        let local: V3
        let end: End
        let length: Float
    }

    private struct Place: Decodable {
        let model: String
        let at: [Float]
        let heading: Float
        var buoy, chain: Bool?
    }

    private(set) var bodies: [Body] = []
    private(set) var lines: [Line] = []
    let boathouse = Boathouse()
    private let standing: [Obstacle]
    private let rocks: ShoreRocks
    /// Whatever the kayak could reach before the next step.
    private var near: [Obstacle] = []
    private var tick = 0

    /// The kayak running into something after half a second of open water.
    struct Knock {
        let count: Int
        let place: V3
        let speed: Float
        let rock: Bool
    }
    private(set) var knock: Knock?
    private var clearFor: Float = 1

    /// What the kayak did to another small boat. They sail on their own, so this only carries the push there.
    struct Shove {
        let boat: Int
        let impulse, place: V3
    }
    private var shoves: [Shove] = []

    func takeShoves() -> [Shove] {
        defer { shoves.removeAll(keepingCapacity: true) }
        return shoves
    }

    init(_ assets: URL) throws {
        standing = try Obstacle.standing(assets) + Boathouse.structure
        rocks = try ShoreRocks(assets: assets)
        let file = assets.appendingPathComponent("Moorings/afloat.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        for place in try JSONDecoder().decode([Place].self, from: Data(contentsOf: file)) {
            guard let hull = Hull.known[place.model] else {
                throw BuildError.resource("\(place.model) in afloat.json has no hull.")
            }
            let index = bodies.count
            let at = SIMD2(place.at[0], place.at[1])
            let turn = place.heading * .pi / 180
            let hold: Hold = place.buoy == true ? .line : place.chain == true ? .chain : .berth
            add(place.model, hull, at, turn, hold)
            if hold == .line, let buoy = Hull.known["BuoyMooring"] {
                let ahead = at + SIMD2(sin(turn), -cos(turn)) * (hull.long + 2.3)
                add("BuoyMooring", buoy, ahead, 0, .chain)
                lines.append(
                    Line(body: index, local: hull.chocks[0], end: .body(index + 1, V3(0, 0.44, 0)), length: 2.45))
            } else if hold == .berth {
                for chock in hull.chocks { tie(index, chock) }
            }
        }
    }

    private func add(_ model: String, _ hull: Hull, _ at: SIMD2<Float>, _ heading: Float, _ hold: Hold) {
        bodies.append(
            Body(
                model: model, hull: hull, position: V3(at.x, 0, at.y),
                attitude: simd_quatf(angle: -heading, axis: [0, 1, 0]), home: at, heading: heading, hold: hold))
    }

    /// Make a line fast to the nearest deck or post in reach.
    private func tie(_ index: Int, _ chock: V3) {
        let from = bodies[index].point(chock)
        let flat = SIMD2(from.x, from.z)
        let options = standing.compactMap { box -> (V3, Float)? in
            let top = box.position.y + box.halfExtents.y
            guard top > 0.3, top < 2.2 else { return nil }
            let edge = box.nearest(flat)
            let inward = edge.point - edge.away * min(0.12, min(box.halfExtents.x, box.halfExtents.z))
            return edge.distance < 3.6 ? (V3(inward.x, min(top + 0.05, 1.3), inward.y), edge.distance) : nil
        }
        guard let end = options.min(by: { $0.1 < $1.1 })?.0 else { return }
        lines.append(Line(body: index, local: chock, end: .shore(end), length: distance(from, end) * 1.07 + 0.08))
    }

    /// Called at the kayak's rate. Boats are slower, so they move on every fourth step.
    func update(
        _ dt: Float, swell: Swell, weather: Weather, steamer: Steamer, crowd: Crowd, kayak: V3
    ) {
        tick += 1
        guard tick % 4 == 0 else { return }
        let step = dt * 4
        for index in bodies.indices { float(&bodies[index], step, swell, weather) }
        for line in lines { pull(line, step) }
        for index in bodies.indices { bodies[index].move(step) }
        let here = SIMD2(kayak.x, kayak.z)
        let others = crowd.afloat.flatMap { crowd.boats[$0].obstacles(body: bodies.count + $0) }
        near = (standing + boathouse.leaves + steamer.obstacles + bodies.indices.flatMap(boxes) + others).filter {
            distance(SIMD2($0.position.x, $0.position.z), here) < $0.reach + 3.2
        }
        near += rocks.obstacles(near: kayak, within: 3.2)
    }

    /// What breaks the surface within `reach` metres and throws waves back.
    func standing(near place: V3, within reach: Float) -> [Obstacle] {
        let here = SIMD2(place.x, place.z)
        return (standing + bodies.indices.flatMap(boxes)).filter {
            abs($0.position.y) < $0.halfExtents.y
                && distance(SIMD2($0.position.x, $0.position.z), here) < $0.reach + reach
        } + rocks.obstacles(near: place, within: reach).filter { abs($0.position.y) < $0.halfExtents.y }
    }

    private func float(_ body: inout Body, _ dt: Float, _ swell: Swell, _ weather: Weather) {
        let hull = body.hull
        let area = 4 * hull.long * hull.wide * (hull.round ? 0.785 : 0.72)
        let spots: [V3] =
            hull.round
            ? [.zero]
            : [-0.62, 0, 0.62].flatMap { z in [-0.52, 0.52].map { x in V3(x * hull.wide, 0, z * hull.long) } }
        let share = area / Float(spots.count)
        let stiff = share * 1000 * 9.81
        // The water it moves along makes it about twice as heavy when it heaves.
        let damping = 0.75 * sqrt(stiff * hull.mass / Float(spots.count))
        var flow = V3.zero
        var slope = SIMD2<Float>.zero
        for spot in spots {
            let place = body.point(spot)
            let water = swell.surface(place.x, place.z)
            let rise = min(hull.freeboard, max(-hull.draft, water.height - place.y))
            let relative = water.flow.y - body.velocity(at: spot).y
            body.push(V3(0, (stiff * rise + damping * relative) * 0.5, 0), at: spot, for: dt)
            flow += water.flow / Float(spots.count)
            slope += water.slope / Float(spots.count)
        }
        body.push(V3(-slope.x, 0, -slope.y) * hull.mass * 9.81, at: .zero, for: dt)

        // Water slips past easily end on and hardly at all from the side.
        let past = body.attitude.inverse.act(V3(flow.x - body.velocity.x, 0, flow.z - body.velocity.z))
        let side = hull.long * hull.draft * 1000
        let end = hull.wide * hull.draft * 1000
        let blunt: Float = hull.round ? 0.6 : 0.12
        let drag = V3(past.x * (side * (0.25 + abs(past.x))), 0, past.z * (end * blunt * (0.3 + abs(past.z))))
        body.push(body.attitude.act(drag), at: .zero, for: dt)
        let wind = weather.windDirection * weather.windSpeed * 0.65 - SIMD2(body.velocity.x, body.velocity.z)
        let blow = wind * length(wind) * 0.6 * hull.windage
        // Most boats catch more wind forward, so they lie to their buoys.
        body.push(V3(blow.x, 0, blow.y), at: V3(0, 0, hull.long * 0.08), for: dt)

        body.spin *= exp(-dt * V3(1.2, hull.round ? 0.8 : 0.55, 1.4))
        if hull.round {
            let up = body.attitude.inverse.act([slope.x * -0.7, 1, slope.y * -0.7])
            body.spin += cross([0, 1, 0], up) * 40 * dt
        }
        hold(&body, dt)
    }

    private func hold(_ body: inout Body, _ dt: Float) {
        guard body.hold != .line else { return }
        let off = body.home - SIMD2(body.position.x, body.position.z)
        let far = length(off)
        let free: Float = body.hold == .chain ? 0.5 : 0.12
        if far > free {
            let stiff = body.hull.mass * (body.hold == .chain ? 0.9 : 3)
            let force =
                off / far * (far - free) * stiff - SIMD2(body.velocity.x, body.velocity.z) * body.hull.mass * 0.4
            body.push(V3(force.x, 0, force.y), at: .zero, for: dt)
        }
        if body.hold == .berth {
            let way = body.attitude.act([0, 0, -1])
            let turn = body.heading - atan2(way.x, -way.z)
            body.spin.y -= (atan2(sin(turn), cos(turn)) * 2.5 + body.spin.y * 0.8) * dt
        }
    }

    func ends(_ line: Line) -> (from: V3, to: V3) {
        let from = bodies[line.body].point(line.local)
        switch line.end {
        case .shore(let place): return (from, place)
        case .body(let other, let local): return (from, bodies[other].point(local))
        }
    }

    private func pull(_ line: Line, _ dt: Float) {
        let (from, to) = ends(line)
        let span = distance(from, to)
        guard span > line.length else { return }
        let way = (to - from) / span
        var closing = dot(bodies[line.body].velocity(at: line.local), way)
        if case .body(let other, _) = line.end { closing -= dot(bodies[other].velocity, way) }
        let heft = bodies[line.body].hull.mass
        let force = way * max(0, (span - line.length) * heft * 9 - closing * heft * 1.5)
        bodies[line.body].push(force, at: line.local, for: dt)
        if case .body(let other, let local) = line.end {
            // The chain below takes most of the pull, so the buoy follows without jumping.
            bodies[other].push(
                -force * min(1, bodies[other].hull.mass * 6 / max(1, length(force))), at: local, for: dt)
        }
    }

    private func boxes(_ index: Int) -> [Obstacle] {
        let body = bodies[index]
        let hull = body.hull
        let way = body.attitude.act([0, 0, -1])
        let heading = atan2(way.x, -way.z)
        func box(_ z: Float, _ wide: Float, _ long: Float) -> Obstacle {
            let middle = body.point([0, (hull.freeboard - hull.draft) / 2, z])
            return Obstacle(
                position: middle, halfExtents: V3(wide, (hull.freeboard + hull.draft) / 2, long), heading: heading,
                velocity: body.velocity, mass: hull.mass, body: index)
        }
        if hull.round || hull.long == hull.wide { return [box(0, hull.wide * 0.9, hull.long * 0.9)] }
        return [
            box(hull.long * 0.2, hull.wide * 0.94, hull.long * 0.78),
            box(-hull.long * 0.70, hull.wide * 0.55, hull.long * 0.18),
            box(-hull.long * 0.92, hull.wide * 0.15, hull.long * 0.08),
        ]
    }

    private func note(_ touch: Contact.Touch, _ kayak: Kayak) {
        let place = kayak.point(touch.local)
        let other = near.first { $0.body != nil && $0.body == touch.body }?.velocity ?? .zero
        knock = Knock(
            count: (knock?.count ?? 0) + 1, place: place, speed: length(kayak.pointVelocity(touch.local) - other),
            rock: touch.body == nil && !rocks.obstacles(near: place, within: 0.4).isEmpty)
    }

    /// Where the kayak presses on something now. What it presses on is pushed back.
    func touches(_ kayak: Kayak, for dt: Float) -> [Contact.Touch] {
        let touches = Contact.touches(kayak, near)
        if let first = touches.first {
            if clearFor > 0.5 { note(first, kayak) }
            clearFor = 0
        } else {
            clearFor += dt
        }
        for touch in touches {
            guard let index = touch.body else { continue }
            guard index < bodies.count else {
                shoves.append(
                    Shove(boat: index - bodies.count, impulse: -touch.force * dt, place: kayak.point(touch.local)))
                continue
            }
            let local = bodies[index].attitude.inverse.act(kayak.point(touch.local) - bodies[index].position)
            bodies[index].push(-touch.force, at: local, for: dt)
        }
        return touches
    }
}

extension Moorings.Hull {
    fileprivate var inertia: V3 {
        // Pitch, yaw and roll, with the water that turns along.
        V3(long * long * 0.45, long * long * 0.42, wide * wide * 0.6) * mass
    }
}

extension Moorings.Body {
    fileprivate mutating func move(_ dt: Float) {
        position += velocity * dt
        let rate = length(spin)
        if rate > 1e-6 { attitude = (attitude * simd_quatf(angle: rate * dt, axis: spin / rate)).normalized }
    }
}
