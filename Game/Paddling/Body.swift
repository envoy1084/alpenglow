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
    /// How far the voice opens the mouth, 0 to 1.
    var speaking: Float = 0
    /// 0 dry, 1 just out of the lake.
    private(set) var soaked: Float = 0
    /// The paddle as the hands really hold it. The stroke's own is what the water feels.
    private(set) var paddle = Hold.rest.paddle
    /// The blade that is shaken dry at this moment: its middle, the way along it and across it, and how hard.
    var shaken: (middle: V3, along: V3, across: V3, share: Float)? {
        habits.shaking.map {
            (paddle.blade($0.side), paddle.axis * $0.side.sign, cross(paddle.face, paddle.axis), $0.share)
        }
    }
    private var physique: Physique
    private var feel = BoatFeel()
    private var grips = Grips()
    private var sheet = Sheet()
    private(set) var sleeves = Sleeves()
    /// What nobody decides to do, and what the paddler looks at.
    var habits = Habits()
    private var gaze = Gaze()
    private var breath: Float = 0
    /// How far a full chest lifts the shoulders, in metres.
    private var heave: Float = 0
    /// How the trunk helps the arms: a rotation vector on top of the stroke's own turn and lean, and its rate.
    /// The trunk has weight, so it follows what the arms want and never jerks.
    private(set) var posture = V3.zero
    private var postureRate = V3.zero
    private var wanted = V3.zero
    /// Where each elbow was, in the chest's axes and from the shoulder, and how fast it swings about the arm.
    private var elbows: [V3?] = [nil, nil]
    private var swings: [Float] = [0, 0]
    /// Which way each forearm meets the shaft, in the chest's axes.
    private var wrists: [V3?] = [nil, nil]
    /// The stroke's own trunk turn and how fast it changes, and how far the paddler reaches with it.
    private var wound: Float = 0
    private var winding: Float = 0
    private var reach: Float = 0
    /// Share of the way the wrists settle in this step.
    private var settle: Float = 1

    /// Share of the trunk's turn, lean and reach that has built up by each bone, pelvis to chest.
    /// Paddlers on ergometers turn the pelvis a third as far as the chest.
    private static let wind: [Float] = [0.34, 0.54, 0.79, 1]
    /// Seconds by which each bone runs ahead of the chest: a stroke starts at the feet and hips.
    private static let lead: [Float] = [0.060, 0.042, 0.018, 0]
    private static let bend: [Float] = [0.05, 0.35, 0.72, 1]

    init(_ skeleton: Skeleton) {
        self.skeleton = skeleton
        eyes = skeleton.eyes
        places = skeleton.joints
        physique = Physique(skeleton)
    }

    mutating func update(_ dt: Float, _ kayak: Kayak, _ weather: Weather) {
        let paddler = kayak.paddler
        breath += dt * 2 * .pi * mix(0.24, 0.62, t: min(1, paddler.effort))
        habits.update(dt, paddler, upset: paddler.roll != nil || kayak.needsExit || kayak.under > 0.3)
        gaze.update(dt, kayak, habits)
        let held = habits.held(paddler.pose)

        // World up as the boat sees it. The paddler sits up straight while the hull rocks under them. In a capsize
        // only the hips decide where the trunk goes.
        let level = kayak.attitude.inverse.act([0, 1, 0])
        let seated = ease((level.y - 0.45) / 0.45)
        let slump = 0.05 * paddler.fatigue
        let upright = V3(
            level.z * 0.45 * seated + (paddler.layback + 5) * .pi / 180 - slump, 0,
            -level.x * 0.60 * seated - paddler.lean * .pi / 180)
        let air = sin(breath) * mix(0.006, 0.016, t: min(1, paddler.effort))
        heave = (0.5 + 0.5 * sin(breath)) * mix(0.004, 0.011, t: min(1, paddler.effort))
        let turn = paddler.trunk * .pi / 180
        winding += ((turn - wound) / max(dt, 0.001) - winding) * min(1, dt * 14)
        wound = turn
        // Reaching for the catch the paddler leans over the forward hip, and comes up again as the trunk unwinds.
        let reaching = paddler.isStroking ? abs(turn) : 0
        reach += (reaching - reach) * min(1, dt * 7)
        let rest = upright + V3(air - 0.03 * reach, 0, 0.09 * turn * min(1, reach * 4)) + habits.seat
        hold(dt, held, turn: turn, rest)
        head()
        live(dt, kayak, held)
        let shell = max(0, kayak.under * 3 - 0.5)
        soaked = max(soaked * exp(-dt / 80), min(1, shell), min(0.7, soaked + weather.rain * dt * 0.05))
        face.update(
            dt, lead: gaze.lead, effort: min(1, paddler.effort), breath: sin(breath),
            splashed: kayak.under > 0.3, speech: speaking)
        sleeves.update(
            dt, kayak,
            middles: Side.allCases.map {
                0.5 * (places[Skeleton.index($0, .elbow)] + places[Skeleton.index($0, .hand)])
            }, weather: weather)
        features(level)
        sheet.update(dt, kayak)
        turns[Skeleton.Extra.deck.index] = simd_quatf(angle: sheet.tilt, axis: [0, 0, 1])
        places[Skeleton.Extra.deck.index] = skeleton[.deck] + V3(0, sheet.rise, 0)
        skeleton.secondary(&turns, &places, shaft: paddle.axis, open: grips.open)
        for bone in 0..<Skeleton.count {
            bones[bone] = translation(places[bone]) * Matrix(turns[bone]) * translation(-skeleton.joints[bone])
        }
        let skull = Skeleton.Trunk.head.rawValue
        eyes = places[skull] + turns[skull].act(skeleton.eyes - skeleton.joints[skull])
    }

    /// Gives the bones their weight: from where the stroke wants them to where muscles and gravity let them be.
    private mutating func live(_ dt: Float, _ kayak: Kayak, _ held: PaddlePose) {
        feel.update(dt, kayak)
        grips.update(dt, kayak)
        let out = kayak.attitude.inverse
        physique.update(
            dt,
            Physique.Wish(
                turns: turns, places: places, paddle: held, pull: feel.pull, spin: feel.spin,
                spinRate: feel.spinRate, load: kayak.handForce.map { out.act($0) * 0.6 }, grip: grips.tight,
                wet: grips.wet, under: kayak.under,
                solid: !kayak.needsExit))
        for i in 0..<physique.count {
            let part = physique.bone(i)
            turns[part.bone] = part.turn
            places[part.bone] = part.place
        }
        paddle = physique.paddle
        for side in Side.allCases { drape(side) }
    }

    /// Brings trunk and arms to the paddle. `turn` is the stroke's own trunk turn, `rest` how the trunk leans.
    mutating func hold(_ dt: Float, _ pose: PaddlePose, turn: Float, _ rest: V3) {
        settle = 1 - exp(-dt * 10)
        wanted = easier(wanted, turn, rest, pose)
        let step = min(dt, 0.02)
        postureRate += ((wanted - posture) * 400 - postureRate * 40) * step
        posture += postureRate * step
        stretch(turn, rest, pose)
        for side in Side.allCases { arm(dt, side, pose) }
    }

    /// `stretch` is a rotation vector: ahead or back about X, sideways about Z.
    private mutating func trunk(turn: Float, _ stretch: V3) {
        for (k, bone) in [Skeleton.Trunk.pelvis, .spine, .ribs, .chest].enumerated() {
            let i = bone.rawValue
            turns[i] =
                simd_quatf(vector: stretch * Self.bend[k])
                * simd_quatf(angle: (turn + winding * Self.lead[k]) * Self.wind[k], axis: [0, 1, 0])
            if bone != .pelvis { follow(i, i - 1) }
        }
    }

    private mutating func follow(_ bone: Int, _ parent: Int) {
        places[bone] = places[parent] + turns[parent].act(skeleton.joints[bone] - skeleton.joints[parent])
    }

    private mutating func head() {
        let chest = turns[Skeleton.Trunk.chest.rawValue]
        let skull = gaze.skull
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
        let aim =
            simd_quatf(angle: face.gaze.x, axis: [0, 1, 0]) * simd_quatf(angle: face.gaze.y, axis: [1, 0, 0])
        for eye in [Skeleton.Extra.leftEye, .rightEye] { set(eye, aim) }
    }

    private func solver(_ side: Side) -> ArmSolver {
        ArmSolver(
            side: side, upper: distance(skeleton[side, .shoulder], skeleton[side, .elbow]),
            lower: distance(skeleton[side, .elbow], skeleton[side, .hand]))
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
        let arm = solver(side)
        let far = length(way) / (arm.upper + arm.lower + 0.07)
        let slide = normalize(way) * (0.066 * ease((far - 0.55) / 0.45)) + turns[chest].act([0, heave, 0])
        turns[root] = simd_quatf(vector: cross(bone, slide) / length_squared(bone)) * turns[root]
        follow(joint, root)
    }

    private func task(_ side: Side, _ pose: PaddlePose) -> ArmSolver.Task {
        let shoulder = places[Skeleton.index(side, .shoulder)]
        let chest = turns[Skeleton.Trunk.chest.rawValue]
        let ribs = places[Skeleton.Trunk.ribs.rawValue] + chest.act([0, 0.04, -0.03])
        let elbow = elbows[side.rawValue].map { shoulder + chest.act($0) * 0.28 } ?? shoulder - V3(0, 0.2, 0)
        return ArmSolver.Task(
            shoulder: shoulder, wrist: wrist(side, pose, along: pose.grip(side) - elbow).place,
            thumb: pose.axis * -side.sign, chest: chest, ribs: ribs)
    }

    /// How uneasy the whole upper body is with the trunk moved by `extra` beyond the stroke's own plan.
    mutating func unease(_ extra: V3, _ turn: Float, _ rest: V3, _ pose: PaddlePose) -> Float {
        trunk(turn: turn, rest + extra)
        var sum = length_squared(extra / [0.22, 0.24, 0.17])
        for side in Side.allCases {
            clavicle(side, pose)
            let arm = solver(side)
            let task = task(side, pose)
            let share = distance(task.shoulder, task.wrist) / (arm.upper + arm.lower)
            let far = max(0, share - 0.92) / 0.025
            let near = max(0, 0.60 - share) / 0.11
            let from = elbows[side.rawValue].map(task.chest.act) ?? V3(side.sign * 0.4, -1, 0.3)
            sum += arm.near(task, from: from).strain + far * far + near * near
        }
        return sum
    }

    /// Lets the trunk turn, bend and lean a little towards where both arms have it easier.
    private mutating func easier(_ extra: V3, _ turn: Float, _ rest: V3, _ pose: PaddlePose) -> V3 {
        var extra = extra
        for _ in 0..<2 {
            for axis in 0..<3 {
                let h: Float = 0.04
                var (less, more) = (extra, extra)
                less[axis] -= h
                more[axis] += h
                let (a, b, c) = (
                    unease(less, turn, rest, pose), unease(extra, turn, rest, pose), unease(more, turn, rest, pose)
                )
                let curve = a + c - 2 * b
                let move = curve > 1e-4 ? h * (a - c) / (2 * curve) : (a > c ? h : -h)
                extra[axis] += min(0.06, max(-0.06, move))
            }
        }
        let most = V3(0.42, 0.42, 0.34)
        return simd_clamp(extra, -most, most)
    }

    /// Whatever the trunk's weight kept out of reach has to give at once, or the hands would leave the shaft.
    private mutating func stretch(_ turn: Float, _ rest: V3, _ pose: PaddlePose) {
        var strain = V3.zero
        for _ in 0..<6 {
            trunk(turn: turn, rest + posture + strain)
            var more = V3.zero
            for side in Side.allCases {
                clavicle(side, pose)
                let task = task(side, pose)
                let way = task.wrist - task.shoulder
                let arm = solver(side)
                let short = length(way) - 0.985 * (arm.upper + arm.lower)
                guard short > 0 else { continue }
                let lever = task.shoulder - places[Skeleton.Trunk.spine.rawValue]
                more += cross(lever, normalize(way) * short) / length_squared(lever) * 1.15
            }
            guard length_squared(more) > 1e-8 else { return }
            strain += more
        }
    }

    /// Where the hand is when it holds the shaft and its knuckles follow the forearm.
    /// The right hand keeps its hold as the shaft rolls, the left lets it turn, both within what a wrist can do.
    private func wrist(_ side: Side, _ pose: PaddlePose, along forearm: V3) -> (place: V3, turn: simd_quatf) {
        let axis = pose.axis
        // A forearm that lies along the shaft says little about where the knuckles go, so the last answer counts more.
        let chest = turns[Skeleton.Trunk.chest.rawValue]
        let fresh = normalize(forearm)
        let easy = square(wrists[side.rawValue].map { mix(chest.act($0), fresh, t: settle) } ?? fresh, to: axis)
        let hold = normalize(cross(pose.face, axis) * 0.35 - pose.face)
        let off = atan2(dot(cross(easy, hold), axis), dot(easy, hold))
        let point = simd_quatf(angle: sin(off) * (side == .right ? 0.50 : 0.22), axis: axis).act(easy)
        let elbow = skeleton[side, .elbow]
        let built = square(skeleton[side, .hand] - elbow, to: [1, 0, 0])
        let turn = slack(side, axis, fresh) * simd_quatf(basis(axis, point) * basis([1, 0, 0], built).transpose)
        let grip = Skeleton.shaft + V3(side.sign * PaddlePose.gripReach, 0, 0)
        return (pose.grip(side) + turn.act(skeleton[side, .hand] - grip), turn)
    }

    /// A fist opens a little and lets the shaft lie across the palm before the wrist bends to its limit.
    private func slack(_ side: Side, _ axis: V3, _ forearm: V3) -> simd_quatf {
        let thumb = axis * -side.sign
        let tilt = asin(min(1, max(-1, dot(thumb, forearm))))
        let past = tilt < -0.25 ? tilt + 0.25 : max(0, tilt - 0.55)
        let hinge = cross(forearm, thumb)
        guard past != 0, length_squared(hinge) > 1e-5 else { return .still }
        return simd_quatf(angle: 0.26 * tanh(past / 0.26), axis: normalize(hinge))
    }

    private mutating func arm(_ dt: Float, _ side: Side, _ pose: PaddlePose) {
        clavicle(side, pose)
        let i = side.rawValue
        let chest = turns[Skeleton.Trunk.chest.rawValue]
        let arm = solver(side)
        let shoulder = places[Skeleton.index(side, .shoulder)]
        let before = elbows[i].map(chest.act)
        var hold = wrist(side, pose, along: pose.grip(side) - shoulder - (before ?? [0, -1, 0]) * arm.upper)
        var task = ArmSolver.Task(
            shoulder: shoulder, wrist: hold.place, thumb: pose.axis * -side.sign, chest: chest,
            ribs: places[Skeleton.Trunk.ribs.rawValue] + chest.act([0, 0.04, -0.03]))
        let from = before ?? V3(side.sign * 0.4, -1, 0.3)
        let goal = arm.best(task, from: from).angle
        var swing = goal
        if before != nil {
            swings[i] += (goal * 900 - swings[i] * 60) * min(dt, 0.02)
            swing = min(abs(goal), max(-abs(goal), swings[i] * dt))
        }
        var elbow = arm.place(task, from: from, swing).elbow
        for _ in 0..<3 {
            hold = wrist(side, pose, along: hold.place - elbow)
            // Out of reach, in a tumble under water, the hand slips. Bones never stretch.
            let line = hold.place - shoulder
            hold.place = shoulder + line * min(1, 0.997 * (arm.upper + arm.lower) / length(line))
            task.wrist = hold.place
            elbow = arm.place(task, from: elbow - shoulder, 0).elbow
        }
        let way = normalize(hold.place - shoulder)
        let bend = square(elbow - shoulder, to: way)
        let forearm = hold.place - elbow
        // A straight arm has no elbow to go by, so some of the last bend stays in.
        elbows[i] = chest.inverse.act(normalize(normalize(elbow - shoulder) + bend * 0.25))
        let lean = normalize(forearm)
        let across = square(wrists[i].map { mix(chest.act($0), lean, t: settle) } ?? lean, to: pose.axis)
        wrists[i] = chest.inverse.act(across)
        let hinge = cross(bend, way)
        let upper = elbow - shoulder
        let (s, e, h) = (skeleton[side, .shoulder], skeleton[side, .elbow], skeleton[side, .hand])
        let builtHinge = cross(e - s, h - e)
        let upperTurn = simd_quatf(basis(upper, hinge) * basis(e - s, builtHinge).transpose)
        let lowerTurn = simd_quatf(basis(forearm, hinge) * basis(h - e, builtHinge).transpose)
        set(side, .shoulder, upperTurn, shoulder)
        set(side, .elbow, lowerTurn, elbow)
        set(side, .hand, hold.turn, hold.place)
    }

    /// Skin and sleeves wring gradually along the arm instead of at a joint.
    private mutating func drape(_ side: Side) {
        func now(_ bone: Skeleton.Arm) -> (turn: simd_quatf, place: V3) {
            (turns[Skeleton.index(side, bone)], places[Skeleton.index(side, bone)])
        }
        let (blade, upper, lower, hand) = (now(.clavicle), now(.shoulder), now(.elbow), now(.hand))
        let along = normalize(lower.place - upper.place)
        let forearm = normalize(hand.place - lower.place)
        set(side, .shoulder, roll(upper.turn * blade.turn.inverse, about: along, -0.6) * upper.turn, upper.place)
        set(
            side, .upper, upper.turn,
            upper.place + upper.turn.act(skeleton[side, .upper] - skeleton[side, .shoulder]))
        set(
            side, .forearm, roll(hand.turn * lower.turn.inverse, about: forearm, 0.55) * lower.turn,
            lower.place + lower.turn.act(skeleton[side, .forearm] - skeleton[side, .elbow]))
    }

    private mutating func set(_ side: Side, _ bone: Skeleton.Arm, _ turn: simd_quatf, _ place: V3) {
        let i = Skeleton.index(side, bone)
        turns[i] = turn
        places[i] = place
    }
}

/// Axes: `along`, the part of `hint` square to it, and their cross product.
private func basis(_ along: V3, _ hint: V3) -> simd_float3x3 {
    let x = normalize(along)
    let y = square(hint, to: x)
    return simd_float3x3(x, y, cross(x, y))
}

/// The part of `turn` that rolls about `axis`, scaled by `share`.
private func roll(_ turn: simd_quatf, about axis: V3, _ share: Float) -> simd_quatf {
    let q = turn.real < 0 ? -turn : turn
    return simd_quatf(angle: 2 * atan2(dot(q.imag, axis), q.real) * share, axis: axis)
}

extension simd_quatf {
    fileprivate static let still = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)

    init(vector: V3) {
        let angle = simd_length(vector)
        self = angle > 1e-6 ? simd_quatf(angle: angle, axis: vector / angle) : .still
    }
}
