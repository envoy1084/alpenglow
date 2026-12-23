import Foundation
import simd

/// Position tracks a body datum in world space. Velocity tracks its centre
/// of mass, which can shift as the attached parts move. Spin and inertia are
/// in body axes (+X right, +Y up, -Z forward).
public struct RigidBody: Codable {
    public private(set) var mass: Float
    public private(set) var inertia: V3
    public var position: V3
    private var orientation: V4
    public var attitude: simd_quatf {
        get { simd_quatf(vector: orientation) }
        set { orientation = newValue.vector }
    }
    public private(set) var center = V3.zero
    private var drift = V3.zero
    private var products = V3.zero
    private var internalMomentum = V3.zero

    private var tensor: simd_float3x3 {
        simd_float3x3(
            V3(inertia.x, products.x, products.y), V3(products.x, inertia.y, products.z),
            V3(products.y, products.z, inertia.z))
    }

    private func solve(_ angular: V3) -> V3 {
        products == .zero ? angular / inertia : tensor.inverse * angular
    }

    public var angularMomentum: V3 { attitude.act(tensor * spin + internalMomentum) }

    /// Exchange momentum between the hull and the linked bodies. For a
    /// mass entering or leaving the assembly, its momentum travels with it.
    public mutating func articulate(_ parts: CompoundMass, conserve: Bool = true) {
        let prior = tensor * spin + internalMomentum
        let next = parts.inertia
        if conserve { position += attitude.act(center - parts.center) }
        mass = parts.mass
        inertia = [next[0, 0], next[1, 1], next[2, 2]]
        products = [next[0, 1], next[0, 2], next[1, 2]]
        center = parts.center
        drift = parts.drift
        internalMomentum = parts.momentum
        if conserve { spin = solve(prior - internalMomentum) }
    }

    /// Separate a moving member without a spurious impulse on the rest
    /// of the assembly. A fracture impulse, if present, is applied separately.
    public mutating func release(_ part: RigidBody) {
        precondition(part.mass < mass)
        let arm = attitude.inverse.act(part.point(part.center) - point(center))
        let basis = simd_float3x3(attitude.inverse * part.attitude)
        let local = basis * part.tensor * basis.transpose
        let remaining = mass - part.mass
        let factor = part.mass * mass / remaining
        let outer = simd_float3x3(arm * arm.x, arm * arm.y, arm * arm.z)
        let offset = simd_float3x3(diagonal: V3(repeating: length_squared(arm))) - outer
        let next = tensor - local - offset * factor
        let relative = attitude.inverse.act(part.velocity - velocity) - cross(spin, arm)
        let intrinsic = attitude.inverse.act(part.angularMomentum) - local * spin
        internalMomentum -= intrinsic + cross(arm, relative) * factor
        velocity -= (part.velocity - velocity) * (part.mass / remaining)
        drift -= relative * (part.mass / remaining)
        center -= arm * (part.mass / remaining)
        mass = remaining
        inertia = [next[0, 0], next[1, 1], next[2, 2]]
        products = [next[0, 1], next[0, 2], next[1, 2]]
    }

    public var validState: Bool {
        mass > 0 && mass.isFinite && simd_reduce_min(inertia) > 0 && tensor.determinant > 0
            && abs(length_squared(orientation) - 1) < 0.001 && length_squared(position).isFinite
            && length_squared(velocity).isFinite && length_squared(spin).isFinite
    }

    public var velocity = V3.zero
    public var spin = V3.zero

    /// Use kilograms, metres and seconds. Inertia holds the three principal moments.
    public init(
        mass: Float, inertia: V3, position: V3 = .zero, attitude: simd_quatf = simd_quatf(real: 1, imag: .zero)
    ) {
        precondition(
            mass > 0 && mass.isFinite && simd_reduce_min(inertia) > 0 && simd_reduce_max(inertia).isFinite)
        self.mass = mass
        self.inertia = inertia
        self.position = position
        orientation = attitude.normalized.vector
    }

    /// Symmetric mass flow carries away its share of linear and angular
    /// momentum. Exhaust thrust, if any, is applied separately as a force.
    public mutating func setMassProperties(mass: Float, inertia: V3) {
        precondition(
            mass > 0 && mass.isFinite && simd_reduce_min(inertia) > 0 && simd_reduce_max(inertia).isFinite)
        self.mass = mass
        self.inertia = inertia
        center = .zero
        products = .zero
        drift = .zero
        internalMomentum = .zero
    }

    public var yaw: Float {
        let nose = attitude.act([0, 0, -1])
        return atan2(-nose.x, -nose.z)
    }
    public var pitch: Float { asin(min(1, max(-1, attitude.act([0, 0, -1]).y))) }
    public var bank: Float { atan2(attitude.act([1, 0, 0]).y, attitude.act([0, 1, 0]).y) }

    public func point(_ local: V3) -> V3 { position + attitude.act(local) }

    public func speed(at local: V3) -> V3 { velocity + attitude.act(cross(spin, local - center) - drift) }

    public func effectiveMass(at local: V3, along worldAxis: V3) -> Float {
        let lever = cross(local - center, attitude.inverse.act(worldAxis))
        return 1 / (1 / mass + dot(lever, solve(lever)))
    }

    /// Apply a world-space impulse at a point relative to the body datum.
    public mutating func impulse(_ impulse: V3, at local: V3) {
        velocity += impulse / mass
        spin += solve(cross(local - center, attitude.inverse.act(impulse)))
    }

    /// Apply body-space force and torque plus world-space gravity before constraint impulses.
    public mutating func accelerate(_ h: Float, force: V3, moment: V3, gravity: V3 = [0, -9.81, 0]) {
        velocity += attitude.act(force) * (h / mass)
        velocity += gravity * h
        spin += solve((moment - cross(center, force)) * h)
    }

    public mutating func integrate(_ h: Float) {
        position += h * velocity
        let rate = length(spin)
        if rate > 0.00001 {
            let step = simd_quatf(angle: rate * h, axis: spin / rate)
            // Transport angular momentum to the new body axes. Using the
            // previous axes here would create a spurious gyroscopic torque.
            position += attitude.act(center - step.act(center))
            spin = solve(step.inverse.act(tensor * spin + internalMomentum) - internalMomentum)
            attitude = (attitude * step).normalized
        }
    }
}
