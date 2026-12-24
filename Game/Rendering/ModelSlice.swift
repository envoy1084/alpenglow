import EngineCore
import simd

/// A piece of a part of a model, so that what lies outside a view is not sent. From the seat half of the boat is
/// behind the eye.
struct ModelSlice {
    let triangles: Range<Int>
    /// Corners of a box around it, in the model's axes about the part's origin.
    let low, high: V3

    /// Fewer triangles are not worth a draw of their own.
    private static let least = 1024
    private static let most = 40

    /// Sorts the triangles of a part along its longest side and cuts them there. Within a slice they keep their
    /// order, which suits the GPU's store of finished vertices.
    static func cut(_ indices: UnsafeMutableBufferPointer<UInt32>, _ part: Range<Int>, at place: (UInt32) -> V3)
        -> [ModelSlice]
    {
        guard !part.isEmpty else { return [] }
        let old = Array(indices[(part.lowerBound * 3)..<(part.upperBound * 3)])
        var boxes = [(low: V3, high: V3)]()
        boxes.reserveCapacity(part.count)
        var (low, high) = (V3(repeating: .infinity), V3(repeating: -.infinity))
        for first in stride(from: 0, to: old.count, by: 3) {
            let (a, b, c) = (place(old[first]), place(old[first + 1]), place(old[first + 2]))
            let box = (low: simd_min(a, simd_min(b, c)), high: simd_max(a, simd_max(b, c)))
            (low, high) = (simd_min(low, box.low), simd_max(high, box.high))
            boxes.append(box)
        }
        let size = high - low
        let axis = size.x >= max(size.y, size.z) ? 0 : size.y >= size.z ? 1 : 2
        let count = min(most, part.count / least + 1)
        let scale = Float(count) / max(size[axis], 1e-6)
        let bins = boxes.map { box in
            min(count - 1, max(0, Int(((box.low[axis] + box.high[axis]) / 2 - low[axis]) * scale)))
        }
        var starts = [Int](repeating: 0, count: count + 1)
        for bin in bins { starts[bin + 1] += 1 }
        for bin in 0..<count { starts[bin + 1] += starts[bin] }
        var next = starts
        var found = [(low: V3, high: V3)](
            repeating: (V3(repeating: .infinity), V3(repeating: -.infinity)), count: count)
        for (triangle, bin) in bins.enumerated() {
            let to = (part.lowerBound + next[bin]) * 3
            for corner in 0..<3 { indices[to + corner] = old[triangle * 3 + corner] }
            next[bin] += 1
            found[bin] = (
                simd_min(found[bin].low, boxes[triangle].low), simd_max(found[bin].high, boxes[triangle].high)
            )
        }
        return (0..<count).filter { starts[$0] < starts[$0 + 1] }.map {
            ModelSlice(
                triangles: (part.lowerBound + starts[$0])..<(part.lowerBound + starts[$0 + 1]),
                low: found[$0].low, high: found[$0].high)
        }
    }
}
