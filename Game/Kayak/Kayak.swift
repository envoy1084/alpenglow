import EngineCore
import Foundation
import simd

/// A loaded sea kayak: 4.30 m by 0.65 m, 26 kg, with a 75 kg paddler and 5 kg of gear.
/// Motion follows Kirchhoff's equations, so the water that moves with the hull has weight too.
final class Kayak {
    static let mass: Float = 106
    /// Water carried along when the hull surges, sways and heaves (slender body theory at 0.112 m draft).
    private static let carried = V3(82, 215, 6)
    /// Pitch, yaw and roll inertia of boat, paddler and gear, then that of the carried water.
    private static let inertia = V3(38, 34, 8.6)
    private static let carriedInertia = V3(260, 104, 1.6)
    static let centreOfMass = V3(0, 0.155, 0.02)
    private static let bladeArea: Float = 0.0597

    let shape: HullShape
    /// Middle of the cockpit at the waterline.
    private(set) var position: V3
    private(set) var attitude: simd_quatf
    /// Body axes, at the centre of mass.
    private(set) var velocity = V3.zero
    private(set) var spin = V3.zero
    private(set) var paddler = Paddler()
    private(set) var skeg: Float = 0
    /// Newtons on each blade in world axes, left then right.
    private(set) var bladeForce = [V3.zero, V3.zero]
    private(set) var bladeDepth: [Float] = [-1, -1]
    private(set) var bladeSpeed = [V3.zero, V3.zero]
    private(set) var aground = false
    private(set) var wetted: Float = 0
    /// Leaves the person and the paddle out of the picture.
    var unmanned = false
    private var bladePlace: [V3?] = [nil, nil]
    private var load: Float = 0

    init(_ shape: HullShape, at place: SIMD2<Float>, heading: Float) {
        self.shape = shape
        position = V3(place.x, 0, place.y)
        attitude = simd_quatf(angle: -heading, axis: [0, 1, 0])
    }

    var forward: V3 { attitude.act([0, 0, -1]) }
    var speed: Float { -velocity.z }
    var heel: Float { asin(min(1, max(-1, -attitude.act([1, 0, 0]).y))) }
    var capsized: Bool { attitude.act([0, 1, 0]).y < 0.15 }

    func point(_ local: V3) -> V3 { position + attitude.act(local) }

    /// Speed of a point of the hull, world axes.
    func pointVelocity(_ local: V3) -> V3 { attitude.act(velocity + cross(spin, local - Self.centreOfMass)) }

    func reset(at place: SIMD2<Float>, heading: Float) {
        position = V3(place.x, 0, place.y)
        attitude = simd_quatf(angle: -heading, axis: [0, 1, 0])
        velocity = .zero
        spin = .zero
        paddler = Paddler()
        bladePlace = [nil, nil]
    }

    func update(_ dt: Float, _ controls: Controls, scene: Scene) {
        skeg += (controls.skeg - skeg) * min(1, dt * 3)
        paddler.update(dt, controls, speed: speed, load: load)
        let basis = simd_float3x3(attitude)
        var force = V3.zero
        var moment = V3.zero
        func push(_ world: V3, at local: V3) {
            let body = basis.transpose * world
            force += body
            moment += cross(local - Self.centreOfMass, body)
        }

        let water = WaterPatch(scene.swell, around: self)
        let lift = shape.pressure(rotation: basis) { [position] offset in
            water.height(offset) - offset.y - position.y
        }
        wetted = lift.wetted
        force += basis.transpose * lift.force
        moment += basis.transpose * (lift.moment - cross(basis * Self.centreOfMass, lift.force))
        push([0, -Self.mass * HullShape.gravity, 0], at: leaned(controls))

        resist(water, push)
        blades(dt, scene, push)
        wind(scene.weather, push)
        ground(scene.lake, push)
        for touch in scene.moorings.touches(self, for: dt) { push(touch.force, at: touch.local) }
        balance(controls, &moment)

        // Kirchhoff: momentum of hull and carried water, both in body axes.
        let heft = Self.carried + V3(repeating: Self.mass)
        let turn = Self.inertia + Self.carriedInertia
        let linear = heft * velocity
        let angular = turn * spin
        velocity += (force - cross(spin, linear)) / heft * dt
        spin += (moment - cross(spin, angular) - cross(velocity, linear)) / turn * dt

        position += attitude.act(velocity - cross(spin, Self.centreOfMass)) * dt
        let rate = length(spin)
        if rate > 1e-6 { attitude = (attitude * simd_quatf(angle: rate * dt, axis: spin / rate)).normalized }
    }

    /// The paddler shifts weight to edge the boat and to stay over it.
    private func leaned(_ controls: Controls) -> V3 {
        Self.centreOfMass + V3(sin(paddler.lean * .pi / 180) * 0.62, 0, 0)
    }

    /// Hips and knees keep the boat quiet under a relaxed trunk.
    private func balance(_ controls: Controls, _ moment: inout V3) {
        guard !capsized else { return }
        let holds = paddler.stroke == .lowBrace || paddler.stroke == .highBrace
        let target = -controls.edge * 0.30
        let roll = -heel
        moment.z += (target - roll) * (holds ? 90 : 48) - spin.z * (holds ? 40 : 24)
    }

    /// Friction and wave making along the hull, and cross flow drag strip by strip.
    private func resist(_ water: WaterPatch, _ push: (V3, V3) -> Void) {
        let right = attitude.act([1, 0, 0])
        let along = velocity.z
        let v = abs(along)
        // Fits 16 N at 2.06 m/s and the steep climb past 2.4 m/s for a 4 m waterline.
        let drag = 3.25 * v * (1 + pow(v / 2.5, 6) * 0.7) + 0.9
        push(attitude.act([0, 0, -along * drag]), [0, -0.06, 0.1])
        let strips = 11
        for i in 0..<strips {
            let s = (Float(i) + 0.5) / Float(strips) * 2 - 1
            let at = V3(0, -0.05, s * 1.98)
            let draft = 0.112 * pow(max(0, 1 - s * s), 0.35)
            let world = point(at)
            let flow = water.flow(world - position)
            let relative = pointVelocity(at) - flow
            let side = dot(relative, right)
            let area = draft * 3.96 / Float(strips)
            // Blunt body drag, plus the steady side force of water leaving a slender hull at an angle.
            push(right * (-0.5 * HullShape.water * area * side * (1.05 * abs(side) + 0.10 * v)), at)
            let rise = dot(relative, [0, 1, 0])
            let beam = 0.58 * pow(max(0, 1 - s * s), 0.6)
            push([0, -rise * beam * 3.96 / Float(strips) * (430 + 600 * abs(rise)), 0], at)
        }
        // The stern and the skeg steer like a feather on an arrow.
        for (at, area) in [(V3(0, -0.06, 1.75), Float(0.021)), (V3(0, -0.16, 1.55), 0.024 * skeg)] where area > 0 {
            let relative = pointVelocity(at) - water.flow(point(at) - position)
            let side = dot(relative, right)
            push(right * (-0.5 * HullShape.water * area * side * (2.6 * v + 1.1 * abs(side))), at)
        }
    }

    private func blades(_ dt: Float, _ scene: Scene, _ push: (V3, V3) -> Void) {
        load = 0
        for side in Side.allCases {
            let i = side.rawValue
            let local = paddler.pose.blade(side)
            let place = point(local)
            let before = bladePlace[i] ?? place
            bladePlace[i] = place
            let surface = scene.swell.surface(place.x, place.z)
            let tilt = abs(attitude.act(paddler.pose.axis).y)
            // A blade 0.46 m long goes in tip first when the shaft is steep and all at once when it is flat.
            let span = 0.46 * tilt + 0.17 * (1 - tilt)
            let depth = surface.height - place.y
            bladeDepth[i] = depth
            let share = min(1, max(0, depth / max(0.05, span) + 0.5))
            let motion = (place - before) / dt - surface.flow * exp(-max(0, depth) * 1.5)
            bladeSpeed[i] = motion
            guard share > 0, dt > 0 else {
                bladeForce[i] = .zero
                continue
            }
            let face = attitude.act(paddler.pose.face)
            let through = dot(motion, face)
            let speed = length(motion)
            let sine = min(1, abs(through) / max(1e-4, speed))
            // Flat plate of aspect ratio 2.4: lifts at small angles, 1.7 when square to the flow.
            let normal = 3.1 * sine / (1 + 0.82 * sine)
            let dynamic = 0.5 * HullShape.water * Self.bladeArea * speed * speed
            var force = face * (through < 0 ? dynamic * normal : -dynamic * normal)
            if speed > 1e-4 { force -= motion * (0.5 * HullShape.water * Self.bladeArea * 0.03 * speed) }
            force *= share
            let limit: Float = 420
            if length(force) > limit { force *= limit / length(force) }
            bladeForce[i] = force
            load = max(load, length(force))
            push(force, local)
        }
    }

    private func wind(_ weather: Weather, _ push: (V3, V3) -> Void) {
        let way = weather.windDirection
        // Speed at chest height is about 0.72 of the ten metre wind.
        let relative = V3(way.x, 0, way.y) * weather.windSpeed * 0.72 - attitude.act(velocity)
        let local = attitude.inverse.act(relative)
        let area = V3(0.62, 0, 0.36)
        let force = local * abs(local) * area * (0.5 * 1.2 * 1.05)
        // The bow stands higher than the stern, so wind from the side pushes it off first.
        push(attitude.act(force), [0, 0.32, -0.10])
    }

    /// Stones and sand: keel points press on the bed and rub.
    private func ground(_ lake: LakeSurvey, _ push: (V3, V3) -> Void) {
        aground = false
        for z in [Float(-1.95), -1.2, -0.4, 0.4, 1.2, 1.9] {
            for x in [Float(-0.17), 0, 0.17] {
                let end = abs(z) / 2.1
                let at = V3(x * (1 - end * end), -0.11 + 0.10 * pow(end, 4), z)
                let place = point(at)
                let sink = lake.height(place.x, place.z) - place.y
                guard sink > 0 else { continue }
                aground = true
                let normal = lake.normal(place.x, place.z)
                let motion = pointVelocity(at)
                let into = dot(motion, normal)
                let press = max(0, min(2600, sink * 14000) - into * 420)
                let slip = motion - normal * into
                let rub = slip * (-0.42 * press / max(0.05, length(slip)))
                push(normal * press + rub, at)
            }
        }
    }
}

/// The water around the hull, sampled once per step on a small grid and read back smoothly.
private struct WaterPatch {
    private var heights: [Float] = []
    private var flows: [V3] = []
    private let axis: V3
    private let side: V3

    init(_ swell: Swell, around kayak: Kayak) {
        let ahead = kayak.forward
        axis = normalize(V3(ahead.x, 0, ahead.z) + V3(0, 0, 1e-5))
        side = V3(-axis.z, 0, axis.x)
        for i in 0..<7 {
            for j in 0..<2 {
                let p = kayak.position + axis * (Float(i) - 3) * 0.72 + side * (Float(j) - 0.5) * 0.6
                let surface = swell.surface(p.x, p.z)
                heights.append(surface.height)
                flows.append(surface.flow)
            }
        }
    }

    private func spot(_ offset: V3) -> (Int, Float, Float) {
        let u = min(5.999, max(0, dot(offset, axis) / 0.72 + 3))
        return (Int(u), u - Float(Int(u)), min(1.5, max(-0.5, dot(offset, side) / 0.6 + 0.5)))
    }

    /// `offset` is from the kayak's origin in world axes.
    func height(_ offset: V3) -> Float {
        let (i, s, t) = spot(offset)
        let near = heights[i * 2] * (1 - s) + heights[i * 2 + 2] * s
        let far = heights[i * 2 + 1] * (1 - s) + heights[i * 2 + 3] * s
        return near + (far - near) * t
    }

    func flow(_ offset: V3) -> V3 {
        let (i, s, _) = spot(offset)
        return ((flows[i * 2] + flows[i * 2 + 1]) * (1 - s) + (flows[i * 2 + 2] + flows[i * 2 + 3]) * s) * 0.5
    }
}
