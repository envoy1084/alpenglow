import Metal
import simd

/// Concentric square rings for a camera-relative height field. Each vertex supplies local XZ, grid spacing and
/// half-extent, in metres. Snap each ring to twice its spacing around the eye, and its outer edge to the next
/// spacing in the vertex shader to close the seams. The triangles lie in square patches, nearest ring first, so
/// that a view can leave out what it does not see.
public struct TerrainClipmap {
    public struct Patch {
        /// Corners in local XZ, before the ring is snapped.
        public let low, high: SIMD2<Float>
        public let spacing: Float
        let triangles: Range<Int>
    }

    private static let side = 32
    public let mesh: IndexedMesh
    public let patches: [Patch]

    public init(device: MTLDevice, halfCells: Int, spacing: Float, levels: Int) throws {
        precondition(halfCells >= 4 && halfCells.isMultiple(of: 2) && spacing > 0 && levels > 0)
        let side = halfCells * 2 + 1
        // Rings snap to their own grid, so each one reaches a cell under the ring inside it.
        let inner = halfCells / 2 - 1
        let hole = -inner..<inner
        var points: [SIMD4<Float>] = []
        var triangles: [UInt32] = []
        var patches: [Patch] = []
        points.reserveCapacity(side * side * levels)
        triangles.reserveCapacity(6 * side * side + (levels - 1) * 18 * halfCells * halfCells)
        var step = spacing
        for level in 0..<levels {
            let radius = Float(halfCells) * step
            let base = points.count
            for z in -halfCells...halfCells {
                for x in -halfCells...halfCells {
                    points.append(SIMD4(Float(x) * step, Float(z) * step, step, radius))
                }
            }
            for top in stride(from: -halfCells, to: halfCells, by: Self.side) {
                for left in stride(from: -halfCells, to: halfCells, by: Self.side) {
                    let first = triangles.count / 3
                    let (bottom, right) = (min(halfCells, top + Self.side), min(halfCells, left + Self.side))
                    for z in top..<bottom {
                        for x in left..<right where level == 0 || !hole.contains(x) || !hole.contains(z) {
                            let a = UInt32(base + (z + halfCells) * side + x + halfCells)
                            let b = a + UInt32(side)
                            triangles.append(contentsOf: [a, b, a + 1, a + 1, b, b + 1])
                        }
                    }
                    guard triangles.count / 3 > first else { continue }
                    patches.append(
                        Patch(
                            low: SIMD2(Float(left), Float(top)) * step,
                            high: SIMD2(Float(right), Float(bottom)) * step, spacing: step,
                            triangles: first..<triangles.count / 3))
                }
            }
            step *= 2
        }
        mesh = try IndexedMesh(device: device, name: "Terrain clipmap", vertices: points, triangles: triangles)
        self.patches = patches
    }

    /// Draws the patches that `seen` holds for, given the corners each covers around `eye` in world XZ and its
    /// spacing.
    public func draw(
        _ encoder: MTLRenderCommandEncoder, around eye: SIMD2<Float>,
        where seen: (_ low: SIMD2<Float>, _ high: SIMD2<Float>, _ spacing: Float) -> Bool
    ) {
        var run = 0..<0
        for patch in patches {
            let snap = 2 * patch.spacing
            let centre = (eye / snap).rounded(.down) * snap
            // The folded rim moves a point by up to one cell.
            guard seen(centre + patch.low - patch.spacing, centre + patch.high + patch.spacing, patch.spacing)
            else { continue }
            if run.upperBound == patch.triangles.lowerBound {
                run = run.lowerBound..<patch.triangles.upperBound
            } else {
                mesh.draw(encoder, triangles: run)
                run = patch.triangles
            }
        }
        mesh.draw(encoder, triangles: run)
    }
}
