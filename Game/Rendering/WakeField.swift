import EngineCore
import EngineMetal
import Metal
import simd

/// Waves, foam and whirls the boat makes, on a square of lake that follows it.
final class WakeField {
    static let width: Float = 40.96
    private static let points = 1024

    /// Water pushed by a blade or the bow. Mirrors `Push` in Shaders/Wake.metal.
    struct Push {
        var place: V4
        var force: V4
    }

    /// Where the hull presses on the lake. Mirrors `Hull` in Shaders/Wake.metal.
    struct Hull {
        var place: V4
        var shape: V4
        var motion: V4
    }

    /// A whirl left by a blade: XZ, core radius, circulation in m2/s.
    struct Swirl {
        var place: V4
    }

    private let disturb, forwardRows, forwardColumns, backRows, backColumns, move, carry,
        keep: MTLComputePipelineState
    private let pool, spectrum, moved: MTLTexture
    private var spare: MTLTexture
    /// Height and slope.
    let shape: MTLTexture
    /// Foam, calmed water and flow.
    private(set) var trail: MTLTexture
    /// Dents of drops that landed, in micrometres for each cell.
    let splashes: MTLBuffer

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        let n = Self.points
        disturb = try library.kernel("disturbWater")
        forwardRows = try library.waves(n, columns: false, inverse: false)
        forwardColumns = try library.waves(n, columns: true, inverse: false)
        backRows = try library.waves(n, columns: false, inverse: true)
        backColumns = try library.waves(n, columns: true, inverse: true)
        move = try library.kernel("moveWake")
        carry = try library.kernel("carryFoam")
        keep = try library.kernel("storeWake")
        pool = try device.computeTarget(.rgba32Float, n, n, label: "Wake state")
        spectrum = try device.computeTarget(.rgba32Float, n, n, label: "Wake spectrum")
        moved = try device.computeTarget(.rgba32Float, n, n, label: "Wake moved on")
        shape = try device.computeTarget(.rgba16Float, n, n, label: "Wake")
        trail = try device.computeTarget(.rgba16Float, n, n, label: "Wake trail")
        spare = try device.computeTarget(.rgba16Float, n, n, label: "Wake trail before")
        guard let buffer = device.makeBuffer(length: n * n * 4, options: .storageModePrivate) else {
            throw MetalFailure.allocation("splashes")
        }
        splashes = buffer
    }

    func advance(
        _ command: MTLCommandBuffer, _ frame: Frame, hull: Hull, contact: WaterContact, terrain: TerrainRenderer
    ) throws {
        guard frame.wake.w > 0 else { return }
        try command.compute("Wake push") { encoder in
            encoder.set(frame, at: 0)
            encoder.set(hull, at: 1)
            encoder.setList(contact.pushes, at: 2)
            encoder.set(Int32(contact.pushes.count), at: 3)
            encoder.set(terrain.survey, at: 4)
            encoder.setBuffer(splashes, offset: 0, index: 5)
            encoder.setList(contact.swirls, at: 6)
            encoder.set(Int32(contact.swirls.count), at: 7)
            encoder.setTextures([pool, terrain.basin, terrain.shore, terrain.falls])
            encoder.run(disturb, over: pool)
            encoder.setTextures([trail, spare])
            encoder.run(carry, over: spare)
        }
        swap(&trail, &spare)
        guard let blit = command.makeBlitCommandEncoder() else { throw MetalFailure.encoding("wake") }
        blit.copy(from: pool, to: spectrum)
        blit.endEncoding()
        try command.compute("Wake") { encoder in
            encoder.set(frame, at: 0)
            encoder.transform(forwardRows, spectrum)
            encoder.transform(forwardColumns, spectrum)
            encoder.setTextures([spectrum, moved])
            encoder.run(move, over: moved)
            encoder.transform(backRows, moved)
            encoder.transform(backColumns, moved)
            encoder.set(hull, at: 1)
            encoder.setList(contact.swirls, at: 6)
            encoder.set(Int32(contact.swirls.count), at: 7)
            encoder.setTextures([pool, moved, shape])
            encoder.run(keep, over: shape)
        }
    }
}

extension MTLLibrary {
    /// One pass of the wave transform over lines of `points`.
    func waves(_ points: Int, columns: Bool, inverse: Bool) throws -> MTLComputePipelineState {
        let values = MTLFunctionConstantValues()
        var (points, columns, inverse) = (Int32(points), columns, inverse)
        values.setConstantValue(&points, type: .int, index: 0)
        values.setConstantValue(&columns, type: .bool, index: 1)
        values.setConstantValue(&inverse, type: .bool, index: 2)
        return try kernel("transformWaves", constants: values)
    }
}

extension MTLComputeCommandEncoder {
    func transform(_ kernel: MTLComputePipelineState, _ grid: MTLTexture) {
        setComputePipelineState(kernel)
        setTexture(grid, index: 0)
        for index in 0..<2 { setThreadgroupMemoryLength(grid.width * 16, index: index) }
        dispatchThreadgroups(
            MTLSize(width: grid.width, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: grid.width / 2, height: 1, depth: 1))
        for index in 0..<2 { setThreadgroupMemoryLength(0, index: index) }
    }

    /// A short list. An empty one still needs a binding, so it sends one zeroed element.
    func setList<Value: BitwiseCopyable>(_ values: [Value], at index: Int) {
        if values.isEmpty {
            let zeros = [UInt8](repeating: 0, count: MemoryLayout<Value>.stride)
            setBytes(zeros, length: zeros.count, index: index)
        } else {
            values.withUnsafeBytes { setBytes($0.baseAddress!, length: $0.count, index: index) }
        }
    }
}
