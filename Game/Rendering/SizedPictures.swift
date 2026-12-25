import Metal

/// Keeps what was made for the last few sizes the scene was drawn at. The share that is drawn moves up and down by
/// the same steps, and new pictures would cost the frame that needs them its time.
struct SizedPictures<Pictures> {
    /// Enough to fall two steps and come back.
    private static var room: Int { 3 }
    /// The latest used comes last.
    private var kept: [(width: Int, height: Int, pictures: Pictures)] = []

    var last: Pictures? { kept.last?.pictures }

    /// Returns whether the size is another than before.
    @discardableResult
    mutating func select(_ width: Int, _ height: Int, _ make: () throws -> Pictures) rethrows -> Bool {
        let index = kept.lastIndex { $0.width == width && $0.height == height }
        if let index, index == kept.count - 1 { return false }
        let next = try index.map { kept.remove(at: $0) } ?? (width, height, make())
        kept.append(next)
        if kept.count > Self.room { kept.removeFirst() }
        return true
    }

    mutating func forget() { kept = [] }
}
