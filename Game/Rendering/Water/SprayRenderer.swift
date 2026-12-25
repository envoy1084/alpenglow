import EngineCore
import EngineMetal
import Metal
import simd

/// Drops, sheets of water and bubbles. They live on the GPU, fly under gravity and drag,
/// and dent the wake grid where they land.
final class SprayRenderer {
    private static let capacity = 16384

    enum Kind: Float {
        case droplet = 0
        case sheet
        /// A coherent jet that breaks into drops. Its radius is the lower bound and nothing scatters.
        case stream
        /// From here on under water.
        case bubble
        /// A cloud of bubbles too fine to see one by one.
        case plume
    }

    /// A line that sheds drops. Mirrors `Spout` in Shaders/Water/Spray.metal.
    struct Spout {
        private var start: V4
        private var end: V4
        private var speed: V4
        private var look: V4

        init(
            _ kind: Kind, from: V3, to: V3, count: Int, speed: V3, scatter: Float, radius: ClosedRange<Float>,
            life: Float = 3
        ) {
            start = V4(from, Float(count))
            end = V4(to, scatter)
            self.speed = V4(speed, kind.rawValue)
            look = V4(radius.lowerBound, radius.upperBound, life, 0)
        }

        var count: Int { Int(start.w) }

        /// The same line with more or fewer drops. One that sheds anything goes on shedding.
        func thinned(_ share: Float) -> Spout {
            var spout = self
            spout.start.w = start.w > 0 ? max(1, (start.w * share).rounded()) : 0
            return spout
        }

        /// Share of a soaking that a lens at `eye` gets from it.
        func reach(_ eye: V3) -> Float {
            guard speed.w == Kind.droplet.rawValue else { return 0 }
            let away = eye - simd_make_float3(start)
            let distance = length(away)
            guard distance < 1.5, distance > 0.01 else { return 0 }
            let towards = max(0, dot(away / distance, simd_make_float3(speed)))
            return start.w * towards * 0.0004 / (0.2 + distance * distance)
        }
    }

    private let shed, fly: MTLComputePipelineState
    private let paint: MTLRenderPipelineState
    private let drops: MTLBuffer
    private var next = 0
    private var fresh = true

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        shed = try library.kernel("shedDrops")
        fly = try library.kernel("flyDrops")
        paint = try library.pipeline("placeDrop", "paintDrop", depth: .invalid) {
            let color = $0.colorAttachments[0]!
            color.isBlendingEnabled = true
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        guard let buffer = device.makeBuffer(length: Self.capacity * 48, options: .storageModePrivate) else {
            throw MetalFailure.allocation("spray")
        }
        drops = buffer
    }

    func update(
        _ command: MTLCommandBuffer, _ frame: Frame, spouts: [Spout], shape: MTLTexture, wake: WakeField,
        share: Float
    ) throws {
        let spouts = share == 1 ? spouts : spouts.map { $0.thinned(share) }
        if fresh {
            guard let blit = command.makeBlitCommandEncoder() else { throw MetalFailure.encoding("spray") }
            blit.fill(buffer: drops, range: 0..<drops.length, value: 0)
            blit.fill(buffer: wake.splashes, range: 0..<wake.splashes.length, value: 0)
            blit.endEncoding()
            fresh = false
        }
        guard frame.wake.w > 0 else { return }
        try command.compute("Spray") { encoder in
            encoder.set(frame, at: 0)
            encoder.setBuffer(drops, offset: 0, index: 1)
            let count = min(Self.capacity, spouts.reduce(0) { $0 + $1.count })
            if count > 0 {
                encoder.setList(spouts, at: 2)
                encoder.set(SIMD4<UInt32>(UInt32(next), UInt32(Self.capacity), 0, 0), at: 3)
                encoder.each(shed, count)
                next = (next + count) % Self.capacity
            }
            encoder.setBuffer(wake.splashes, offset: 0, index: 5)
            encoder.setTextures([shape, wake.shape])
            encoder.each(fly, Self.capacity)
        }
    }

    /// `depth` is the scene's, at its own size.
    func draw(
        _ command: MTLCommandBuffer, _ frame: Frame, over picture: MTLTexture, depth: MTLTexture, sky: SkyLight,
        shadows: ShadowMaps, ridges: MTLTexture
    ) throws {
        try command.render("Spray", color: picture, keeping: true) { encoder in
            encoder.set(frame, at: 0)
            encoder.setRenderPipelineState(paint)
            encoder.setVertexBuffer(drops, offset: 0, index: 1)
            encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
            encoder.setFragmentTextures([depth, sky.sky, ridges, shadows.map])
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Self.capacity)
        }
    }
}

extension MTLComputeCommandEncoder {
    fileprivate func each(_ kernel: MTLComputePipelineState, _ count: Int) {
        setComputePipelineState(kernel)
        dispatchThreads(
            MTLSize(width: count, height: 1, depth: 1),
            threadsPerThreadgroup: MTLSize(width: kernel.threadExecutionWidth, height: 1, depth: 1))
    }
}
