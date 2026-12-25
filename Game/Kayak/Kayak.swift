import EngineCore
import Foundation
import simd

/// A loaded sea kayak: 4.30 m by 0.65 m, 26 kg, with a 75 kg paddler and 5 kg of gear.
final class Kayak {
    enum Crew: String {
        case aboard
        /// Out of the boat after a wet exit, then climbing back in.
        case swimming, climbing
    }

    let shape: HullShape
    /// Middle of the cockpit at the waterline.
    private(set) var position: V3
    private(set) var attitude: simd_quatf
    private(set) var motion = LinkedMotion()
    private(set) var body = CrewBody()
    private(set) var paddler = Paddler()
    private(set) var crew = Crew.aboard
    private(set) var skeg: Float = 0
    private(set) var blades = [Blade(), Blade()]
    /// Newtons that the paddle puts on each hand in world axes, left then right.
    private(set) var handForce = [V3.zero, V3.zero]
    private(set) var grounding = Grounding()
    private(set) var bilge = Bilge()
    private(set) var card = CompassCard()
    private(set) var cord = SlackCord()
    private(set) var wetted: Float = 0
    /// What it carries, how it is painted, and the paddle.
    var outfit = Outfit() {
        didSet {
            guard outfit != oldValue else { return }
            wearOutfit()
        }
    }
    /// Metres by which the middle of a blade stands further out than the strokes think.
    private var extraReach: Float = 0
    private var cadence: Float = 1
    /// Leaves the person and the paddle out of the picture.
    var unmanned = false
    /// The player chose that the boat cannot go over. It leans and always comes back.
    var staysUpright = false
    var tires = true
    /// Feels what floats and stands around it. A guest steers clear on their own.
    var meetsThings = true
    /// Newton seconds that somebody else's hull gave this one since the last step, and where in the world.
    private var shoves: [(impulse: V3, place: V3)] = []
    /// Share of the paddler's trunk under water.
    private(set) var under: Float = 0
    private var hipLoad: Float = 0
    private var crewClock: Float = 0
    private let hullDrag = HullDrag()

    init(_ shape: HullShape, at place: SIMD2<Float>, heading: Float) {
        self.shape = shape
        position = V3(place.x, 0, place.y)
        attitude = simd_quatf(angle: -heading, axis: [0, 1, 0])
    }

    var forward: V3 { attitude.act([0, 0, -1]) }
    /// Body axes, at the hull origin.
    var velocity: V3 { motion.velocity }
    var spin: V3 { motion.spin }
    var speed: Float { -motion.velocity.z }
    /// Radians, positive with the right edge down, up to half a turn either way.
    var heel: Float { atan2(-attitude.act([1, 0, 0]).y, attitude.act([0, 1, 0]).y) }
    /// Upside down or in the water, where leaving the boat is the next thing to do.
    var needsExit: Bool { capsized || crew != .aboard }
    var capsized: Bool { attitude.act([0, 1, 0]).y < 0.15 }
    var aground: Bool { grounding.aground }
    /// Newtons on each blade in world axes, left then right.
    var bladeForce: [V3] { blades.map(\.force) }
    var bladeDepth: [Float] { blades.map(\.depth) }
    var bladeSpeed: [V3] { blades.map(\.slip) }

    func point(_ local: V3) -> V3 { position + attitude.act(local) }

    /// Speed of a point of the hull, world axes.
    func pointVelocity(_ local: V3) -> V3 { attitude.act(motion.velocity(at: local)) }

    /// `current` is what the whole lake does. A boat at rest goes along with it.
    /// `speed` is what the boat already makes ahead, for a picture that begins under way.
    func reset(at place: SIMD2<Float>, heading: Float, current: SIMD2<Float> = .zero, speed: Float = 0) {
        position = V3(place.x, 0, place.y)
        attitude = simd_quatf(angle: -heading, axis: [0, 1, 0])
        motion.settle(at: attitude.inverse.act([current.x, 0, current.y]) - [0, 0, speed])
        body = CrewBody()
        wearOutfit()
        paddler = Paddler()
        blades = [Blade(), Blade()]
        grounding = Grounding()
        bilge = Bilge()
        card = CompassCard()
        cord = SlackCord()
        crew = .aboard
        hipLoad = 0
    }

    func shove(_ impulse: V3, at place: V3) { shoves.append((impulse, place)) }

    /// Keeps a boat that nobody paddles from drifting off, as a hand on a jetty would.
    func hold(at place: SIMD2<Float>, heading: Float, _ dt: Float) {
        let share = 1 - exp(-dt * 0.5)
        position += V3(place.x - position.x, 0, place.y - position.z) * share
        let off = angleDelta(heading - atan2(forward.x, -forward.z))
        attitude = simd_quatf(angle: -off * share, axis: [0, 1, 0]) * attitude
    }

    private func wearOutfit() {
        body.load = outfit.load
        body.windage = outfit.windage
        extraReach =
            (outfit.paddleLength - PaddleKind.usualLength) / 2 + outfit.paddle.blade.reach - PaddlePose.bladeReach
        cadence =
            outfit.paddle == .greenland ? 1.12 * pow(PaddleKind.usualLength / outfit.paddleLength, 1.3) : 1
    }

    /// Middle of a blade in the boat's axes, for the paddle in use.
    func blade(_ side: Side) -> V3 {
        paddler.pose.blade(side) + paddler.pose.axis * (side.sign * extraReach)
    }

    func update(_ dt: Float, _ controls: Controls, scene: Scene) {
        var controls = controls
        if staysUpright { controls.roll = false }
        controls.tires = tires
        skeg += (controls.skeg - skeg) * min(1, dt * 3)
        card.update(dt, turning: spin.y)
        cord.update(dt, heel: heel, spin: spin)
        let water = WaterPatch(scene.swell, around: self)
        let senses = senses(scene.swell)
        paddler.update(dt, controls, senses, cadence: cadence, aboard: crew == .aboard)
        updateCrew(dt, controls)
        bilge.update(
            dt, handsFree: crew == .aboard && paddler.stroke == .rest,
            hasPump: outfit.gear.contains(.bilgePump))
        if !outfit.sprayDeck { bilge.take(shipped(water) * dt) }
        body.bilge = bilge.litres

        let basis = simd_float3x3(attitude)
        var sum = LinkedMotion.Forces()
        func push(_ world: V3, at local: V3) {
            let force = basis.transpose * world
            sum.force += force
            sum.moment += cross(local, force)
        }
        func pushTrunk(_ world: V3, at local: V3) {
            push(world, at: local)
            sum.hinge += cross(local - CrewBody.hips, basis.transpose * world).z
        }

        let lift = shape.pressure(rotation: basis) { [position] offset in
            water.height(offset) - offset.y - position.y
        }
        wetted = lift.wetted
        sum.force += basis.transpose * lift.force
        sum.moment += basis.transpose * lift.moment
        push([0, -body.dryMass * HullShape.gravity, 0], at: body.dryCentre)
        push([0, -bilge.weight, 0], at: bilge.centre(heel: heel))
        pushTrunk([0, -body.trunkMass * HullShape.gravity, 0], at: body.trunkCentre)
        let weight = sum.hinge
        under = body.immerse(kayak: self, water: water, pushTrunk)
        body.blow(scene.weather, kayak: self, onHull: push, onTrunk: pushTrunk)
        hullDrag.apply(self, water, skeg: skeg, push)
        // About the vertical, whichever way the boat leans.
        sum.moment += basis.transpose * V3(0, -controls.helm, 0)
        grounding.apply(dt, self, scene.lake, push)
        if meetsThings {
            for touch in scene.moorings.touches(self, for: dt) {
                touch.local.y > 0.4 ? pushTrunk(touch.force, at: touch.local) : push(touch.force, at: touch.local)
            }
        }
        for (impulse, place) in shoves { push(impulse / dt, at: attitude.inverse.act(place - position)) }
        shoves.removeAll(keepingCapacity: true)
        for side in Side.allCases {
            let local = blade(side)
            blades[side.rawValue].update(
                dt, local, face: paddler.pose.face, shaft: paddler.pose.axis, bite: paddler.bite,
                shape: outfit.paddle.blade, kayak: self, swell: scene.swell)
            if crew == .aboard { pushTrunk(blades[side.rawValue].force, at: local) }
        }
        shareBetweenHands()
        let carried = sum.hinge - weight
        sum.hinge += paddler.hips(dt, controls, senses, load: hipLoad)
        hipLoad = carried
        if crew != .aboard { turnUpright(push) } else { catchFall(controls, push) }

        var next = body
        next.lean += motion.hipRate * dt
        next.layback = paddler.layback * .pi / 180
        motion.step(dt, body, next: next, sum, blades: crew == .aboard ? blades.compactMap(\.carried) : [])
        body = next
        if abs(body.lean) > CrewBody.leanLimit {
            body.lean = min(CrewBody.leanLimit, max(-CrewBody.leanLimit, body.lean))
            if motion.hipRate * body.lean > 0 { motion.block(body) }
        }
        position += attitude.act(motion.velocity) * dt
        let rate = length(spin)
        if rate > 1e-6 { attitude = (attitude * simd_quatf(angle: rate * dt, axis: spin / rate)).normalized }
    }

    /// Litres a second that run over the coaming when nothing covers the cockpit.
    private func shipped(_ water: WaterPatch) -> Float {
        guard crew == .aboard else { return 0 }
        // The rim is a loop of 1.9 m. Water runs over each eighth of it as over a weir.
        var flow: Float = 0
        for place in Self.rim {
            let offset = attitude.act(place)
            let head = water.height(offset) - offset.y - position.y
            if head > 0 { flow += 0.24 * 1700 * head * sqrt(head) }
        }
        return flow
    }
    private static let rim = (0..<8).map { step -> V3 in
        let angle = Float(step) * .pi / 4
        return V3(0.22 * sin(angle), 0.32 - 0.05 * cos(angle), -0.42 * cos(angle))
    }

    private func senses(_ swell: Swell) -> Paddler.Senses {
        func level(_ side: Side) -> Float {
            let place = point(paddler.pose.blade(side))
            return swell.surface(place.x, place.z).height - position.y
        }
        return Paddler.Senses(
            speed: speed, load: max(length(blades[0].force), length(blades[1].force)), heel: heel,
            heelRate: -spin.z, lean: -body.lean, leanRate: -motion.hipRate, water: [level(.left), level(.right)],
            under: under)
    }

    /// The shaft is a lever: the near hand carries more than the blade's load, the far hand pushes back.
    private func shareBetweenHands() {
        handForce = [.zero, .zero]
        let pose = paddler.pose
        for side in Side.allCases {
            let force = blades[side.rawValue].force
            for hand in Side.allCases {
                let other = dot(pose.grip(hand.other) - pose.centre, pose.axis)
                let own = dot(pose.grip(hand) - pose.centre, pose.axis)
                let blade = side.sign * (PaddlePose.bladeReach + extraReach)
                handForce[hand.rawValue] += force * ((blade - other) / (own - other))
            }
        }
    }

    /// Wet exit when the player asks or the air runs out. The swimmer rights the boat and climbs in.
    private func updateCrew(_ dt: Float, _ controls: Controls) {
        crewClock += dt
        switch crew {
        case .aboard:
            guard capsized, under > 0.5, controls.exit || paddler.endurance.breath <= 0 else { return }
            crew = .swimming
            bilge.flood()
            body.aboard = 0
            crewClock = 0
        case .swimming:
            guard crewClock > 4, abs(heel) < 0.4 else { return }
            crew = .climbing
            crewClock = 0
        case .climbing:
            body.lean = 0
            // Weight comes over the rear deck little by little.
            body.aboard = min(1, max(0, (crewClock - 1) / 5))
            if crewClock > 7 { crew = .aboard }
        }
    }

    /// Help for players, not physics: past 25 degrees the boat rights itself harder than a real one.
    /// None at assist 0, and none for someone who rolls on purpose or is already over.
    private func catchFall(_ controls: Controls, _ push: (_ world: V3, _ local: V3) -> Void) {
        if staysUpright {
            let past = max(0, abs(heel) - 0.5)
            let hold = min(1, past / 0.2) * -spin.z * 90
            return twist(min(700, past * 1800) * (heel > 0 ? 1 : -1) + hold, push)
        }
        guard controls.assist > 0, !controls.roll, paddler.roll == nil, !capsized else { return }
        let past = max(0, abs(heel) - 0.44)
        let sign: Float = heel > 0 ? 1 : -1
        let hold = min(1, past / 0.2) * -spin.z * 60
        twist((past * 700 * sign + hold) * controls.assist, push)
    }

    /// Hands on the coaming, feet kicking: enough to turn an empty boat, and to steady it for climbing in.
    private func turnUpright(_ push: (_ world: V3, _ local: V3) -> Void) {
        guard crewClock > 1.5 || crew == .climbing else { return }
        let torque = min(110, max(-110, heel * 90 + -spin.z * 40))
        twist(torque, push)
    }

    /// Newton metres that lift the right edge.
    private func twist(_ torque: Float, _ push: (_ world: V3, _ local: V3) -> Void) {
        push(attitude.act([0, torque, 0]), [0.5, 0, 0])
        push(attitude.act([0, -torque, 0]), [-0.5, 0, 0])
    }
}
