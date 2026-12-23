import EngineCore
import EngineMetal
import Metal
import simd

/// The lake surface: swell shared with the physics, wind ripples, and the waves the boat makes.
final class WaterRenderer {
    static let wakeWidth: Float = 25.6

    /// Water pushed by a blade or a splash. Mirrors `Push` in Shaders/Wake.metal.
    struct Push {
        var place: V4
        var force: V4
    }

    /// Where the hull presses on the lake: centre and heading, then half length, half beam, draft and load.
    struct Footprint {
        var place: V4
        var shape: V4
    }

    private let raise, seed, rows, columns, store: MTLComputePipelineState
    private let disturb, forwardRows, forwardColumns, backRows, backColumns, move, keep: MTLComputePipelineState
    private let paint: MTLRenderPipelineState
    private let grid: IndexedMesh
    private let shape, slope, ripples, ripple, square, pool, spectrum, moved, wake: MTLTexture
    private(set) var behind: MTLTexture?
    private(set) var bed: MTLTexture?

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        func transform(_ points: Int32, columns: Bool, inverse: Bool) throws -> MTLComputePipelineState {
            let values = MTLFunctionConstantValues()
            var (points, columns, inverse) = (points, columns, inverse)
            values.setConstantValue(&points, type: .int, index: 0)
            values.setConstantValue(&columns, type: .bool, index: 1)
            values.setConstantValue(&inverse, type: .bool, index: 2)
            return try library.kernel("transformWaves", constants: values)
        }
        raise = try library.kernel("raiseSwell")
        seed = try library.kernel("seedRipples")
        rows = try transform(256, columns: false, inverse: true)
        columns = try transform(256, columns: true, inverse: true)
        store = try library.kernel("storeRipples")
        disturb = try library.kernel("disturbWater")
        forwardRows = try transform(512, columns: false, inverse: false)
        forwardColumns = try transform(512, columns: true, inverse: false)
        backRows = try transform(512, columns: false, inverse: true)
        backColumns = try transform(512, columns: true, inverse: true)
        move = try library.kernel("moveWake")
        keep = try library.kernel("storeWake")
        paint = try library.pipeline("raiseWater", "paintWater") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
        grid = try .terrainClipmap(device: device, halfCells: 96, spacing: 0.06, levels: 13)
        shape = try device.computeTarget(.rgba16Float, 512, 512, label: "Swell", mipmaps: true)
        slope = try device.computeTarget(.rgba16Float, 512, 512, label: "Swell slope", mipmaps: true)
        ripples = try device.computeTarget(.rgba32Float, 256, 256, label: "Ripple spectrum")
        ripple = try device.computeTarget(.rgba16Float, 256, 256, label: "Ripple slope", mipmaps: true)
        square = try device.computeTarget(.rgba16Float, 256, 256, label: "Ripple slope squared", mipmaps: true)
        pool = try device.computeTarget(.rgba32Float, 512, 512, label: "Wake state")
        spectrum = try device.computeTarget(.rgba32Float, 512, 512, label: "Wake spectrum")
        moved = try device.computeTarget(.rgba32Float, 512, 512, label: "Wake moved on")
        wake = try device.computeTarget(.rgba16Float, 512, 512, label: "Wake")
    }

    func update(
        _ command: MTLCommandBuffer, _ frame: Frame, swell: Swell, footprint: Footprint, pushes: [Push]
    ) throws {
        try command.compute("Waves") { encoder in
            swell.packed.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 0) }
            encoder.set(Int32(Swell.count), at: 1)
            encoder.setTextures([shape, slope])
            encoder.run(raise, over: shape)
            encoder.set(frame, at: 0)
            encoder.setTexture(ripples, index: 0)
            encoder.run(seed, over: ripples)
            Self.transform(encoder, rows, ripples)
            Self.transform(encoder, columns, ripples)
            encoder.setTextures([ripples, ripple, square])
            encoder.run(store, over: ripple)
            guard frame.wake.w > 0 else { return }
            encoder.set(footprint, at: 1)
            var some = pushes
            if some.isEmpty { some = [Push(place: V4(0, 0, 1, 0), force: .zero)] }
            some.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 2) }
            encoder.set(Int32(pushes.count), at: 3)
            encoder.setTexture(pool, index: 0)
            encoder.run(disturb, over: pool)
        }
        if frame.wake.w > 0 { try advanceWake(command, frame) }
        try command.mipmaps(shape, slope, ripple, square)
    }

    private func advanceWake(_ command: MTLCommandBuffer, _ frame: Frame) throws {
        guard let blit = command.makeBlitCommandEncoder() else { throw MetalFailure.encoding("wake") }
        blit.copy(from: pool, to: spectrum)
        blit.endEncoding()
        try command.compute("Wake") { encoder in
            encoder.set(frame, at: 0)
            Self.transform(encoder, forwardRows, spectrum)
            Self.transform(encoder, forwardColumns, spectrum)
            encoder.setTextures([spectrum, moved])
            encoder.run(move, over: moved)
            Self.transform(encoder, backRows, moved)
            Self.transform(encoder, backColumns, moved)
            encoder.setTextures([pool, moved, wake])
            encoder.run(keep, over: wake)
        }
    }

    private static func transform(
        _ encoder: MTLComputeCommandEncoder, _ kernel: MTLComputePipelineState, _ grid: MTLTexture
    ) {
        encoder.setComputePipelineState(kernel)
        encoder.setTexture(grid, index: 0)
        for index in 0..<2 { encoder.setThreadgroupMemoryLength(grid.width * 16, index: index) }
        encoder.dispatchThreadgroups(
            MTLSize(width: grid.width, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: grid.width / 2, height: 1, depth: 1))
    }

    /// The water bends light from what lies under it, so it needs a copy of the picture so far.
    func copyScene(_ command: MTLCommandBuffer, color: MTLTexture, depth: MTLTexture) throws {
        if behind?.width != color.width || behind?.height != color.height {
            behind = try color.device.renderTarget(
                color.pixelFormat, color.width, color.height, label: "Under water")
            bed = try color.device.renderTarget(
                depth.pixelFormat, depth.width, depth.height, label: "Under water depth")
        }
        guard let blit = command.makeBlitCommandEncoder(), let behind, let bed else {
            throw MetalFailure.encoding("water copy")
        }
        blit.copy(from: color, to: behind)
        blit.copy(from: depth, to: bed)
        blit.endEncoding()
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture,
        mirror: MTLTexture
    ) {
        encoder.setRenderPipelineState(paint)
        encoder.setVertexTextures([shape, wake])
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setFragmentTextures([
            slope, wake, ripple, square, mirror, behind, bed, sky.sky, sky.air, ridges, shadows.map,
        ])
        grid.draw(encoder)
    }
}
