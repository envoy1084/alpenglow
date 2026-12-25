import EngineMetal
import Metal

extension MTLFunctionConstantValues {
    /// For one pass of the wave transform over lines of `points`. See Shaders/Water/Transform.h.
    static func waves(_ points: Int, columns: Bool, inverse: Bool, fresh: Bool = false) -> Self {
        let values = Self()
        var (points, columns, inverse, fresh) = (Int32(points), columns, inverse, fresh)
        values.setConstantValue(&points, type: .int, index: 0)
        values.setConstantValue(&columns, type: .bool, index: 1)
        values.setConstantValue(&inverse, type: .bool, index: 2)
        values.setConstantValue(&fresh, type: .bool, index: 3)
        return values
    }
}

extension MTLComputeCommandEncoder {
    /// Transforms `lines`, or as many as they have points, with `signals` complex numbers at each point.
    func transform(_ kernel: MTLComputePipelineState, points: Int, signals: Int, lines: Int? = nil) {
        setComputePipelineState(kernel)
        for index in 0..<2 { setThreadgroupMemoryLength(points * signals * 8, index: index) }
        dispatchThreadgroups(
            MTLSize(width: lines ?? points, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: points / 4, height: 1, depth: 1))
        for index in 0..<2 { setThreadgroupMemoryLength(0, index: index) }
    }
}
