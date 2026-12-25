import EngineCore
import EngineMetal
import Metal
import simd

/// Pollen, seed fluff and midges in the air, laid over the rebuilt picture because each is smaller than a pixel.
final class MoteRenderer {
    /// Mirrors `MoteAir` in Shaders/Sky/Motes.metal.
    private struct Air {
        var pollen: Int32 = 1400
        var fluff: Int32 = 60
        var dancers: Int32 = 120
        var amount: Float
    }

    private static let mostSwarms = 24
    private let paint: MTLRenderPipelineState

    init(_ library: MTLLibrary) throws {
        paint = try library.pipeline("placeMote", "paintSpeck", depth: .invalid) {
            let color = $0.colorAttachments[0]!
            color.isBlendingEnabled = true
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
    }

    /// `swarms` are places where midges dance, with the share of them on the wing.
    func draw(
        _ command: MTLCommandBuffer, _ frame: Frame, swarms: [V4], over picture: MTLTexture, depth: MTLTexture,
        sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture
    ) throws {
        // Rain washes the air clean. Under water there is none.
        let air = Air(amount: max(0, 1 - frame.air.w * 3))
        guard frame.eye.y > 0 else { return }
        let near = Array(swarms.prefix(Self.mostSwarms))
        try command.render("Motes", color: picture, keeping: true) { encoder in
            encoder.set(frame, at: 0)
            encoder.set(air, at: 1)
            let places = near.isEmpty ? [V4.zero] : near
            encoder.setVertexBytes(places, length: places.count * MemoryLayout<V4>.stride, index: 2)
            encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
            encoder.setFragmentTextures([depth, ridges, shadows.map])
            encoder.setRenderPipelineState(paint)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                instanceCount: Int(air.pollen + air.fluff) + near.count * Int(air.dancers))
        }
    }
}
