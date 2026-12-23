import EngineCore
import simd

/// The boat with the paddler's legs, and the trunk hinged on it at the hips, moving in water that has weight.
/// Kirchhoff's equations in body axes about the hull origin, with the trunk's side lean as a seventh freedom.
/// Momentum is the state, so shifting the trunk or flicking the hips trades it exactly.
struct LinkedMotion {
    /// Water carried when the hull sways, heaves and surges (slender body theory at 0.112 m draft).
    private static let carried = V3(82, 215, 6)
    /// Pitch, yaw and roll inertia of that water.
    private static let carriedInertia = V3(260, 104, 1.6)
    private static let carriedAt = V3(0, -0.05, 0)
    private static let along = V3(0, 0, 1)

    struct Forces {
        var force = V3.zero
        /// About the hull origin.
        var moment = V3.zero
        /// About the hip hinge, on the trunk, positive towards the left.
        var hinge: Float = 0
    }

    /// Water stuck to a blade. It only resists being sped up square to the face.
    struct BladeWater {
        var mass: Float
        /// The part that was already moving with the blade before this step.
        var held: Float
        var at: V3
        var normal: V3
        /// Speed along `normal` that the arms give the blade against the water, now and one step ago.
        var own: Float
        var ownBefore: Float
    }

    private(set) var velocity = V3.zero
    private(set) var spin = V3.zero
    private(set) var hipRate: Float = 0

    /// Seven by seven, split into blocks of linear, angular and hinge parts.
    private struct Heft {
        var a = simd_float3x3(diagonal: .zero)
        var b = simd_float3x3(diagonal: .zero)
        var d = simd_float3x3(diagonal: .zero)
        var hingeLinear = V3.zero
        var hingeAngular = V3.zero
        var hinge: Float = 0

        mutating func add(_ mass: simd_float3x3, at arm: V3) {
            let s = Heft.skew(arm)
            a += mass
            b -= mass * s
            d -= s * mass * s
        }

        mutating func add(_ mass: simd_float3x3, at arm: V3, sweep: V3) {
            add(mass, at: arm)
            let m = mass * sweep
            hingeLinear += m
            hingeAngular += cross(arm, m)
            hinge += dot(sweep, m)
        }

        static func skew(_ r: V3) -> simd_float3x3 {
            simd_float3x3(V3(0, r.z, -r.y), V3(-r.z, 0, r.x), V3(r.y, -r.x, 0))
        }

        func times(_ v: V3, _ w: V3, _ q: Float) -> (V3, V3, Float) {
            (
                a * v + b * w + hingeLinear * q, b.transpose * v + d * w + hingeAngular * q,
                dot(hingeLinear, v) + dot(hingeAngular, w) + hinge * q
            )
        }

        func solve(_ p: V3, _ h: V3, _ g: Float) -> (V3, V3, Float) {
            func outer(_ x: V3, _ y: V3) -> simd_float3x3 { simd_float3x3(x * y.x, x * y.y, x * y.z) }
            let a1 = a - outer(hingeLinear, hingeLinear) * (1 / hinge)
            let b1 = b - outer(hingeLinear, hingeAngular) * (1 / hinge)
            let d1 = d - outer(hingeAngular, hingeAngular) * (1 / hinge)
            let p1 = p - hingeLinear * (g / hinge)
            let h1 = h - hingeAngular * (g / hinge)
            let inverse = a1.inverse
            let w = (d1 - b1.transpose * inverse * b1).inverse * (h1 - b1.transpose * (inverse * p1))
            let v = inverse * (p1 - b1 * w)
            return (v, w, (g - dot(hingeLinear, v) - dot(hingeAngular, w)) / hinge)
        }
    }

    private func heft(_ crew: CrewBody) -> Heft {
        var heft = Heft()
        heft.add(simd_float3x3(diagonal: V3(repeating: crew.lowerMass)), at: crew.lowerCentre)
        heft.add(simd_float3x3(diagonal: Self.carried), at: Self.carriedAt)
        heft.d += simd_float3x3(diagonal: crew.lowerInertia + Self.carriedInertia + crew.trunkInertia)
        heft.add(
            simd_float3x3(diagonal: V3(repeating: crew.trunkMass)), at: crew.trunkCentre,
            sweep: cross(Self.along, crew.trunkCentre - CrewBody.hips))
        heft.hingeAngular.z += crew.trunkInertia.z
        heft.hinge += crew.trunkInertia.z
        return heft
    }

    /// Leaves only one steady speed, body axes.
    mutating func settle(at speed: V3) {
        self = LinkedMotion()
        velocity = speed
    }

    /// Speed of a place fixed to the hull, body axes.
    func velocity(at local: V3) -> V3 { velocity + cross(spin, local) }

    /// Speed of a place fixed to the trunk, body axes.
    func trunkVelocity(at local: V3) -> V3 {
        velocity(at: local) + cross(Self.along, local - CrewBody.hips) * hipRate
    }

    /// `next` is where the trunk will be when the step ends.
    mutating func step(_ dt: Float, _ crew: CrewBody, next: CrewBody, _ forces: Forces, blades: [BladeWater]) {
        var (p, h, g) = heft(crew).times(velocity, spin, hipRate)
        // Leaning while the boat turns: the trunk is flung outward.
        let sweep = cross(Self.along, crew.trunkCentre - CrewBody.hips)
        let fling =
            crew.trunkMass
            * dot(
                trunkVelocity(at: crew.trunkCentre), cross(spin, sweep) + cross(Self.along, sweep) * hipRate)
        let turned = h + (forces.moment - cross(spin, h) - cross(velocity, p)) * dt
        p += (forces.force - cross(spin, p)) * dt
        h = turned
        g += (forces.hinge + fling) * dt
        // The blade's water is solved together with the boat: near the end of a long lever it outweighs the hull's roll.
        var heft = heft(next)
        for blade in blades where blade.mass > 0 {
            let n = blade.normal
            let square = simd_float3x3(n * n.x, n * n.y, n * n.z)
            let sweep = cross(Self.along, blade.at - CrewBody.hips)
            var before = Heft()
            before.add(square * blade.held, at: blade.at, sweep: sweep)
            let (dp, dh, dg) = before.times(velocity, spin, hipRate)
            let push = n * (blade.held * blade.ownBefore - blade.mass * blade.own)
            p += dp + push
            h += dh + cross(blade.at, push)
            g += dg + dot(sweep, push)
            heft.add(square * blade.mass, at: blade.at, sweep: sweep)
        }
        (velocity, spin, hipRate) = heft.solve(p, h, g)
    }

    /// The hinge met its end: what is left of the hip's speed goes into the hull.
    mutating func block(_ crew: CrewBody) {
        let (p, h, _) = heft(crew).times(velocity, spin, hipRate)
        let heft = heft(crew)
        let inverse = heft.a.inverse
        spin = (heft.d - heft.b.transpose * inverse * heft.b).inverse * (h - heft.b.transpose * (inverse * p))
        velocity = inverse * (p - heft.b * spin)
        hipRate = 0
    }
}
