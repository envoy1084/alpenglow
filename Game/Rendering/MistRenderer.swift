import EngineMetal
import Metal

/// Mist on the lake and rain in the air, laid over the finished picture.
final class MistRenderer {
    private let mist, rain: MTLRenderPipelineState

    init(_ library: MTLLibrary) throws {
        func layer(_ fragment: String) throws -> MTLRenderPipelineState {
            try library.pipeline("fullscreen", fragment, depth: .invalid) {
                let color = $0.colorAttachments[0]!
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .one
                color.destinationRGBBlendFactor = .sourceAlpha
                color.sourceAlphaBlendFactor = .zero
                color.destinationAlphaBlendFactor = .one
            }
        }
        mist = try layer("layMist")
        rain = try layer("drawRain")
    }

    /// Before the picture is rebuilt over time, which smooths the marching.
    func layMist(
        _ command: MTLCommandBuffer, _ frame: Frame, over color: MTLTexture, depth: MTLTexture,
        sky: SkyLight, ridges: MTLTexture
    ) throws {
        guard frame.sunUp.w > 0.001 else { return }
        try command.render("Mist", color: color, keeping: true) { encoder in
            encoder.set(frame, at: 0)
            encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
            encoder.setFragmentTextures([depth, sky.clouds.volume, ridges])
            encoder.setRenderPipelineState(mist)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }

    /// After it, because a streak lives for a single frame.
    func drawRain(
        _ command: MTLCommandBuffer, _ frame: Frame, over color: MTLTexture, depth: MTLTexture, sky: SkyLight,
        boathouse: BoathouseRenderer
    ) throws {
        guard frame.air.w > 0.001 else { return }
        try command.render("Rain", color: color, keeping: true) { encoder in
            encoder.set(frame, at: 0)
            encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
            encoder.setFragmentTexture(depth, index: 0)
            boathouse.bind(encoder)
            encoder.setRenderPipelineState(rain)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }
}
