import EngineCore
import EngineMetal
import Metal

/// Exposure, glare and film. The meter lives on the GPU, so no frame waits for a reading.
final class LensStage {
    private let meter, spread, gather: MTLComputePipelineState
    private let library: MTLLibrary
    private struct Film: Hashable {
        let format: MTLPixelFormat
        let samples: Int32
        let simple, sharpen, grain, glare, neutral: Bool

        init(_ format: MTLPixelFormat, _ finish: Finish, _ grade: Grade) {
            self.format = format
            samples = finish.blur > 0 ? finish.blurSamples : 0
            simple = finish.blurSamples == 0
            sharpen = finish.sharpening > 0
            grain = grade.grain > 0 || finish.grain > 0
            glare = finish.glare > 0
            neutral =
                grade == Grade(exposure: grade.exposure, light: grade.light) && finish.grain == 0
                && finish.contrast == 1 && finish.saturation == 1 && finish.warmth == 0
                && finish.brightness == 0 && finish.filter == 0
        }

        func pipeline(_ library: MTLLibrary) throws -> MTLRenderPipelineState {
            let constants = MTLFunctionConstantValues()
            withUnsafePointer(to: samples) { constants.setConstantValue($0, type: .int, index: 0) }
            for (index, flag) in [simple, sharpen, grain, glare, neutral].enumerated() {
                withUnsafePointer(to: flag) { constants.setConstantValue($0, type: .bool, index: index + 1) }
            }
            return try library.pipeline("expose", "develop", color: format, depth: .invalid, constants: constants)
        }
    }
    private var films: [Film: MTLRenderPipelineState]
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
        let usual = Film(output, Finish(), Grade())
        films = [usual: try usual.pipeline(library)]
        guard let buffer = device.makeBuffer(length: 16, options: .storageModePrivate) else {
            throw MetalFailure.allocation("light meter")
        }
        reading = buffer
    }

    func measure(
        _ command: MTLCommandBuffer, _ frame: Frame, scene: MTLTexture, motion: MTLTexture, skylight: MTLBuffer,
        ridges: MTLTexture
    ) throws {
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
        nearby = frame.jitter.z > 0 ? try shutter.travel(command, frame, motion: motion) : nil
    }

    func develop(
        _ command: MTLCommandBuffer, _ frame: Frame, scene: MTLTexture, grade: Grade, finish: Finish,
        target: SceneTargets, restless: MTLTexture?, output: MTLTexture
    ) throws {
        let options = Film(output.pixelFormat, finish, grade)
        let film = try films[options] ?? options.pipeline(library)
        films[options] = film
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
