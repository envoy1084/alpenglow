import EngineCore
import Foundation
import simd

/// Moves the paddler's bones so both hands stay on the shaft, wherever the stroke puts it.
/// The trunk turns first, the shoulders follow, the elbows hang, and the head looks where the boat goes.
struct Body {
    let skeleton: Skeleton
    /// From the built pose to now, in kayak axes, one matrix per bone.
    private(set) var bones = [Matrix](repeating: identity, count: Skeleton.count)
    /// Midway between the eyes, in kayak axes.
    private(set) var eyes: V3
    private(set) var turns = [simd_quatf](repeating: .still, count: Skeleton.count)
    private(set) var places: [V3]
    private(set) var face = Face()
    /// 0 dry, 1 just out of the lake.
    private(set) var soaked: Float = 0
    private var sheet = Sheet()
    private var look: Float = 0
    private var ahead: Float = 0
    private var tilt = simd_quatf.still
    private var breath: Float = 0
    /// How far the trunk moves with the arms, and how fast that changes. It has weight, so it never jerks.
    private var reach = V3.zero
    private var reachRate = V3.zero
    /// Where each elbow was, in the chest's axes and from the shoulder. Muscle keeps it from snapping round.
    private var elbows: [V3?] = [nil, nil]
    /// Which way each forearm meets the shaft, in the chest's axes.
    private var wrists: [V3?] = [nil, nil]
    /// Share of the way elbows and wrists settle in this step.
    private var settle: Float = 1

    /// Share of the trunk's turn, lean and reach that has built up by each bone, pelvis to chest.
    private static let wind: [Float] = [0.16, 0.42, 0.74, 1]
    private static let bend: [Float] = [0.05, 0.35, 0.72, 1]

    init(_ skeleton: Skeleton) {
        self.skeleton = skeleton
        eyes = skeleton.eyes
        places = skeleton.joints
    }

    mutating func update(_ dt: Float, _ kayak: Kayak, rain: Float) {
        let paddler = kayak.paddler
        breath += dt * 2 * .pi * mix(0.24, 0.62, t: min(1, paddler.effort))
        balance(dt, kayak)
        settle = 1 - exp(-dt * 10)

        // World up as the boat sees it. The paddler sits up straight while the hull rolls under them.
        let level = kayak.attitude.inverse.act([0, 1, 0])
        let slump = 0.05 * paddler.fatigue
        let upright = V3(
            level.z * 0.45 + (paddler.layback + 5) * .pi / 180 - slump, 0,
            -level.x * 0.60 - paddler.lean * .pi / 180)
        let air = sin(breath) * mix(0.006, 0.016, t: min(1, paddler.effort))
        let rest = upright + V3(air, 0, 0)
        trunk(turn: paddler.trunk * .pi / 180, rest)
        let wanted = pull(paddler.pose, Self.easyReach)
        reachRate += ((wanted - reach) * 484 - reachRate * 44) * min(dt, 0.02)
        reach += reachRate * min(dt, 0.02)
        // Whatever the trunk's weight kept out of reach has to give at once.
        var strain = V3.zero
        for _ in 0..<5 {
            trunk(turn: paddler.trunk * .pi / 180, rest + reach + strain)
            let more = pull(paddler.pose, Self.fullReach)
            guard length_squared(more) > 1e-8 else { break }
            strain += more
        }
        head()
        let shell = max(0, kayak.under * 3 - 0.5)
        soaked = max(soaked * exp(-dt / 80), min(1, shell), min(0.7, soaked + rain * dt * 0.05))
        face.update(
            dt, lead: ahead - look, pitch: -0.03, effort: min(1, paddler.effort), breath: sin(breath),
            splashed: kayak.under > 0.3)
        features(level)
        sheet.update(dt, kayak)
        turns[Skeleton.Extra.deck.index] = simd_quatf(angle: sheet.tilt, axis: [0, 0, 1])
        places[Skeleton.Extra.deck.index] = skeleton[.deck] + V3(0, sheet.rise, 0)
        for side in Side.allCases { arm(side, paddler.pose) }
        for bone in 0..<Skeleton.count {
            bones[bone] = translation(places[bone]) * Matrix(turns[bone]) * translation(-skeleton.joints[bone])
        }
        let skull = Skeleton.Trunk.head.rawValue
        eyes = places[skull] + turns[skull].act(skeleton.eyes - skeleton.joints[skull])
    }

    /// The head leads a turn a little and rides level over chop.
    private mutating func balance(_ dt: Float, _ kayak: Kayak) {
        ahead = min(0.42, max(-0.42, kayak.spin.y * 0.75))
        look += (ahead - look) * min(1, dt * 2.5)
        let bow = kayak.forward
        let course = simd_quatf(angle: -atan2(bow.x, -bow.z), axis: [0, 1, 0])
        let steady = simd_slerp(.still, kayak.attitude.inverse * course, 0.7)
        tilt = simd_slerp(tilt, steady, min(1, dt * 8))
    }

    /// `stretch` is a rotation vector: ahead or back about X, sideways about Z.
    private mutating func trunk(turn: Float, _ stretch: V3) {
        for (k, bone) in [Skeleton.Trunk.pelvis, .spine, .ribs, .chest].enumerated() {
            let i = bone.rawValue
            turns[i] =
                simd_quatf(vector: stretch * Self.bend[k])
                * simd_quatf(angle: turn * Self.wind[k], axis: [0, 1, 0])
            if bone != .pelvis { follow(i, i - 1) }
        }
    }

    private mutating func follow(_ bone: Int, _ parent: Int) {
        places[bone] = places[parent] + turns[parent].act(skeleton.joints[bone] - skeleton.joints[parent])
    }

    private mutating func head() {
        let chest = turns[Skeleton.Trunk.chest.rawValue]
        let skull = tilt * simd_quatf(angle: look, axis: [0, 1, 0])
        let neck = Skeleton.Trunk.neck.rawValue
        turns[neck] = simd_slerp(chest, skull, 0.55)
        follow(neck, neck - 1)
        turns[neck + 1] = skull
        follow(neck + 1, neck)
    }

    private mutating func features(_ level: V3) {
        let skull = Skeleton.Trunk.head.rawValue
        func set(_ bone: Skeleton.Extra, _ turn: simd_quatf) {
            turns[bone.index] = turns[skull] * turn
            places[bone.index] = places[skull] + turns[skull].act(skeleton[bone] - skeleton[.head])
        }
        let gaze =
            simd_quatf(angle: face.gaze.x, axis: [0, 1, 0]) * simd_quatf(angle: face.gaze.y, axis: [1, 0, 0])
        for eye in [Skeleton.Extra.leftEye, .rightEye] { set(eye, gaze) }
        for lid in [Skeleton.Extra.leftLid, .rightLid] {
            set(lid, simd_quatf(angle: -0.62 * face.shut, axis: [1, 0, 0]))
        }
        set(.jaw, simd_quatf(angle: -face.jaw, axis: [1, 0, 0]))
    }

    private func armLength(_ side: Side) -> (upper: Float, lower: Float) {
        (
            distance(skeleton[side, .shoulder], skeleton[side, .elbow]),
            distance(skeleton[side, .elbow], skeleton[side, .hand])
        )
    }

    /// The shoulder blade slides towards a hand that reaches far or high.
    private mutating func clavicle(_ side: Side, _ pose: PaddlePose) {
        let root = Skeleton.index(side, .clavicle)
        let joint = Skeleton.index(side, .shoulder)
        let chest = Skeleton.Trunk.chest.rawValue
        turns[root] = turns[chest]
        follow(root, chest)
        follow(joint, root)
        let bone = places[joint] - places[root]
        let way = pose.grip(side) - places[joint]
        let (a, b) = armLength(side)
        let far = length(way) / (a + b + 0.07)
        let slide = normalize(way) * (0.052 * ease((far - 0.55) / 0.45))
        turns[root] = simd_quatf(vector: cross(bone, slide) / length_squared(bone)) * turns[root]
        follow(joint, root)
    }

    /// Shares of an arm's length, and metres from the shoulder, between which the trunk starts to help the arms.
    private struct Limits {
        let far: ClosedRange<Float>
        let near: ClosedRange<Float>
    }
    private static let easyReach = Limits(far: 0.76...0.93, near: 0.32...0.50)
    private static let fullReach = Limits(far: 0.92...0.99, near: 0.06...0.12)

    /// How the trunk must move further so both arms can hold their grips.
    private mutating func pull(_ pose: PaddlePose, _ limits: Limits) -> V3 {
        var turn = V3.zero
        for side in Side.allCases {
            clavicle(side, pose)
            let shoulder = places[Skeleton.index(side, .shoulder)]
            let (a, b) = armLength(side)
            let way = wrist(side, pose, along: pose.grip(side) - shoulder).place - shoulder
            let far = length(way)
            // Lean in for a hand that is out of reach, and away from one that crowds the shoulder.
            let start = limits.far.lowerBound * (a + b)
            let short =
                past(far - start, limits.far.upperBound * (a + b) - start)
                - past(limits.near.upperBound - far, limits.near.upperBound - limits.near.lowerBound)
            let lever = shoulder - places[Skeleton.Trunk.spine.rawValue]
            turn += cross(lever, way / far * short) / length_squared(lever) * 1.15
        }
        return turn
    }

    /// Where the hand is when it holds the shaft and its knuckles follow the forearm.
    /// The right hand keeps its hold as the shaft rolls, the left lets it turn, both within what a wrist can do.
    private func wrist(_ side: Side, _ pose: PaddlePose, along forearm: V3) -> (place: V3, turn: simd_quatf) {
        let axis = pose.axis
        // A forearm that lies along the shaft says little about where the knuckles go, so the last answer counts more.
        let chest = turns[Skeleton.Trunk.chest.rawValue]
        let fresh = normalize(forearm)
        let easy = flat(wrists[side.rawValue].map { mix(chest.act($0), fresh, t: settle) } ?? fresh, axis)
        let hold = normalize(cross(pose.face, axis) * 0.35 - pose.face)
        let off = atan2(dot(cross(easy, hold), axis), dot(easy, hold))
        let point = simd_quatf(angle: sin(off) * (side == .right ? 0.50 : 0.22), axis: axis).act(easy)
        let elbow = skeleton[side, .elbow]
        let built = flat(skeleton[side, .hand] - elbow, [1, 0, 0])
        let turn = simd_quatf(basis(axis, point) * basis([1, 0, 0], built).transpose)
        let grip = Skeleton.shaft + V3(side.sign * PaddlePose.gripReach, 0, 0)
        return (pose.grip(side) + turn.act(skeleton[side, .hand] - grip), turn)
    }

    private mutating func arm(_ side: Side, _ pose: PaddlePose) {
        let chest = turns[Skeleton.Trunk.chest.rawValue]
        let before = elbows[side.rawValue].map(chest.act)
        let (a, b) = armLength(side)
        let shoulder = places[Skeleton.index(side, .shoulder)]
        var forearm = pose.grip(side) - shoulder
        var hold = wrist(side, pose, along: forearm)
        var elbow = shoulder
        var bend = V3.zero
        var way = V3.zero
        for _ in 0..<5 {
            hold = wrist(side, pose, along: forearm)
            way = normalize(hold.place - shoulder)
            // Elbows hang down and out. They swing behind a low hand and out from under a high one, so the pole never
            // lines up with the arm.
            let low = ease(-way.y)
            let high = ease(way.y / 0.7)
            var pole = normalize(
                V3(side.sign * (0.42 + 0.7 * high), -1 + 0.75 * low + 0.3 * high, 0.22 + 0.85 * low))
            // Of all the places the elbow can go it takes the one nearest to where it was, then eases down.
            if let before { pole = mix(flat(before, way), pole, t: settle) }
            bend = flat(pole, way)
            let far = min(length(hold.place - shoulder), (a + b) * 0.999)
            let x = (a * a - b * b + far * far) / (2 * far)
            elbow = shoulder + way * x + bend * max(0, a * a - x * x).squareRoot()
            forearm = hold.place - elbow
        }
        // A straight arm has no elbow to go by, so some of the last bend stays in.
        elbows[side.rawValue] = chest.inverse.act(normalize(elbow - shoulder) + bend * 0.25)
        let lean = normalize(forearm)
        let across = flat(wrists[side.rawValue].map { mix(chest.act($0), lean, t: settle) } ?? lean, pose.axis)
        wrists[side.rawValue] = chest.inverse.act(across)
        let hinge = cross(bend, way)
        let upper = elbow - shoulder
        let (s, e, h) = (skeleton[side, .shoulder], skeleton[side, .elbow], skeleton[side, .hand])
        let builtHinge = cross(e - s, h - e)
        let upperTurn = simd_quatf(basis(upper, hinge) * basis(e - s, builtHinge).transpose)
        let lowerTurn = simd_quatf(basis(forearm, hinge) * basis(h - e, builtHinge).transpose)
        let blade = turns[Skeleton.index(side, .clavicle)]
        // Skin and sleeves wring gradually along the arm instead of at a joint.
        set(side, .shoulder, roll(upperTurn * blade.inverse, about: normalize(upper), -0.6) * upperTurn, shoulder)
        set(side, .upper, upperTurn, shoulder + upperTurn.act(skeleton[side, .upper] - s))
        set(side, .elbow, lowerTurn, elbow)
        set(
            side, .forearm, roll(hold.turn * lowerTurn.inverse, about: normalize(forearm), 0.55) * lowerTurn,
            elbow + lowerTurn.act(skeleton[side, .forearm] - e))
        set(side, .hand, hold.turn, hold.place)
    }

    private mutating func set(_ side: Side, _ bone: Skeleton.Arm, _ turn: simd_quatf, _ place: V3) {
        let i = Skeleton.index(side, bone)
        turns[i] = turn
        places[i] = place
    }
}

/// How far `x` is past zero, with a soft start over `ease`.
private func past(_ x: Float, _ ease: Float) -> Float {
    x < ease ? max(0, x) * max(0, x) / (2 * ease) : x - ease / 2
}

/// `v` without its part along `axis`, unit length.
private func flat(_ v: V3, _ axis: V3) -> V3 { normalize(v - axis * dot(v, axis)) }

/// Axes: `along`, the part of `hint` square to it, and their cross product.
private func basis(_ along: V3, _ hint: V3) -> simd_float3x3 {
    let x = normalize(along)
    let y = flat(hint, x)
    return simd_float3x3(x, y, cross(x, y))
}

/// The part of `turn` that rolls about `axis`, scaled by `share`.
private func roll(_ turn: simd_quatf, about axis: V3, _ share: Float) -> simd_quatf {
    let q = turn.real < 0 ? -turn : turn
    return simd_quatf(angle: 2 * atan2(dot(q.imag, axis), q.real) * share, axis: axis)
}

extension simd_quatf {
    fileprivate static let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    fileprivate init(vector: V3) {
        let angle = simd_length(vector)
        self = angle > 1e-6 ? simd_quatf(angle: angle, axis: vector / angle) : .still
    }
}
