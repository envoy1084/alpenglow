import EngineCore
import Foundation
import simd

/// Everybody else at the lake: on the steamer, the landings, benches and the raft, in the water and in small boats.
final class Crowd {
    enum Pose: String, Decodable { case stand, rail, sit, swim, angle, paddle, sup }

    /// What carries a person.
    enum Mount: Equatable {
        case ground
        case steamer
        case mooring(Int)
        case boat(Int)
    }

    private struct Entry: Decodable {
        let who: String
        let pose: Pose
        let at: [Float?]
        let heading: Float
        let on: String
        let shy: Float
        let hours: [Float]
        let lamp: V3?
    }

    struct Member {
        let figure: Int
        let pose: Pose
        let mount: Mount
        /// On what carries them, or in the world.
        let spot: V3
        let heading: Float
        /// 0 comes out in any weather, 1 only on the best of days.
        let shy: Float
        /// Between which hours of the day they are here.
        let hours: ClosedRange<Float>
        /// The lamp that lights them after dark, in the same axes as `spot`.
        let lamp: V3?
        let colors: [V4]
        let size: Float
        let phase: Float
        /// Where this one stands in the row of who stays when there are fewer, 0 to 1.
        let rank: Float
        var gaze = SIMD2<Float>.zero
        var wave: Float = 0
        var waving: Float = 0
        var untilWave: Float
        var shown = false
        var place = identity
        var bones: [Matrix] = []
        /// Things held or stood on: figure, and where in the person's own frame.
        var props: [Prop] = []
    }

    /// Held, worn or stood on. The second bone of a spray deck goes with the waist.
    struct Prop {
        let figure: Int
        let place: Matrix
        var waist: Matrix?
    }

    let file: CrowdFile
    private(set) var members: [Member] = []
    private(set) var boats: [SmallBoat] = SmallBoat.all
    /// Which of the boats are out today.
    private(set) var afloat: [Int] = []
    private let moorings: [String]
    private var time: Float = 0
    private var fresh = true
    private var company: Float = 1

    /// Beyond this nobody is drawn.
    static let range: Float = 900

    init(assets: URL, lake: LakeSurvey, moorings: Moorings) throws {
        file = try CrowdFile(assets.appendingPathComponent("Models/People.crowd"))
        self.moorings = moorings.bodies.map(\.model)
        let list = try JSONDecoder().decode(
            [Entry].self, from: Data(contentsOf: assets.appendingPathComponent("People/crowd.json")))
        var seed = Seed(value: 913)
        for entry in list {
            let mount: Mount
            switch entry.on {
            case "steamer": mount = .steamer
            case "ground", "deck", "seat", "water": mount = .ground
            default:
                guard let i = self.moorings.firstIndex(of: entry.on) else { continue }
                mount = .mooring(i)
            }
            let (x, z) = (entry.at[0] ?? 0, entry.at[2] ?? 0)
            add(
                entry.who, entry.pose, mount, V3(x, entry.at[1] ?? lake.height(x, z), z), entry.heading, entry.shy,
                entry.hours[0]...entry.hours[1], entry.lamp, &seed)
        }
        for (i, boat) in boats.enumerated() {
            add(boat.who, boat.stands ? .sup : .paddle, .boat(i), .zero, 0, boat.shy, boat.hours, nil, &seed)
        }
    }

    private func add(
        _ who: String, _ pose: Pose, _ mount: Mount, _ spot: V3, _ heading: Float, _ shy: Float,
        _ hours: ClosedRange<Float>, _ lamp: V3?, _ seed: inout Seed
    ) {
        guard let figure = file.head.figures.firstIndex(where: { $0.name == who }) else { return }
        members.append(
            Member(
                figure: figure, pose: pose, mount: mount, spot: spot, heading: heading * .pi / 180, shy: shy,
                hours: hours, lamp: lamp,
                colors: Wardrobe.colors(who, &seed), size: pose == .paddle ? 1 : 0.96 + seed.next() * 0.08,
                phase: seed.next() * 100,
                rank: (Float(members.count) * 0.618034).truncatingRemainder(dividingBy: 1),
                untilWave: seed.next() * 6))
    }

    func update(_ dt: Float, scene: Scene) {
        time += dt
        let weather = scene.weather
        // Few stay out in the rain or the wind.
        let fair = max(0.14, 1 - weather.rain * 1.6) * (1 - 0.6 * ease((weather.windSpeed - 7) / 8))
        for i in members.indices {
            members[i].place = place(members[i], scene) * scaling(members[i].size)
            let there = simd_make_float3(members[i].place.columns.3)
            let away = distance(there, scene.eye.position)
            let wanted =
                members[i].shy <= fair + 0.02 && members[i].hours.contains(weather.hour)
                && members[i].rank < scene.lakeRules.company
            // Nobody appears or vanishes in plain sight.
            if fresh || away > 300 || scene.lakeRules.company != company { members[i].shown = wanted }
            guard members[i].shown, away < Self.range else { continue }
            attend(
                &members[i], dt, to: scene.kayak.position + V3(0, 0.7, 0),
                away: distance(there, scene.kayak.position))
            strike(&members[i])
        }
        fresh = false
        company = scene.lakeRules.company
        afloat = members.compactMap { member in
            guard member.shown, case .boat(let i) = member.mount else { return nil }
            return i
        }
    }

    /// Called at the kayak's rate, so that hulls meet without jumps.
    func sail(_ dt: Float, scene: Scene) {
        for i in boats.indices { boats[i].update(dt, scene: scene, others: boats) }
    }

    /// The hulls of the boats that are out. `first` is the number of the first boat among all that float.
    func obstacles(first: Int) -> [Obstacle] { afloat.flatMap { boats[$0].obstacles(body: first + $0) } }

    func shove(_ boat: Int, _ impulse: V3, at place: V3) { boats[boat].shove(impulse, at: place) }

    /// The other boats' part in the waves around the player.
    func pushes(near place: V3) -> [WakeField.Push] {
        afloat.filter { distance(boats[$0].spot, SIMD2(place.x, place.z)) < WakeField.width / 2 }
            .flatMap { boats[$0].pushes }
    }

    private func place(_ member: Member, _ scene: Scene) -> Matrix {
        let own = translation(member.spot) * rotation(-member.heading, [0, 1, 0])
        switch member.mount {
        case .ground:
            guard member.pose == .swim else { return own }
            // Swimmers go round a small circle.
            let turn = (time + member.phase) * 0.12
            let x = member.spot.x + cos(turn) * 3.2
            let z = member.spot.z + sin(turn) * 3.2
            let level = scene.swell.surface(x, z).height
            return translation([x, level + member.spot.y, z]) * rotation(-turn + .pi, [0, 1, 0])
        case .steamer:
            let ship = scene.steamer
            return translation([ship.place.x, 0, ship.place.y]) * rotation(-ship.heading, [0, 1, 0]) * own
        case .mooring(let i):
            let body = scene.moorings.bodies[i]
            return translation(body.position) * Matrix(body.attitude) * own
        case .boat(let i):
            return boats[i].place
        }
    }

    /// Eyes on the kayak when it is close and ahead, and now and then a wave.
    private func attend(_ member: inout Member, _ dt: Float, to target: V3, away: Float) {
        let figure = file.head.figures[member.figure]
        let idle = SIMD2(
            sin(time * 0.31 + member.phase) * 0.35 + sin(time * 0.13 + member.phase * 2) * 0.3,
            sin(time * 0.21 + member.phase) * 0.06)
        var wanted = idle
        if away < 70 {
            let local = simd_make_float3(member.place.inverse * V4(target, 1)) - figure.eyes
            let turn = atan2(-local.x, -local.z)
            if abs(turn) < 1.9 {
                wanted = SIMD2(
                    max(-1.25, min(1.25, turn)), atan2(local.y, length(SIMD2(local.x, local.z))) * 0.8)
            }
            if away < 40, abs(turn) < 1.4 { member.untilWave -= dt }
        }
        member.gaze += (wanted - member.gaze) * (1 - exp(-dt * 3))
        if member.untilWave < 0 {
            member.waving = 2.6
            member.untilWave = 25 + member.phase * 0.5
        }
        member.waving = max(0, member.waving - dt)
        let friendly = member.pose == .stand || member.pose == .rail || member.pose == .sit
        member.wave +=
            ((member.waving > 0 && friendly && member.shy < 0.75 ? 1 : 0) - member.wave) * (1 - exp(-dt * 5))
    }

    private func strike(_ member: inout Member) {
        let figure = file.head.figures[member.figure]
        let clock = time + member.phase
        let s = figure.scale
        var trunk = Stance.Trunk()
        trunk.twist = member.gaze.x * 0.18
        trunk.bow = sin(clock * 1.5) * 0.010
        let gaze = SIMD2(member.gaze.x * 0.8, member.gaze.y)
        let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        let ankle = figure[.left, .foot]
        let arm =
            distance(figure[.left, .upper], figure[.left, .forearm])
            + distance(figure[.left, .forearm], figure[.left, .hand])
        member.props = []
        var stance: Stance
        switch member.pose {
        case .stand, .rail:
            // Weight moves from one leg to the other.
            let shift = sin(clock * 0.23) + 0.4 * sin(clock * 0.61)
            let hip = figure[.pelvis] + V3(shift * 0.030, -0.012 - 0.008 * abs(shift), 0) * s
            trunk.lean = -shift * 0.035
            trunk.bow += member.pose == .rail ? 0.20 : 0.02
            stance = Stance(figure, pelvis: hip, base: still, trunk: trunk, gaze: gaze)
            for side in Side.allCases {
                let foot = V3(side.sign * 0.115 * s, ankle.y, ankle.z - side.sign * 0.03)
                stance.plant(
                    side, foot, knee: [side.sign * 0.15, 0, -1],
                    flat: simd_quatf(angle: -side.sign * 0.12, axis: [0, 1, 0]))
                let shoulder = stance.shoulder(side)
                let goal =
                    member.pose == .rail
                    ? V3(side.sign * 0.26 * s, 1.13, -0.46 * s)
                    : shoulder + V3(side.sign * 0.17, -0.95, -0.05) * arm + V3(0, 0, sin(clock * 0.4 + side.sign))
                        * 0.012
                stance.reach(side, goal, elbow: [side.sign * 0.4, -0.2, 1])
            }
        case .sit, .angle:
            let hip = V3(0, 0.085 * s, 0)
            trunk.bow += member.pose == .angle ? 0.16 : -0.10
            stance = Stance(figure, pelvis: hip, base: still, trunk: trunk, gaze: gaze)
            for side in Side.allCases {
                let shin = distance(figure[side, .shin], figure[side, .foot])
                let foot = V3(side.sign * 0.12 * s, min(0.02, 0.10 - shin), -0.42 * s)
                stance.plant(side, foot, knee: [side.sign * 0.12, 0.9, -1], flat: still)
                let goal =
                    member.pose == .angle
                    ? V3(side.sign * 0.05 + 0.04, 0.30, side == .right ? -0.36 : -0.44) * s
                    : V3(side.sign * 0.13, 0.215, -0.33) * s
                stance.reach(side, goal, elbow: [side.sign * 0.8, -0.3, 0.6])
            }
            if member.pose == .angle {
                let tip = 0.38 + 0.02 * sin(clock * 0.7)
                member.props = [
                    Prop(
                        figure: prop("rod"),
                        place: translation(V3(0.04, 0.29, -0.42) * s) * rotation(tip, [1, 0, 0]))
                ]
            }
        case .swim: stance = swim(figure, clock, gaze)
        case .paddle:
            stance = paddle(figure, member, gaze)
            // The deck was made round a waist that faces ahead.
            let straight = seat(figure, twist: 0, gaze).bones[Figure.Trunk.spine.rawValue]
            member.props = [
                Prop(
                    figure: prop(figure.name + "-deck"), place: identity,
                    waist: stance.bones[Figure.Trunk.spine.rawValue] * straight.inverse)
            ]
        case .sup:
            stance = standUp(figure, member, gaze)
            member.props = [Prop(figure: prop("board"), place: identity)]
            if case .boat(let i) = member.mount {
                member.props.append(Prop(figure: prop("oar"), place: boats[i].oar))
            }
        }
        if member.wave > 0.02 {
            let shoulder = stance.shoulder(.right)
            let swing = sin(clock * 8.5) * 0.10
            let up = shoulder + V3(0.16 + swing, 0.44, -0.14) * s
            let low = shoulder + V3(0.10, -0.90 * arm, -0.12)
            stance.reach(.right, low + (up - low) * ease(member.wave), elbow: [1, -0.7, 0.1])
        }
        member.bones = stance.bones
    }

    private func prop(_ name: String) -> Int { file.head.figures.firstIndex { $0.name == name } ?? 0 }

    /// Breast stroke: the arms sweep out, the legs draw up and kick.
    private func swim(_ figure: Figure, _ clock: Float, _ gaze: SIMD2<Float>) -> Stance {
        let s = figure.scale
        let cycle = (clock * 0.42).truncatingRemainder(dividingBy: 1)
        let pull = sin(.pi * min(1, cycle / 0.55))
        let kick = cycle > 0.45 ? sin(.pi * (cycle - 0.45) / 0.55) : 0
        let flat = simd_quatf(angle: -1.15 + 0.16 * pull, axis: [1, 0, 0])
        var stance = Stance(
            figure, pelvis: V3(0, -0.34 + 0.05 * pull, 0.35) * s, base: flat, trunk: .init(bow: -0.25),
            gaze: SIMD2(gaze.x * 0.6, 0.75))
        for side in Side.allCases {
            let shoulder = stance.shoulder(side)
            let goal =
                shoulder + V3(side.sign * (-0.08 + 0.42 * pull), -0.10 - 0.14 * pull, -0.52 + 0.36 * pull) * s
            stance.reach(side, goal, elbow: [side.sign, 0.2, 0.3])
            let foot = V3(side.sign * (0.10 + 0.25 * kick), -0.58 + 0.10 * kick, 1.08 - 0.34 * kick) * s
            stance.plant(
                side, foot, knee: [side.sign * 0.8, -0.8, -0.2],
                flat: flat * simd_quatf(angle: -0.9, axis: [1, 0, 0]))
        }
        return stance
    }

    /// Sitting in a kayak. The numbers match Art/People/afloat.py.
    private func seat(_ figure: Figure, twist: Float, _ gaze: SIMD2<Float>) -> Stance {
        Stance(
            figure, pelvis: [0, 0.07, 0.13], base: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            trunk: .init(bow: 0.10, twist: twist), gaze: gaze)
    }

    private func paddle(_ figure: Figure, _ member: Member, _ gaze: SIMD2<Float>) -> Stance {
        guard case .boat(let i) = member.mount else { return swim(figure, 0, gaze) }
        let boat = boats[i]
        var stance = seat(figure, twist: boat.twist * .pi / 180, gaze)
        for side in Side.allCases {
            stance.plant(
                side, [side.sign * 0.075, 0.03, -0.70], knee: [side.sign * 0.9, 0.6, 0],
                flat: simd_quatf(angle: 1.2, axis: [1, 0, 0]))
            stance.grip(
                side, boat.stroke.grip(side), along: boat.stroke.axis, palm: [0, -1, 0],
                elbow: [side.sign * 0.7, -1, 0.3])
        }
        return stance
    }

    private func standUp(_ figure: Figure, _ member: Member, _ gaze: SIMD2<Float>) -> Stance {
        guard case .boat(let i) = member.mount else { return swim(figure, 0, gaze) }
        let boat = boats[i]
        let work = boat.work
        var stance = Stance(
            figure, pelvis: figure[.pelvis] + V3(boat.workSide.sign * -0.02, 0.09 - 0.07 - 0.03 * work, 0.05),
            base: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            trunk: .init(
                bow: 0.16 + 0.26 * work, twist: boat.workSide.sign * 0.25 * work, lean: boat.workSide.sign * 0.06),
            gaze: gaze)
        for side in Side.allCases {
            stance.plant(
                side, [side.sign * 0.17, 0.09 + figure[side, .foot].y, 0.04], knee: [side.sign * 0.2, 0, -1],
                flat: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
            let share: Float = side == boat.workSide ? 0.56 : 0.0
            let hand = simd_make_float3(boat.oar * V4(0, -share, 0, 1))
            let shaft = simd_make_float3(boat.oar.columns.1)
            let handle = simd_make_float3(boat.oar.columns.0)
            stance.grip(
                side, hand, along: share > 0 ? shaft : handle,
                palm: share > 0 ? [-side.sign, 0, -0.5] : [0, -1, 0], elbow: [side.sign, -0.6, 0.3])
        }
        return stance
    }
}

private func scaling(_ s: Float) -> Matrix { Matrix(diagonal: V4(s, s, s, 1)) }
