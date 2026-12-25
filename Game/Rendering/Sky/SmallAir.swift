import EngineMetal
import Metal

/// What stands in the air, looked for with fewer pixels than the scene has, gathered over some frames and laid over
/// it. See Shaders/Sky/SmallAir.metal.
final class SmallAir {
    /// Light, and how far each pixel looked.
    private struct Picture {
        let light, away: MTLTexture

        init(_ device: MTLDevice, _ wide: Int, _ high: Int, _ label: String) throws {
            light = try device.computeTarget(.rgba16Float, wide, high, label: label)
            away = try device.computeTarget(.r16Float, wide, high, label: label + ", distance")
        }
    }

    private struct Pictures {
        let raw: Picture
        let settled: [Picture]
    }

    private let cast, settle: MTLComputePipelineState
    private let lay: MTLRenderPipelineState
    private let label: String
    private let share: Int
    private let stands: Float
    private var pictures = SizedPictures<Pictures>()
    private var last: Picture?
    private var turn = 0

    /// One pixel each way for `share` of the scene's. `stands` is about how far off in metres most of what it shows
    /// stands, to follow it from frame to frame.
    init(
        _ library: MTLLibrary, _ label: String, cast: String, share: Int, stands: Float,
        hidesBehind: Bool
    ) throws {
        (self.label, self.share, self.stands) = (label, share, stands)
        self.cast = try library.kernel(cast)
        settle = try library.kernel("settleAir")
        lay = try library.pipeline("fullscreen", "layAir", depth: .invalid) {
            let color = $0.colorAttachments[0]!
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = hidesBehind ? .sourceAlpha : .one
            color.sourceAlphaBlendFactor = .zero
            color.destinationAlphaBlendFactor = .one
        }
    }

    /// Call it for a frame that shows nothing, so that a later one does not start from an old picture.
    func skip() { last = nil }

    /// The kernel finds the depth at texture 0, `inputs` after it, and then the two pictures it writes.
    func draw(
        _ command: MTLCommandBuffer, _ frame: Frame, over color: MTLTexture, depth: MTLTexture,
        inputs: [MTLTexture], ambient: MTLBuffer
    ) throws {
        let (wide, high) = (color.width / share, color.height / share)
        try pictures.select(wide, high) {
            func picture(_ name: String) throws -> Picture { try Picture(color.device, wide, high, label + name) }
            return Pictures(raw: try picture(", one frame"), settled: [try picture(""), try picture("")])
        }
        guard let kept = pictures.last else { return }
        turn = 1 - turn
        let (raw, new) = (kept.raw, kept.settled[turn])
        let old = last ?? raw
        try command.compute(label) { encoder in
            encoder.set(frame, at: 0)
            encoder.setBuffer(ambient, offset: 0, index: 3)
            encoder.setTextures([depth] + inputs + [raw.light, raw.away])
            encoder.run(cast, over: raw.light)
            encoder.set(SIMD2(stands, last == nil ? 0 : 0.9), at: 1)
            encoder.setTextures([raw.light, raw.away, old.light, old.away, new.light, new.away])
            encoder.run(settle, over: new.light)
        }
        last = new
        try command.render(label, color: color, keeping: true) { encoder in
            encoder.set(frame, at: 0)
            encoder.setFragmentTextures([depth, new.light, new.away])
            encoder.setRenderPipelineState(lay)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }
}
