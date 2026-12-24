import EngineCore
import simd

typealias Parts = UnsafeMutableBufferPointer<RigidPart>

/// Two parts that share a point.
struct Joint {
    let a: Int
    let b: Int
    /// In the built pose. The two differ where a hand has slid along the shaft.
    var onA: V3
    var onB: V3

    init(_ a: Int, _ b: Int, _ place: V3) { (self.a, self.b, onA, onB) = (a, b, place, place) }

    func hold(_ parts: Parts) {
        let ra = parts[a].turn.act(onA - parts[a].built)
        let rb = parts[b].turn.act(onB - parts[b].built)
        let gap = parts[b].place + rb - parts[a].place - ra
        let far = length(gap)
        guard far > 1e-7 else { return }
        let way = gap / far
        let push = gap / (parts[a].give(ra, way) + parts[b].give(rb, way))
        parts[a].push(push, at: ra)
        parts[b].push(-push, at: rb)
    }
}

/// Muscles over a joint: a spring that turns `part` towards where the stroke wants it against `base`, and flesh that
/// takes the swing out of it.
struct Muscle {
    /// Newton metres a radian, and a radian a second.
    struct Pull {
        var spring: Float
        var damping: Float
        /// Radians that the joint may stray before it is stopped hard.
        var loose: Float
    }

    let base: Int?
    let part: Int
    var pull: Pull
    /// Turn of the part against its base, now and at the end of the step.
    private var goal = simd_quatf(real: 1, imag: .zero)
    private var next = simd_quatf(real: 1, imag: .zero)
    private var strayed = V3.zero

    init(_ part: Int, on base: Int?, _ spring: Float, _ damping: Float, loose: Float = 0.8) {
        (self.part, self.base, pull) = (part, base, Pull(spring: spring, damping: damping, loose: loose))
    }

    mutating func aim(_ turn: simd_quatf, from base: simd_quatf?) {
        goal = next
        next = (base.map { $0.inverse * turn } ?? turn).normalized
    }

    /// Forgets where the joint was wanted before.
    mutating func jump() { goal = next }

    private func stray(_ parts: Parts, _ share: Float) -> V3 {
        let wanted = simd_slerp(goal, next, share)
        return rotationVector(parts[part].turn * ((base.map { parts[$0].turn * wanted } ?? wanted).inverse))
    }

    /// Before the parts move: how far this joint is off.
    mutating func watch(_ parts: Parts, _ share: Float) { strayed = stray(parts, share) }

    func act(_ parts: Parts, _ share: Float, _ h: Float) {
        let off = stray(parts, share)
        let (k, c) = (pull.spring * h * h, pull.damping * h)
        let wish = off * k + (off - strayed) * c
        turn(parts, wish, k + c)
        let far = length(off)
        if far > pull.loose { turn(parts, off * (1 - pull.loose / far) * 1e4, 1e4) }
    }

    private func turn(_ parts: Parts, _ wish: V3, _ stiffness: Float) {
        let size = length(wish)
        guard size > 1e-12 else { return }
        let axis = wish / size
        let give = parts[part].give(about: axis) + (base.map { parts[$0].give(about: axis) } ?? 0)
        let twist = wish / (1 + give * stiffness)
        parts[part].twist(-twist)
        if let base { parts[base].twist(twist) }
    }
}

/// An elbow: it folds about one axis, never backwards and never flat.
struct Hinge {
    let upper: Int
    let lower: Int
    let axis: V3
    /// Along each bone in the built pose, away from the body.
    let alongUpper: V3
    let alongLower: V3

    private static let range: ClosedRange<Float> = 0.07...2.48

    func hold(_ parts: Parts) {
        let a = parts[upper].turn.act(axis)
        let b = parts[lower].turn.act(axis)
        turn(parts, cross(a, b))
        let u = parts[upper].turn.act(alongUpper)
        let l = parts[lower].turn.act(alongLower)
        let hinge = parts[upper].turn.act(axis)
        let bend = atan2(dot(cross(u, l), hinge), dot(u, l))
        let past =
            bend < Self.range.lowerBound ? bend - Self.range.lowerBound : max(0, bend - Self.range.upperBound)
        if past != 0 { turn(parts, hinge * past) }
    }

    /// Turns the lower arm back by `off`, and the upper arm on.
    private func turn(_ parts: Parts, _ off: V3) {
        let size = length(off)
        guard size > 1e-7 else { return }
        let axis = off / size
        let twist = off / (parts[upper].give(about: axis) + parts[lower].give(about: axis))
        parts[upper].twist(twist)
        parts[lower].twist(-twist)
    }
}

/// A fist round the shaft. It rolls on it, and the shaft may lie askew across the palm.
struct Fist {
    let hand: Int
    let paddle: Int
    /// 0 for a light hold, 1 for a tight one.
    var grip: Float = 0.5

    func hold(_ parts: Parts, _ h: Float) {
        let palm = parts[hand].turn.act([1, 0, 0])
        let shaft = parts[paddle].turn.act([1, 0, 0])
        let off = cross(palm, shaft)
        let sine = length(off)
        guard sine > 1e-6 else { return }
        let axis = off / sine
        let angle = atan2(sine, dot(palm, shaft))
        let give = parts[hand].give(about: axis) + parts[paddle].give(about: axis)
        let k = (4 + 26 * grip) * h * h
        let slack = 0.42 - 0.22 * grip
        let twist = angle * k / (1 + give * k) + max(0, angle - slack) / give
        parts[hand].twist(axis * twist)
        parts[paddle].twist(axis * -twist)
    }
}
