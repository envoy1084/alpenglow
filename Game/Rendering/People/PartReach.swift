import Dispatch
import EngineCore
import simd

/// Where its bones can carry a part of a person, so that a part no view shows is not sent. From the seat most of the
/// paddler lies beside the picture.
struct PartReach {
    /// Holds some points of the part that `bone` moves, as far from `middle` as in the built pose.
    private struct Ball {
        let bone: Int
        let middle: V3
        /// Metres, the way the cloth may fold included.
        let radius: Float
    }

    private struct Cell: Hashable {
        let bone: Int
        let isFolding: Bool
        let place: SIMD3<Int32>
    }

    private struct Box {
        var low, high: V3

        mutating func take(_ place: V3) {
            low = simd_min(low, place)
            high = simd_max(high, place)
        }
    }

    /// One ball around all that a bone moves reaches past the eye, which sits a hand's width from the vest.
    private static let cell: Float = 0.12

    /// Metres for a sleeve that swings or is pushed off the arm, and for points between two bones, which move along
    /// an arc and not straight across.
    private static let spare: Float = 0.08
    /// Bytes of `PersonVertex` in Shaders/People/Person.metal, and where in it the eight bones and their weights stand.
    private static let (stride, bones, weights) = (48, 24, 32)

    private let balls: [Ball]

    /// One for each of `parts`, side by side: a person has a million points, and the lobby waits for them.
    static func all(
        of parts: [Slice<UnsafeBufferPointer<UInt32>>], points: UnsafeRawBufferPointer, folding: Range<Int>,
        fold: Float
    ) -> [PartReach] {
        var reaches = [PartReach?](repeating: nil, count: parts.count)
        reaches.withUnsafeMutableBufferPointer { slots in
            nonisolated(unsafe) let (slots, points, parts) = (slots, points, parts)
            DispatchQueue.concurrentPerform(iterations: parts.count) {
                slots[$0] = PartReach(points: points, indices: parts[$0], folding: folding, fold: fold)
            }
        }
        return reaches.compactMap { $0 }
    }

    /// The points `folding` move by up to `fold` metres on their bones.
    private init(
        points: UnsafeRawBufferPointer, indices: Slice<UnsafeBufferPointer<UInt32>>, folding: Range<Int>,
        fold: Float
    ) {
        var boxes: [Cell: Box] = [:]
        var isTaken = [Bool](repeating: false, count: Int(indices.max() ?? 0) + 1)
        for index in indices where !isTaken[Int(index)] {
            isTaken[Int(index)] = true
            let at = Int(index) * Self.stride
            func number(_ slot: Int) -> Float {
                points.loadUnaligned(fromByteOffset: at + slot * 4, as: Float.self)
            }
            let place = V3(number(0), number(1), number(2))
            let corner = SIMD3<Int32>(place / Self.cell, rounding: .down)
            for k in 0..<8 where points[at + Self.weights + k] > 0 {
                let cell = Cell(
                    bone: Int(points[at + Self.bones + k]), isFolding: folding.contains(Int(index)),
                    place: corner)
                boxes[cell, default: Box(low: place, high: place)].take(place)
            }
        }
        balls = boxes.map { cell, box in
            Ball(
                bone: cell.bone, middle: (box.low + box.high) / 2,
                radius: distance(box.low, box.high) / 2 + Self.spare + (cell.isFolding ? fold : 0))
        }
    }

    /// `bones` take the built pose to metres from the eye.
    func isSeen(in view: ViewSides, bones: [Matrix]) -> Bool {
        view.sees(balls.map { V4(simd_make_float3(bones[$0.bone] * V4($0.middle, 1)), $0.radius) })
    }
}
