import EngineCore
import simd

/// One solid piece of the paddler, or the paddle, in kayak axes. Moved as in "Detailed Rigid Body Simulation with
/// Extended Position Based Dynamics" (Müller et al. 2020): predict, correct places and turns, read the speed off them.
struct RigidPart {
    /// Centre of mass.
    var place: V3
    var turn: simd_quatf
    var velocity = V3.zero
    var spin = V3.zero
    /// Before this substep.
    private(set) var placeBefore: V3
    private(set) var turnBefore: simd_quatf
    /// Centre of mass in the built pose.
    let built: V3
    /// One over the mass. Zero for what only the stroke moves.
    let lightness: Float
    /// Long axis in the built pose.
    private let along: V3
    /// One over the moment of inertia, about the long axis and across it.
    private let ease: SIMD2<Float>

    /// `length` and `radius` are of the cylinder that turns like this part.
    init(at built: V3, mass: Float, along: V3 = [0, 1, 0], length: Float, radius: Float) {
        self.built = built
        place = built
        placeBefore = built
        turn = simd_quatf(real: 1, imag: .zero)
        turnBefore = turn
        lightness = mass > 0 ? 1 / mass : 0
        self.along = normalize(along)
        let about = 0.5 * mass * radius * radius
        let across = mass * (length * length / 12 + radius * radius / 4)
        ease = mass > 0 ? [1 / about, 1 / across] : .zero
    }

    /// A point fixed to the part, given where it is in the built pose.
    func point(_ built: V3) -> V3 { place + turn.act(built - self.built) }

    /// Where the part's bone is, given its joint in the built pose.
    mutating func put(bone joint: V3, at place: V3, _ turn: simd_quatf) {
        self.turn = turn
        self.place = place + turn.act(built - joint)
    }

    /// Inverse inertia times a world vector.
    private func eased(_ v: V3) -> V3 {
        let axis = turn.act(along)
        return v * ease.y + axis * (dot(axis, v) * (ease.x - ease.y))
    }

    /// One over the mass felt when pushed along `way` at `arm` from the centre.
    func give(_ arm: V3, _ way: V3) -> Float {
        let lever = cross(arm, way)
        return lightness + dot(lever, eased(lever))
    }

    /// One over the inertia felt when turned about `axis`.
    func give(about axis: V3) -> Float { dot(axis, eased(axis)) }

    mutating func push(_ impulse: V3, at arm: V3) {
        place += impulse * lightness
        rotate(eased(cross(arm, impulse)))
    }

    mutating func twist(_ impulse: V3) { rotate(eased(impulse)) }

    private mutating func rotate(_ by: V3) {
        guard lightness > 0 else { return }
        turn = (turn + simd_quatf(real: 0, imag: by) * turn * 0.5).normalized
    }

    mutating func predict(_ h: Float, pull: V3) {
        placeBefore = place
        turnBefore = turn
        guard lightness > 0 else { return }
        velocity += pull * h
        place += velocity * h
        rotate(spin * h)
    }

    mutating func readSpeed(_ h: Float, drag: Float) {
        velocity = (place - placeBefore) / h * drag
        let step = turn * turnBefore.inverse
        spin = step.imag * ((step.real < 0 ? -2 : 2) / h) * drag
    }

    /// Stops the part where it is.
    mutating func settle() {
        placeBefore = place
        turnBefore = turn
        velocity = .zero
        spin = .zero
    }

    var isSound: Bool { place.x.isFinite && place.y.isFinite && place.z.isFinite && turn.real.isFinite }
}

/// The rotation as an axis times its angle, the short way round.
func rotationVector(_ q: simd_quatf) -> V3 {
    let short = q.real < 0 ? -q : q
    let sine = length(short.imag)
    return sine < 1e-6 ? short.imag * 2 : short.imag * (2 * atan2(sine, short.real) / sine)
}
