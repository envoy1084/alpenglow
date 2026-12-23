import Metal

/// Immutable triangle buffers for shaders that fetch attributes by vertex ID.
/// The caller owns the vertex layout. Indices are unsigned 32-bit values.
public struct IndexedMesh {
    public let vertices: MTLBuffer
    public let indices: MTLBuffer
    public let count: Int

    public init<Vertex: BitwiseCopyable>(
        device: MTLDevice, name: String, vertices: [Vertex], triangles: [UInt32]
    ) throws {
        self = try vertices.withUnsafeBytes { points in
            try triangles.withUnsafeBufferPointer { faces in
                try IndexedMesh(
                    device: device, name: name, vertices: points,
                    stride: MemoryLayout<Vertex>.stride, triangles: faces)
            }
        }
    }

    /// Upload a mapped, interleaved vertex block and aligned triangle indices.
    public init(
        device: MTLDevice, name: String, vertices: UnsafeRawBufferPointer, stride: Int,
        triangles: UnsafeBufferPointer<UInt32>
    ) throws {
        guard stride > 0, !vertices.isEmpty, vertices.count.isMultiple(of: stride),
            !triangles.isEmpty, triangles.count.isMultiple(of: 3),
            let v = vertices.baseAddress, let i = triangles.baseAddress,
            let largest = triangles.max(), Int(largest) < vertices.count / stride
        else { throw MetalFailure.invalidMesh(name) }
        guard let points = device.makeBuffer(bytes: v, length: vertices.count),
            let faces = device.makeBuffer(bytes: i, length: triangles.count * MemoryLayout<UInt32>.stride)
        else { throw MetalFailure.allocation(name) }
        points.label = "\(name) vertices"
        faces.label = "\(name) triangles"
        self.vertices = points
        indices = faces
        count = triangles.count
    }

    public func draw(
        _ encoder: MTLRenderCommandEncoder, vertexSlot: Int = 1, instances: Int = 1,
        triangles: Range<Int>? = nil
    ) {
        let selection = triangles ?? (0..<(count / 3))
        precondition(selection.lowerBound >= 0 && selection.upperBound <= count / 3)
        guard !selection.isEmpty else { return }
        encoder.setVertexBuffer(vertices, offset: 0, index: vertexSlot)
        encoder.drawIndexedPrimitives(
            type: .triangle, indexCount: selection.count * 3, indexType: .uint32,
            indexBuffer: indices, indexBufferOffset: selection.lowerBound * 3 * MemoryLayout<UInt32>.stride,
            instanceCount: instances)
    }
}
