import EngineCore
import Foundation
import simd

/// Turns what an animal is doing into one matrix per bone, in the animal's own axes.
struct AnimalRig {
    private let bones: [AnimalModel.Bone]
    /// Angle of each neck bone above level at rest.
    private let neck: [Float]

    init(_ model: AnimalModel) {
        bones = model.bones
        neck = (1...5).map { i in
            guard model.bones.count > i + 1 else { return 0 }
            let d = model.bones[i + 1].head - model.bones[i].head
            return length(d) > 1e-5 ? atan2(d.y, -d.z) : 0
        }
    }

    private func chain(_ turns: [Int: Matrix]) -> [Matrix] {
        var result: [Matrix] = []
        result.reserveCapacity(bones.count)
        for (index, bone) in bones.enumerated() {
            let parent = bone.parent < 0 ? identity : result[bone.parent]
            guard let turn = turns[index] else {
                result.append(parent)
                continue
            }
            result.append(parent * translation(bone.head) * turn * translation(-bone.head))
        }
        return result
    }

    private static func pitch(_ a: Float) -> Matrix { rotation(a, [1, 0, 0]) }
    private static func yaw(_ a: Float) -> Matrix { rotation(-a, [0, 1, 0]) }
    private static func roll(_ a: Float) -> Matrix { rotation(a, [0, 0, 1]) }

    func pose(_ gesture: Gesture) -> [Matrix] {
        switch gesture {
        case .bird(let g): return bird(g)
        case .grazer(let g): return grazer(g)
        case .insect(let beat, let swing): return insect(beat, swing)
        case .fish: return [identity]
        }
    }

    private func bird(_ g: BirdGesture) -> [Matrix] {
        var turns: [Int: Matrix] = [:]
        // Aim every neck bone at a blend of poses, then hand each the turn its parent has not made yet.
        let ahead: [Float] = [0.05, 0.10, 0.08, 0.03]
        let below: [Float] = [-0.5, -1.15, -1.45, -1.55]
        var made: Float = 0
        for i in 0..<4 {
            var aim = neck[i]
            aim += (ahead[i] - aim) * g.stretch
            aim += (below[i] - aim) * g.reach
            aim += ([1.9, 2.3, 2.7, 2.9][i] - aim) * g.tuck * 0.75
            let turn = aim - neck[i]
            turns[i + 1] = Self.yaw(g.glance.x * 0.2 + g.tuck * 0.35) * Self.pitch(turn - made)
            made = turn
        }
        // The head stays level unless it reaches down or tucks under a wing.
        let nod = -made + g.glance.y - 1.25 * g.reach
        turns[5] = Self.yaw(g.glance.x * 0.55 + g.tuck * 1.5) * Self.pitch(nod)
        turns[6] = Self.pitch(-g.gape)
        turns[7] = Self.pitch(g.tail)
        turns[8] = scaled(max(0.001, 1 - g.open * 1.6))
        for (first, side) in [(9, Float(-1)), (15, Float(1))] {
            wing(&turns, g, first, side)
            let phase = g.step + (side < 0 ? 0 : .pi)
            let swing = sin(phase) * g.stride
            // The foot closes on the way forward and opens to push.
            let lift = max(0, cos(phase)) * g.stride
            turns[first + 3] = Self.pitch(-g.trail * 1.0 + swing * 0.7)
            turns[first + 4] = Self.pitch(-g.trail * 0.9 + swing * 0.5 - lift * 0.9)
            turns[first + 5] = Self.pitch(-g.trail * 1.1 - swing * 0.6 - lift * 0.6)
        }
        return chain(turns)
    }

    private func scaled(_ s: Float) -> Matrix { Matrix(diagonal: [s, s, s, 1]) }

    private func wing(_ turns: inout [Int: Matrix], _ g: BirdGesture, _ first: Int, _ side: Float) {
        guard g.open > 0.01 else {
            for i in 0..<3 { turns[first + i] = scaled(0.001) }
            return
        }
        // The hand trails the arm by a fifth of a beat, and the wing folds a little on the way up.
        let arm = sin(g.beat) * g.swing + g.raise
        let hand = sin(g.beat - 0.9) * g.swing * 0.55 + g.raise * 0.3
        let rising = max(0, cos(g.beat)) * min(1, g.swing * 1.4)
        let back = rising * 0.55 + g.sweep
        let twist = -cos(g.beat) * min(0.5, g.swing * 0.35)
        turns[first] =
            Self.roll(side * arm) * rotation(side * -(back * 0.30), [0, 1, 0])
            * Self.pitch(g.dry * 1.17 - twist * 0.3)
            * scaled(max(0.001, g.open))
        turns[first + 1] =
            Self.roll(side * (hand * 0.35 - rising * 0.35)) * rotation(side * back * 0.55, [0, 1, 0])
        turns[first + 2] =
            Self.roll(side * hand * 0.75) * rotation(side * -(back * 1.15 + g.dry * 0.64), [0, 1, 0])
            * Self.pitch(-twist)
    }

    /// Bones: body, neck, neckTop, head, jaw, tail, then upper, lower and foot of each leg from front left.
    private func grazer(_ g: GrazerGesture) -> [Matrix] {
        var turns: [Int: Matrix] = [
            1: Self.yaw(g.glance * 0.3) * Self.pitch(-g.graze * 0.95),
            2: Self.yaw(g.glance * 0.3) * Self.pitch(-g.graze * 0.55),
            3: Self.yaw(g.glance * 0.4) * Self.pitch(g.graze * 0.55),
            4: Self.pitch(-g.chew),
            5: Self.roll(g.tail) * Self.pitch(-abs(g.tail) * 0.3),
        ]
        for leg in 0..<4 {
            // A walk: left hind, left fore, right hind, right fore.
            let phase = g.step + [Float(0.25), 0.75, 0, 0.5][leg] * 2 * .pi
            let swing = sin(phase) * g.stride
            let lift = max(0, cos(phase)) * g.stride
            let hind: Float = leg > 1 ? -1 : 1
            turns[6 + leg * 3] = Self.pitch(swing * 0.75 + lift * 0.35 * hind)
            turns[7 + leg * 3] = Self.pitch(-lift * 1.1 * hind - swing * 0.15)
            turns[8 + leg * 3] = Self.pitch(-lift * 0.9)
        }
        return chain(turns)
    }

    private func insect(_ beat: Float, _ swing: Float) -> [Matrix] {
        var turns: [Int: Matrix] = [:]
        for i in 1..<bones.count {
            let side: Float = i % 2 == 1 ? -1 : 1
            turns[i] = Self.roll(side * sin(beat + (i > 2 ? 2.2 : 0)) * swing)
        }
        return chain(turns)
    }
}
