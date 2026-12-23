import EngineCore
import Foundation
import simd

/// Bends a figure into a pose: the trunk by angles, hands and feet by where they should be.
struct Stance {
    let figure: Figure
    private var turns = [simd_quatf](repeating: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), count: Figure.bones)
    private var places: [V3]

    /// Trunk angles in radians: ahead, to the left, and leaning to the right.
    struct Trunk {
        var bow: Float = 0
        var twist: Float = 0
        var lean: Float = 0
    }

    init(_ figure: Figure, pelvis: V3, base: simd_quatf, trunk: Trunk, gaze: SIMD2<Float>) {
        self.figure = figure
        places = figure.joints
        places[0] = pelvis
        turns[0] = base
        for (bone, share) in [(1, Float(0.45)), (2, 0.55)] {
            turns[bone] =
                turns[bone - 1]
                * Self.turn(-trunk.bow * share, trunk.twist * share, -trunk.lean * share)
            follow(bone, bone - 1)
        }
        turns[3] = turns[2] * Self.turn(gaze.y * 0.4 + trunk.bow * 0.3, gaze.x * 0.4, 0)
        follow(3, 2)
        turns[4] = turns[3] * Self.turn(gaze.y * 0.6 + trunk.bow * 0.4, gaze.x * 0.6, 0)
        follow(4, 3)
        for side in Side.allCases {
            let blade = Figure.index(side, .clavicle)
            turns[blade] = turns[2]
            follow(blade, 2)
            follow(blade + 1, blade)
            follow(Figure.index(side, .thigh), 0)
        }
    }

    private static func turn(_ up: Float, _ left: Float, _ roll: Float) -> simd_quatf {
        simd_quatf(angle: left, axis: [0, 1, 0]) * simd_quatf(angle: up, axis: [1, 0, 0])
            * simd_quatf(angle: roll, axis: [0, 0, 1])
    }

    private mutating func follow(_ bone: Int, _ parent: Int) {
        places[bone] = places[parent] + turns[parent].act(figure.joints[bone] - figure.joints[parent])
    }

    func shoulder(_ side: Side) -> V3 { places[Figure.index(side, .upper)] }

    /// Puts the wrist at `goal`, the elbow towards `pole`.
    mutating func reach(_ side: Side, _ goal: V3, elbow pole: V3) {
        let root = Figure.index(side, .upper)
        // The shoulder blade rises with a high hand.
        let rise = max(0, goal.y - places[root].y) * 0.5
        let blade = root - 1
        turns[blade] = turns[2] * simd_quatf(angle: side.sign * min(0.45, rise), axis: [0, 0, 1])
        follow(root, blade)
        bend(root, goal, pole, built: [0, 0, 1])
        turns[root + 2] = turns[root + 1]
        follow(root + 2, root + 1)
    }

    /// Closes the hand round a bar through `bar` that runs along `axis`, with the palm towards `palm`.
    mutating func grip(_ side: Side, _ bar: V3, along axis: V3, palm: V3, elbow pole: V3) {
        let hand = Figure.index(side, .hand)
        let built = figure.hands[side.rawValue]
        var forearm = bar - places[hand - 2]
        for _ in 0..<3 {
            let ahead = normalize(forearm - axis * dot(forearm, axis))
            let across = dot(cross(axis, ahead), palm) < 0 ? axis : -axis
            let turn = Self.align(built[0], built[1], ahead, across)
            // The bar lies in the bend of the fingers.
            reach(side, bar - turn.act(built[0] * 0.088 + built[2] * 0.030) * figure.scale, elbow: pole)
            turns[hand] = turn
            forearm = places[hand] - places[hand - 1]
        }
    }

    /// Puts the ankle at `goal`. The foot keeps `flat`.
    mutating func plant(_ side: Side, _ goal: V3, knee pole: V3, flat: simd_quatf) {
        let root = Figure.index(side, .thigh)
        bend(root, goal, pole, built: [0, 0, -1])
        follow(root + 2, root + 1)
        turns[root + 2] = flat
    }

    private mutating func bend(_ root: Int, _ goal: V3, _ pole: V3, built: V3) {
        let j = figure.joints
        let a = distance(j[root], j[root + 1])
        let b = distance(j[root + 1], j[root + 2])
        let way = goal - places[root]
        let far = min((a + b) * 0.995, max(abs(a - b) + 0.05, length(way)))
        let ahead = normalize(way)
        let side = normalize(pole - ahead * dot(pole, ahead))
        let x = (a * a - b * b + far * far) / (2 * far)
        let middle = places[root] + ahead * x + side * max(0, a * a - x * x).squareRoot()
        let end = places[root] + ahead * far
        turns[root] = Self.align(j[root + 1] - j[root], built, middle - places[root], side)
        turns[root + 1] = Self.align(j[root + 2] - j[root + 1], built, end - middle, side)
        places[root + 1] = middle
        places[root + 2] = end
    }

    private static func align(_ from: V3, _ fromSide: V3, _ to: V3, _ toSide: V3) -> simd_quatf {
        func basis(_ along: V3, _ side: V3) -> simd_float3x3 {
            let x = normalize(along)
            let y = normalize(side - x * dot(side, x))
            return simd_float3x3(x, y, cross(x, y))
        }
        return simd_quatf(basis(to, toSide) * basis(from, fromSide).transpose)
    }

    /// From the built pose to now, one matrix per bone.
    var bones: [Matrix] {
        (0..<Figure.bones).map {
            translation(places[$0]) * Matrix(turns[$0]) * translation(-figure.joints[$0])
        }
    }
}
