import EngineCore
import Foundation
import simd

/// One paddle blade in the water: drag and lift by angle of attack, carried water, partial depth and slip.
/// Coefficients: European blade and Aleutian blade below 70 degrees, wind tunnel, Hémon 2018, figure 10
/// (https://arxiv.org/abs/2312.08035). Area and carried mass from its tables 1 and 2.
struct Blade {
    static let area: Float = 0.0597
    static let carriedMass: Float = 8.49
    static let span: Float = 0.46
    private static let width: Float = 0.17
    /// Every ten degrees from edge on to square on.
    private static let lift: [Float] = [0, 0.55, 0.76, 0.83, 0.86, 0.84, 0.70, 0.50, 0.26, 0]
    private static let drag: [Float] = [0.06, 0.09, 0.28, 0.50, 0.73, 1.00, 1.26, 1.50, 1.67, 1.70]

    /// Newtons on the blade, world axes.
    private(set) var force = V3.zero
    /// Metres of water above the middle of the blade.
    private(set) var depth: Float = -1
    /// Speed against the water: this is the slip.
    private(set) var slip = V3.zero
    /// Air drawn down the back of a hard pulled, shallow blade, 0 to 1.
    private(set) var air: Float = 0
    private(set) var carried: LinkedMotion.BladeWater?
    private var place: V3?
    private var own: Float = 0
    private var mass: Float = 0
    /// 1 at the catch. Once the blade has moved its own width a wake has formed and the water no longer moves as one.
    private var fresh: Float = 1
    private var wake: Float = 0

    static func coefficients(sine: Float) -> (lift: Float, drag: Float) {
        let t = asin(min(1, max(0, sine))) * 180 / .pi / 10
        let i = min(8, Int(t))
        let s = t - Float(i)
        return (lift[i] + (lift[i + 1] - lift[i]) * s, drag[i] + (drag[i + 1] - drag[i]) * s)
    }

    /// Most that two arms hold at the blade, in newtons. Beyond it the paddle gives way.
    private static let grasp: Float = 480

    /// `local` and `face` are in kayak axes. `bite` runs from 0, sliced, to 1, square.
    mutating func update(_ dt: Float, _ local: V3, face: V3, shaft: V3, bite: Float, kayak: Kayak, swell: Swell) {
        // The shoulders carry the paddle, so the arms' share is what the trunk does not explain.
        let carriedAlong = cross(V3(0, 0, 1), local - CrewBody.hips) * kayak.motion.hipRate
        let armSpeed = place.map { (local - $0) / dt - carriedAlong } ?? -carriedAlong
        place = local
        let world = kayak.point(local)
        let surface = swell.surface(world.x, world.z)
        depth = surface.height - world.y
        let steep = abs(kayak.attitude.act(shaft).y)
        // Goes in tip first when the shaft is steep and all at once when it is flat.
        let reach = Self.span * steep + (Self.width * abs(kayak.attitude.act(cross(shaft, face)).y) + 0.03)
        let share = min(1, max(0, depth / reach + 0.5))
        let flow = surface.flow * exp(-max(0, depth) * 1.5)
        slip = kayak.attitude.act(kayak.motion.trunkVelocity(at: local) + armSpeed) - flow
        let normal = face
        let ownNow = dot(armSpeed - kayak.attitude.inverse.act(flow), normal)
        let facing = kayak.attitude.act(face)
        let through = dot(slip, facing)
        if share <= 0 || through * wake < 0 { fresh = 1 }
        wake = through
        fresh *= exp(-abs(through) * dt / 0.36)
        let massNow = Self.carriedMass * share * share * fresh * bite
        let jolt = Self.grasp * dt / max(0.1, massNow)
        carried = LinkedMotion.BladeWater(
            mass: massNow, held: min(mass, massNow), at: local, normal: normal, own: ownNow,
            ownBefore: min(ownNow + jolt, max(ownNow - jolt, own)))
        mass = massNow
        own = ownNow
        guard share > 0 else {
            force = .zero
            air = 0
            return
        }
        let speed = length(slip)
        guard speed > 1e-4 else {
            force = .zero
            return
        }
        let (lift, drag) = Self.coefficients(sine: abs(through) / speed)
        // Suction behind the blade, half the dynamic pressure, against the head of water that shuts air out.
        let pull = 0.5 * through * through / (HullShape.gravity * (max(0, depth) + 0.05))
        let drawn = min(1, max(0, pull - 0.7) * 0.8)
        air += (drawn - air) * min(1, dt * (drawn > air ? 12 : 5))
        let back = slip / speed
        let square = facing * (through < 0 ? 1 : -1)
        let sideways = square - back * dot(square, back)
        let aside = length(sideways) > 1e-4 ? normalize(sideways) : .zero
        let pressure = 0.5 * HullShape.water * Self.area * speed * speed * share * (1 - 0.45 * air)
        // One step cannot do more than stop the blade against the water: 10 kg is the least the boat puts behind it.
        force = (aside * lift - back * drag) * min(pressure, 10 * speed / dt / 1.7) * bite
        let load = length(force)
        if load > Self.grasp { force *= Self.grasp / load }
    }
}
