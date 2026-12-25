import EngineCore
import simd

/// The four side planes of a view, facing inwards. Places are metres from the eye.
struct ViewSides {
    private let planes: [V4]
    private var opening: BoathouseOpening?

    /// From inside the boathouse only what stands before the open doors shows.
    init(_ clip: Matrix, through opening: BoathouseOpening? = nil) {
        self.opening = opening
        let rows = clip.transpose
        planes = [
            rows.columns.3 + rows.columns.0, rows.columns.3 - rows.columns.0, rows.columns.3 + rows.columns.1,
            rows.columns.3 - rows.columns.1,
        ].map { $0 / length(simd_make_float3($0)) }
    }

    /// The same sides in the axes of what `place` puts into the world, for boxes there. They lose their length.
    func inside(_ place: Matrix) -> ViewSides { ViewSides(planes: planes.map { $0 * place }) }

    private init(planes: [V4]) { self.planes = planes }

    /// For a shader.
    var each: (V4, V4, V4, V4) { (planes[0], planes[1], planes[2], planes[3]) }

    func sees(_ middle: V3, reach: Float) -> Bool {
        planes.allSatisfy { dot($0, V4(middle, 1)) > -reach } && opening?.shows(middle, reach: reach) != false
    }

    /// Whether anything between these balls may show. Their radius stands in w.
    func sees(_ balls: [V4]) -> Bool {
        planes.allSatisfy { side in balls.contains { dot(side, V4(simd_make_float3($0), 1)) > -$0.w } }
    }

    /// Whether any of an upright box may show.
    func sees(low: V3, high: V3) -> Bool {
        let middle = V4((low + high) * 0.5, 1)
        let half = (high - low) * 0.5
        return planes.allSatisfy { dot($0, middle) > -dot(abs(simd_make_float3($0)), half) }
            && opening?.shows(simd_make_float3(middle), reach: length(SIMD2(half.x, half.z))) != false
    }
}
