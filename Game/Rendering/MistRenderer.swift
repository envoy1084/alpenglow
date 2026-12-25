import EngineMetal
import Metal

/// Mist on the lake and rain in the air, laid over the finished picture.
final class MistRenderer {
    private let mist: SmallAir
    private let rain: MTLRenderPipelineState

    init(_ library: MTLLibrary) throws {
        mist = try SmallAir(library, "Mist", cast: "castMist", share: 2, stands: 120, hidesBehind: true)
        rain = try library.pipeline("fullscreen", "drawRain", depth: .invalid) {
            let color = $0.colorAttachments[0]!
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .sourceAlpha
            color.sourceAlphaBlendFactor = .zero
            color.destinationAlphaBlendFactor = .one
        }
    }

    func layMist(
        _ command: MTLCommandBuffer, _ frame: Frame, over color: MTLTexture, depth: MTLTexture,
        sky: SkyLight, ridges: MTLTexture, shadows: ShadowMaps
    ) throws {
        guard frame.sunUp.w > 0.001 else { return mist.skip() }
        try mist.draw(
            command, frame, over: color, depth: depth, inputs: [sky.clouds.volume, ridges, shadows.map],
            ambient: sky.ambient)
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
