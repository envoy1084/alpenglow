import EngineCore
import EngineMetal
import Metal

/// The picture when the lens is in the lake: murk, shafts of sun, drifting specks and the waterline on the glass.
final class DepthsRenderer {
    private static let motes = 5000
    private let murk, specks: MTLRenderPipelineState

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        murk = try library.pipeline("fullscreen", "drown", depth: .invalid)
        specks = try library.pipeline("driftMotes", "paintMote", depth: .invalid) {
            let color = $0.colorAttachments[0]!
            color.isBlendingEnabled = true
            color.destinationRGBBlendFactor = .one
            color.destinationAlphaBlendFactor = .one
        }
    }

    func draw(
        _ command: MTLCommandBuffer, _ frame: Frame, color: MTLTexture, depth: MTLTexture, water: WaterRenderer,
        sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture
    ) throws {
        // No wave on this lake reaches higher than the lens at 1.6 m.
        guard frame.eye.y < 1.6 else { return }
        try command.render("Under water", color: color, keeping: true) { encoder in
            encoder.set(frame, at: 0)
            encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
            encoder.setVertexBuffer(sky.ambient, offset: 0, index: 3)
            encoder.setRenderPipelineState(murk)
            encoder.setFragmentTextures([
                depth, water.shape, water.wake.shape, water.caustics.map, shadows.map, ridges,
            ])
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.setRenderPipelineState(specks)
            encoder.setVertexTextures([water.shape, water.wake.shape, water.caustics.map])
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Self.motes)
        }
    }
}
