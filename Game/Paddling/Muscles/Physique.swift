import EngineCore
import Foundation
import simd

/// The paddler as a body with weight. The stroke says where each bone should be. Muscles pull it there, gravity and the
/// boat pull it elsewhere, and no arm goes through the vest, the deck or the shaft.
struct Physique {
    /// Where the stroke wants the bones and the paddle, and what acts on the body from outside.
    struct Wish {
        var turns: [simd_quatf]
        var places: [V3]
        var paddle: PaddlePose
        /// What gravity and the boat's own movement do to a kilogram, in kayak axes, at the seat.
        var pull = V3(0, -9.81, 0)
        /// The boat's turning, in radians a second and a second squared.
        var spin = V3.zero
        var spinRate = V3.zero
        /// What the paddle does to each hand, in newtons, left then right.
        var load = [V3.zero, V3.zero]
        /// How tight each hand holds, 0 to 1.
        var grip: SIMD2<Float> = [0.5, 0.5]
        /// 1 with a blade in the water, 0 in the air.
        var wet: Float = 0
        /// Share of the body under water.
        var under: Float = 0
        /// In a roll the arms go round the body in ways the stroke does not plan. Solid flesh would hold them on the
        /// wrong side of it, so it lets them through.
        var solid = true
    }

    private enum Trunk: Int, CaseIterable { case pelvis = 0, spine, ribs, chest, neck, head }
    private enum Limb: Int, CaseIterable { case clavicle = 0, upper, lower, hand }
    private static func index(_ side: Side, _ limb: Limb) -> Int {
        Trunk.allCases.count + side.rawValue * Limb.allCases.count + limb.rawValue
    }
    private static let paddle = Trunk.allCases.count + 2 * Limb.allCases.count
    /// About a millisecond, so that stiff joints stay shut.
    private static let step: Float = 1 / 900

    private var parts: [RigidPart]
    private var muscles: [Muscle]
    private var joints: [Joint]
    private let hinges: [Hinge]
    private var fists: [Fist]
    private let touches: [Touch]
    /// Balls that must stay above the deck: elbows, forearms and hands.
    private let hangers: [Flesh]
    /// Bone that each part carries, in the same order.
    private let bones: [Int]
    private let built: [V3]
    private var before: PaddlePose?
    private var pelvis = simd_quatf(real: 1, imag: .zero)

    init(_ skeleton: Skeleton) {
        built = skeleton.joints
        func joint(_ bone: Skeleton.Trunk) -> V3 { skeleton[bone] }
        var parts = [
            RigidPart(at: joint(.pelvis), mass: 0, length: 0.2, radius: 0.15),
            RigidPart(at: [0, 0.265, 0.12], mass: 9, length: 0.16, radius: 0.14),
            RigidPart(at: [0, 0.40, 0.11], mass: 11, length: 0.18, radius: 0.15),
            RigidPart(at: [0, 0.54, 0.10], mass: 12, length: 0.20, radius: 0.16),
            RigidPart(at: [0, 0.69, 0.09], mass: 1.4, length: 0.09, radius: 0.06),
            RigidPart(at: [0, 0.80, 0.05], mass: 4.8, length: 0.20, radius: 0.09),
        ]
        var bones = [Skeleton.Trunk.pelvis, .spine, .ribs, .chest, .neck, .head].map(\.rawValue)
        // Newton metres a radian. A trunk is strong, an arm mostly hangs from the paddle.
        var muscles = [
            Muscle(1, on: 0, 2600, 120, loose: 0.35), Muscle(2, on: 1, 2200, 100, loose: 0.35),
            Muscle(3, on: 2, 1900, 85, loose: 0.35), Muscle(4, on: 3, 60, 2.2, loose: 0.5),
            Muscle(5, on: nil, 26, 1.7, loose: 0.6),
        ]
        var joints = [
            Joint(0, 1, joint(.spine)), Joint(1, 2, joint(.ribs)), Joint(2, 3, joint(.chest)),
            Joint(3, 4, joint(.neck)), Joint(4, 5, joint(.head)),
        ]
        var hinges: [Hinge] = []
        var fists: [Fist] = []
        var limbs: [[Flesh]] = []
        var hangers: [Flesh] = []
        for side in Side.allCases {
            let (root, s) = (skeleton[side, .clavicle], skeleton[side, .shoulder])
            let (e, w) = (skeleton[side, .elbow], skeleton[side, .hand])
            let grip = Skeleton.shaft + V3(side.sign * PaddlePose.gripReach, 0, 0)
            let first = parts.count
            parts += [
                RigidPart(at: mix(root, s, t: 0.7), mass: 2.6, along: s - root, length: 0.20, radius: 0.06),
                RigidPart(at: mix(s, e, t: 0.44), mass: 2.1, along: e - s, length: 0.31, radius: 0.05),
                RigidPart(at: mix(e, w, t: 0.43), mass: 1.2, along: w - e, length: 0.26, radius: 0.045),
                RigidPart(at: mix(w, grip, t: 0.6), mass: 0.5, along: grip - w, length: 0.17, radius: 0.045),
            ]
            bones += [Skeleton.Arm.clavicle, .shoulder, .elbow, .hand].map { Skeleton.index(side, $0) }
            muscles += [
                Muscle(first, on: 3, 170, 7, loose: 0.40), Muscle(first + 1, on: first, 52, 3.0, loose: 0.35),
                Muscle(first + 3, on: first + 2, 9, 0.35, loose: 0.35),
            ]
            joints += [
                Joint(3, first, root), Joint(first, first + 1, s), Joint(first + 1, first + 2, e),
                Joint(first + 2, first + 3, w), Joint(first + 3, Self.paddle, grip),
            ]
            hinges.append(
                Hinge(
                    upper: first + 1, lower: first + 2, axis: normalize(cross(e - s, w - e)),
                    alongUpper: normalize(e - s), alongLower: normalize(w - e)))
            fists.append(Fist(hand: first + 3, paddle: Self.paddle))
            limbs.append([
                Flesh(part: first + 1, from: mix(s, e, t: 0.45), to: e, radius: 0.046),
                Flesh(part: first + 2, from: e, to: w, radius: 0.037),
                Flesh(part: first + 3, from: mix(w, grip, t: 0.4), to: grip, radius: 0.042),
            ])
            hangers += [
                Flesh(part: first + 2, from: e, to: e, radius: 0.045),
                Flesh(part: first + 2, from: mix(e, w, t: 0.55), to: e, radius: 0.036),
                Flesh(part: first + 3, from: grip, to: grip, radius: 0.045),
            ]
        }
        parts.append(RigidPart(at: Skeleton.shaft, mass: 0.95, along: [1, 0, 0], length: 1.9, radius: 0.05))

        // The vest is widest at the lowest ribs.
        let trunk = [
            Flesh(part: 1, from: [-0.035, 0.26, 0.10], to: [0.035, 0.26, 0.10], radius: 0.12),
            Flesh(part: 2, from: [-0.050, 0.36, 0.093], to: [0.050, 0.36, 0.093], radius: 0.148),
            Flesh(part: 3, from: [-0.015, 0.48, 0.097], to: [0.015, 0.48, 0.097], radius: 0.146),
            // The pockets on its front, with their flaps and clips.
            Flesh(part: 2, from: [-0.075, 0.385, -0.023], to: [-0.118, 0.450, -0.006], radius: 0.056),
            Flesh(part: 2, from: [0.075, 0.385, -0.023], to: [0.118, 0.450, -0.006], radius: 0.056),
        ]
        let head = Flesh(part: 5, from: [0, 0.80, 0.035], to: [0, 0.76, 0.03], radius: 0.10)
        let shaft = Flesh(
            part: Self.paddle, from: Skeleton.shaft - V3(0.62, 0, 0), to: Skeleton.shaft + V3(0.62, 0, 0),
            radius: 0.016)
        var touches: [Touch] = []
        for body in trunk {
            for limb in limbs.joined() { touches.append(Touch(a: body, b: limb)) }
            touches.append(Touch(a: body, b: shaft))
        }
        touches.append(Touch(a: head, b: shaft))
        for limb in limbs {
            touches += [Touch(a: head, b: limb[1]), Touch(a: head, b: limb[2]), Touch(a: limb[0], b: shaft)]
        }
        for left in limbs[0].dropFirst() {
            for right in limbs[1].dropFirst() { touches.append(Touch(a: left, b: right)) }
        }
        (self.parts, self.muscles, self.joints, self.hinges) = (parts, muscles, joints, hinges)
        (self.fists, self.touches, self.hangers, self.bones) = (fists, touches, hangers, bones)
    }

    /// Turn and place of each bone that has a part.
    func bone(_ i: Int) -> (bone: Int, turn: simd_quatf, place: V3) {
        (bones[i], parts[i].turn, parts[i].point(built[bones[i]]))
    }
    var count: Int { bones.count }

    var paddle: PaddlePose {
        let part = parts[Self.paddle]
        return PaddlePose(
            centre: part.place, axis: part.turn.act([1, 0, 0]), face: part.turn.act([0, 0, 1]),
            gripShift: before?.gripShift ?? 0)
    }

    /// Puts everything where the stroke has it, at rest.
    private mutating func jump(_ wish: Wish) {
        for i in bones.indices {
            parts[i].put(bone: built[bones[i]], at: wish.places[bones[i]], wish.turns[bones[i]])
            parts[i].settle()
        }
        parts[Self.paddle].turn = wish.paddle.rotation
        parts[Self.paddle].place = wish.paddle.centre
        parts[Self.paddle].settle()
        for i in muscles.indices { muscles[i].jump() }
        before = wish.paddle
        pelvis = wish.turns[bones[0]]
    }

    mutating func update(_ dt: Float, _ wish: Wish) {
        for i in muscles.indices {
            let base = muscles[i].base.map { wish.turns[bones[$0]] }
            muscles[i].aim(wish.turns[bones[muscles[i].part]], from: base)
        }
        for side in Side.allCases {
            let shift = V3(side.sign * PaddlePose.gripReach + wish.paddle.gripShift, 0, 0)
            joints[joints.count - 1 - 5 * (1 - side.rawValue)].onB = Skeleton.shaft + shift
            fists[side.rawValue].grip = wish.grip[side.rawValue]
        }
        guard let start = before, distance(start.centre, wish.paddle.centre) < 0.5, torn < 0.12 else {
            return jump(wish)
        }
        let steps = max(1, Int((min(dt, 0.05) / Self.step).rounded(.up)))
        let h = min(dt, 0.05) / Float(steps)
        let hips = (from: pelvis, to: wish.turns[bones[0]])
        let turned = (from: start.rotation, to: wish.paddle.rotation)
        let drag = exp(-h * (0.6 + 7 * wish.under))
        // Arms are held up with some effort before they sag into their muscles.
        let pulls = parts.enumerated().map { i, part in
            wish.pull * (1 - 0.9 * wish.under) * (i < Trunk.allCases.count || i == Self.paddle ? 1 : 0.45)
                - cross(wish.spinRate, part.place) - cross(wish.spin, cross(wish.spin, part.place))
        }
        let give: Float = wish.solid ? 1.5e-5 : 1.2e-3
        let guide = Guide(wet: wish.wet)
        let shoulders = Side.allCases.map { built[Skeleton.index($0, .shoulder)] }
        parts.withUnsafeMutableBufferPointer { parts in
            for k in 0..<steps {
                let (was, share) = (Float(k) / Float(steps), Float(k + 1) / Float(steps))
                for i in muscles.indices { muscles[i].watch(parts, was) }
                let off = guide.stray(
                    parts[Self.paddle], mix(start.centre, wish.paddle.centre, t: was),
                    simd_slerp(turned.from, turned.to, was))
                for i in parts.indices { parts[i].predict(h, pull: pulls[i]) }
                parts[0].put(
                    bone: built[bones[0]], at: wish.places[bones[0]], simd_slerp(hips.from, hips.to, share))
                for side in Side.allCases {
                    let i = Self.index(side, .clavicle)
                    let arm = parts[i].point(shoulders[side.rawValue]) - parts[i].place
                    parts[i].push(wish.load[side.rawValue] * (h * h), at: arm)
                }
                guide.act(
                    &parts[Self.paddle], mix(start.centre, wish.paddle.centre, t: share),
                    simd_slerp(turned.from, turned.to, share), before: off, h)
                for muscle in muscles { muscle.act(parts, share, h) }
                for fist in fists { fist.hold(parts, h) }
                for touch in touches { touch.part(parts, give: give, h) }
                for ball in hangers { Self.lift(parts, ball) }
                for _ in 0..<2 {
                    for joint in joints { joint.hold(parts) }
                    for hinge in hinges { hinge.hold(parts) }
                }
                for i in parts.indices { parts[i].readSpeed(h, drag: drag) }
            }
        }
        before = wish.paddle
        pelvis = hips.to
        if !parts.allSatisfy(\.isSound) { jump(wish) }
    }

    /// The widest gap in any joint.
    var torn: Float {
        joints.reduce(0) { max($0, distance(parts[$1.a].point($1.onA), parts[$1.b].point($1.onB))) }
    }

    /// Elbows and hands rest on the deck and do not sink into it.
    private static func lift(_ parts: Parts, _ ball: Flesh) {
        let place = parts[ball.part].point(ball.from)
        let depth = Deck.top(place.x, place.z) + ball.radius - place.y
        guard depth > 0, depth < 0.2 else { return }
        let arm = place - parts[ball.part].place
        parts[ball.part].push([0, depth / parts[ball.part].give(arm, [0, 1, 0]), 0], at: arm)
    }
}

/// Both hands together carry the paddle along the stroke. Firm with a blade in the water, softer in the air.
private struct Guide {
    /// Metres and radians that the paddle may be off the stroke, whatever is in its way. The water feels the stroke.
    private static let leash = SIMD2<Float>(0.07, 0.16)
    private let spring, damping, twist, twistDamping: Float

    init(wet: Float) {
        spring = mix(3600, 15000, t: wet)
        damping = mix(200, 430, t: wet)
        twist = mix(800, 3200, t: wet)
        twistDamping = mix(45, 98, t: wet)
    }

    func stray(_ part: RigidPart, _ centre: V3, _ turn: simd_quatf) -> (V3, V3) {
        (part.place - centre, rotationVector(part.turn * turn.inverse))
    }

    func act(_ part: inout RigidPart, _ centre: V3, _ turn: simd_quatf, before: (V3, V3), _ h: Float) {
        let (off, askew) = stray(part, centre, turn)
        let k = spring * h * h + damping * h
        part.place -=
            (off * spring * h * h + (off - before.0) * damping * h) * (part.lightness / (1 + part.lightness * k))
        let turned = length(askew)
        if turned > Self.leash.y {
            part.turn = simd_quatf(vector: askew * (Self.leash.y / turned - 1)) * part.turn
        }
        let wish = askew * twist * h * h + (askew - before.1) * twistDamping * h
        // A paddle spins about its shaft a hundred times more easily than end over end, so each has its own turn.
        let shaft = part.turn.act([1, 0, 0])
        let about = shaft * dot(wish, shaft)
        for wish in [about, wish - about] {
            let size = length(wish)
            guard size > 1e-12 else { continue }
            part.twist(wish / -(1 + part.give(about: wish / size) * (twist * h * h + twistDamping * h)))
        }
    }
}
