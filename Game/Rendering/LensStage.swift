import EngineCore
import EngineMetal
import Metal

/// Exposure, glare and film. The meter lives on the GPU, so no frame waits for a reading.
final class LensStage {
    private let meter, spread, gather: MTLComputePipelineState
    private let library: MTLLibrary
    private var films: [MTLPixelFormat: MTLRenderPipelineState]
    private let shutter: Shutter
    private var nearby: MTLTexture?
    private let reading: MTLBuffer
    private var glow: [MTLTexture] = []
    /// All of the glow in one, and how bright it is around each place.
    private var gathered: MTLTexture?

    init(_ device: MTLDevice, _ library: MTLLibrary, output: MTLPixelFormat) throws {
        shutter = try Shutter(library)
        meter = try library.kernel("meterLight")
        spread = try library.kernel("spreadGlow")
        gather = try library.kernel("gatherGlow")
        self.library = library
        films = [output: try library.pipeline("expose", "develop", color: output, depth: .invalid)]
        guard let buffer = device.makeBuffer(length: 16, options: .storageModePrivate) else {
            throw MetalFailure.allocation("light meter")
        }
        reading = buffer
    }

    func measure(
        _ command: MTLCommandBuffer, _ frame: Frame, scene: MTLTexture, motion: MTLTexture, skylight: MTLBuffer,
        ridges: MTLTexture
    ) throws {
        nearby = frame.jitter.z > 0 ? try shutter.travel(command, frame, motion: motion) : nil
        if glow.first?.width != scene.width / 2 {
            glow = try (1...5).map {
                try scene.device.computeTarget(
                    .rgba16Float, max(1, scene.width >> $0), max(1, scene.height >> $0), label: "Glow \($0)")
            }
            gathered = try scene.device.computeTarget(
                .rgba16Float, glow[0].width, glow[0].height, label: "Gathered glow")
        }
        try command.compute("Light meter and glow") { encoder in
            encoder.set(frame, at: 0)
            encoder.setBuffer(reading, offset: 0, index: 1)
            encoder.setBuffer(skylight, offset: 0, index: 2)
            encoder.setTextures([scene, ridges])
            encoder.setComputePipelineState(meter)
            for index in 0..<2 { encoder.setThreadgroupMemoryLength(4096, index: index) }
            encoder.dispatchThreadgroups(
                MTLSize(width: 1, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 32, height: 32, depth: 1))
            var from = scene
            for (index, target) in glow.enumerated() {
                encoder.set(Int32(index == 0 ? 1 : 0), at: 0)
                encoder.setTextures([from, target])
                encoder.run(spread, over: target)
                from = target
            }
            guard let gathered else { return }
            encoder.setTextures(glow + [gathered])
            encoder.run(gather, over: gathered)
        }
    }

    func develop(
        _ command: MTLCommandBuffer, _ frame: Frame, scene: MTLTexture, grade: Grade, finish: Finish,
        target: SceneTargets, restless: MTLTexture?, output: MTLTexture
    ) throws {
        let film =
            try films[output.pixelFormat]
            ?? library.pipeline(
                "expose", "develop", color: output.pixelFormat, depth: .invalid)
        films[output.pixelFormat] = film
        try command.render("Film", color: output) { encoder in
            encoder.setRenderPipelineState(film)
            encoder.set(frame, at: 0)
            encoder.setVertexBuffer(reading, offset: 0, index: 1)
            encoder.setVertexTexture(scene, index: 0)
            encoder.set(grade, at: 2)
            encoder.set(finish, at: 3)
            encoder.setFragmentTextures([
                scene, target.motion, gathered, target.depth, restless, nearby ?? target.motion,
            ])
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }
}
