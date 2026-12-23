import simd

/// Accumulate rigid parts in the frame of a common mounting point. The rate
/// of each centre is relative to that frame, excluding parent body rotation.
public struct CompoundMass {
    public private(set) var mass: Float = 0
    private var weightedPosition = V3.zero
    private var linear = V3.zero
    private var angular = V3.zero
    private var tensor = simd_float3x3(diagonal: .zero)

    public init() {}

    public var center: V3 { weightedPosition / mass }
    public var drift: V3 { linear / mass }
    public var momentum: V3 { angular - cross(center, linear) }
    public var inertia: simd_float3x3 { tensor - Self.parallelAxis(center) * mass }

    public mutating func add(
        mass kg: Float, at arm: V3, velocity: V3 = .zero,
        inertia: simd_float3x3 = simd_float3x3(diagonal: .zero), spin: V3 = .zero
    ) {
        mass += kg
        weightedPosition += arm * kg
        linear += velocity * kg
        angular += cross(arm, velocity) * kg + inertia * spin
        tensor += Self.parallelAxis(arm) * kg + inertia
    }

    /// A uniform rod between two driven pivots. The changing line of the
    /// pivots gives the angular velocity perpendicular to the rod.
    public mutating func rod(mass: Float, a: V3, b: V3, va: V3, vb: V3) {
        let span = b - a
        let spin = cross(span, vb - va) / max(0.0001, length_squared(span))
        add(
            mass: mass, at: (a + b) * 0.5, velocity: (va + vb) * 0.5,
            inertia: Self.parallelAxis(span) * (mass / 12), spin: spin)
    }

    private static func parallelAxis(_ r: V3) -> simd_float3x3 {
        let outer = simd_float3x3(r * r.x, r * r.y, r * r.z)
        return simd_float3x3(diagonal: V3(repeating: length_squared(r))) - outer
    }
}

/// A constrained translation or angle. Integrating the restoring force
/// implicitly keeps a stiff joint stable even at a low rendering rate.
public struct DrivenJoint: Codable {
    public private(set) var position: Float
    public private(set) var rate: Float = 0

    public init(_ position: Float = 0) { self.position = position }

    public mutating func impulse(_ impulse: Float, inertia: Float) { rate += impulse / inertia }

    /// Return the reaction on the mounting point, including hard-stop load.
    @discardableResult
    public mutating func solve(
        _ h: Float, inertia: Float, stiffness: Float, damping: Float, target: Float = 0,
        targetRate: Float = 0, external: Float, range: ClosedRange<Float>
    ) -> Float {
        let old = rate
        let desired = stiffness * (target - position) + damping * targetRate + external
        rate = (rate * inertia + h * desired) / (inertia + h * (damping + h * stiffness))
        position += rate * h
        if position < range.lowerBound || position > range.upperBound {
            position = min(range.upperBound, max(range.lowerBound, position))
            rate = 0
        }
        return external - (rate - old) * inertia / h
    }
}
