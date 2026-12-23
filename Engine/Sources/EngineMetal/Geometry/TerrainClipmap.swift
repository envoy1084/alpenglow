import Metal

extension IndexedMesh {
    /// Concentric square rings for a camera-relative height field. Each vertex
    /// supplies local XZ, grid spacing and half-extent, in metres. Snap the
    /// outer edge to the next spacing in the vertex shader to close the seams.
    public static func terrainClipmap(
        device: MTLDevice, halfCells: Int, spacing: Float, levels: Int
    ) throws -> IndexedMesh {
        precondition(halfCells >= 4 && halfCells.isMultiple(of: 2) && spacing > 0 && levels > 0)
        let side = halfCells * 2 + 1
        // Rings snap to their own grid, so each one reaches a cell under the ring inside it.
        let inner = halfCells / 2 - 1
        var points: [SIMD4<Float>] = []
        var triangles: [UInt32] = []
        points.reserveCapacity(side * side * levels)
        triangles.reserveCapacity(6 * side * side + (levels - 1) * 18 * halfCells * halfCells)
        var step = spacing
        for level in 0..<levels {
            let radius = Float(halfCells) * step
            for z in -halfCells...halfCells {
                for x in -halfCells...halfCells {
                    let a = UInt32(points.count)
                    points.append(SIMD4(Float(x) * step, Float(z) * step, step, radius))
                    if x == halfCells || z == halfCells { continue }
                    if level != 0 && (-inner..<inner).contains(x) && (-inner..<inner).contains(z) { continue }
                    let b = a + UInt32(side)
                    triangles.append(contentsOf: [a, b, a + 1, a + 1, b, b + 1])
                }
            }
            step *= 2
        }
        return try IndexedMesh(device: device, name: "Terrain clipmap", vertices: points, triangles: triangles)
    }
}
