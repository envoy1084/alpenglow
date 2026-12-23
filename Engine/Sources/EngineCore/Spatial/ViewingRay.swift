import simd

/// Positive distances are measured from the eye, in units of the current space.
public struct ViewingRay {
    public let origin: V3
    public let direction: V3

    public init(origin: V3, direction: V3) {
        precondition(length_squared(direction) > 0)
        self.origin = origin
        self.direction = normalize(direction)
    }

    public func transformed(by matrix: Matrix) -> ViewingRay {
        let p = matrix * V4(origin, 1)
        let d = matrix * V4(direction, 0)
        return ViewingRay(origin: V3(p.x, p.y, p.z), direction: V3(d.x, d.y, d.z))
    }

    public func point(at distance: Float) -> V3 { origin + direction * distance }

    /// A ray inside the sphere encounters its exit surface first.
    public func intersection(center: V3, radius: Float) -> Float? {
        let offset = center - origin
        let along = dot(offset, direction)
        let delta = radius * radius - length_squared(offset - direction * along)
        guard delta >= 0 else { return nil }
        let chord = sqrt(delta)
        if along >= chord { return along - chord }
        return along + chord >= 0 ? along + chord : nil
    }

    public func intersection(point: V3, normal: V3) -> Float? {
        let alignment = dot(direction, normal)
        guard abs(alignment) > 0.00001 else { return nil }
        let t = dot(point - origin, normal) / alignment
        return t >= 0 ? t : nil
    }
}
