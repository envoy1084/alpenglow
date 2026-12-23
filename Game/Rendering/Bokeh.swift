import EngineCore
import EngineMetal
import Metal

/// Throws everything off the plane of focus out of focus. Costs nothing while the lens is a pinhole.
final class Bokeh {
    /// Mirrors `LensBlur` in Shaders/Bokeh.metal.
    private struct LensBlur {
        var focus: Float
        var blur: Float
        var veil: Float
        var largest: Float
    }

    private let gather, near, blur, focus: MTLComputePipelineState
    private var half, blocks, soft, sharp: MTLTexture?

    init(_ library: MTLLibrary) throws {
        gather = try library.kernel("gatherLight")
        near = try library.kernel("spreadNear")
        blur = try library.kernel("blurLight")
        focus = try library.kernel("focusLight")
    }

    /// The picture through the lens, or the same picture when nothing would change.
    func apply(
        _ command: MTLCommandBuffer, scene: MTLTexture, depth: MTLTexture, lens: LensSettings, fov: Float
    ) throws -> MTLTexture {
        let spread = lens.blur(fov: fov)
        guard spread > 0.0004 || lens.veil > 0.0004 else { return scene }
        if sharp?.width != scene.width || sharp?.height != scene.height {
            let device = scene.device
            let (w, h) = (scene.width / 2, scene.height / 2)
            half = try device.computeTarget(.rgba16Float, w, h, label: "Lens light", mipmaps: true)
            blocks = try device.computeTarget(.r16Float, (w + 15) / 16, (h + 15) / 16, label: "Lens foreground")
            soft = try device.computeTarget(.rgba16Float, w, h, label: "Lens blur")
            sharp = try device.computeTarget(.rgba16Float, scene.width, scene.height, label: "Lens picture")
        }
        guard let half, let blocks, let soft, let sharp else { throw MetalFailure.allocation("lens blur") }
        try command.compute("Lens light") { encoder in
            encoder.set(
                LensBlur(
                    focus: lens.focus, blur: spread, veil: lens.veil, largest: Float(half.height) * 0.03), at: 0)
            encoder.setTextures([scene, depth, half])
            encoder.run(gather, over: half)
        }
        try command.mipmaps(half)
        try command.compute("Lens blur") { encoder in
            encoder.setTextures([half, blocks])
            encoder.run(near, over: blocks)
            encoder.setTextures([half, blocks, soft])
            encoder.run(blur, over: soft)
            encoder.setTextures([scene, soft, sharp])
            encoder.run(focus, over: sharp)
        }
        return sharp
    }
}
