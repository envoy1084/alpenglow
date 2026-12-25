import EngineCore
import simd

/// Tells whether the lake mirrors any of the paddler. From the seat their image mostly lies under the picture.
enum PaddlerImage {
    /// The legs are inside the hull, which is all the lake sees of them.
    private static let aboveDeck: [Int] = {
        let legs = Side.allCases.flatMap { side in
            [Skeleton.Secondary.thigh, .knee, .foot].map { $0.index(side) }
        }
        return (0..<Skeleton.count).filter { $0 != Skeleton.Trunk.hull.rawValue && !legs.contains($0) }
    }()
    /// Metres from the nearest of these joints to the farthest point of cloth, vest and spray deck, with some to spare.
    private static let reach: Float = 0.42

    /// `boat` takes kayak axes to metres from the eye.
    static func isSeen(_ body: Body, boat: Matrix, in view: ViewSides) -> Bool {
        aboveDeck.contains { view.sees(simd_make_float3(boat * V4(body.places[$0], 1)), reach: reach) }
    }
}
