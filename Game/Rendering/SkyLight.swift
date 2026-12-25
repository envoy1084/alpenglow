import EngineCore
import EngineMetal
import Metal
import simd

/// Air, cloud and the soft light of the sky. Everything is stored by direction,
/// so the main picture, the mirror and every material read the same sky.
final class SkyLight {
    /// One picture of the whole sky.
    private struct Panorama {
        /// With clouds and mip levels, for light and reflections.
        let sky: MTLTexture
        /// Without clouds, for the picture. Clouds are laid over it at their own, higher resolution.
        let blue: MTLTexture
    }

    /// What a round of the sky does, one step after another: the tables of the air, the panorama strip by strip, the
    /// light it throws on the lake, and last the air between the eye and the mountains.
    private enum Step: Equatable { case clear, scattered, strip(Int), light, air }

    /// The dust that the tables of the air were made for. The sun has no part in them.
    private struct Dust: Equatable {
        let everywhere, valley: Float
        init(_ frame: Frame) { (everywhere, valley) = (frame.air.x, frame.veil.x) }
    }

    private static let strips = 8
    private static let round: [Step] = [.clear, .scattered] + (0..<strips).map(Step.strip) + [.light, .air]

    private let transmit, many, view, reach, gather: MTLComputePipelineState
    let clear: MTLTexture
    private let scattered: MTLTexture
    private var shown, next: Panorama
    var sky: MTLTexture { shown.sky }
    var blue: MTLTexture { shown.blue }
    let clouds: CloudLayer
    let air: MTLTexture
    /// The part of its light that comes straight from the sun, for `LitAir` to put right.
    let beams: MTLTexture
    let ambient: MTLBuffer
    private var step = 0
    /// The sun and the air of the round under way, so that its strips fit together.
    private var brush = Frame()
    private var dust: Dust?
    private var airIsDue = true
    private var airEye = V3.zero
    private var seeded = false

    init(_ device: MTLDevice, _ library: MTLLibrary, cloudWidth: Int) throws {
        transmit = try library.kernel("bakeTransmittance")
        many = try library.kernel("bakeManyScatter")
        view = try library.kernel("bakeSky")
        reach = try library.kernel("bakeAir")
        gather = try library.kernel("gatherSkylight")
        clear = try device.computeTarget(.rgba16Float, 256, 64, label: "Clear air")
        scattered = try device.computeTarget(.rgba16Float, 32, 32, label: "Scattered light")
        func panorama() throws -> Panorama {
            Panorama(
                sky: try device.computeTarget(.rgba16Float, 1536, 768, label: "Sky", mipmaps: true),
                blue: try device.computeTarget(.rgba16Float, 1536, 768, label: "Clear sky"))
        }
        (shown, next) = (try panorama(), try panorama())
        clouds = try CloudLayer(device, library, width: cloudWidth)
        air = try device.computeTarget(.rgba16Float, 64, 32, depth: 32, label: "Aerial perspective")
        beams = try device.computeTarget(.rgba16Float, 64, 32, depth: 32, label: "Sunlit air")
        guard let buffer = device.makeBuffer(length: 9 * MemoryLayout<V4>.stride, options: .storageModePrivate)
        else { throw MetalFailure.allocation("skylight") }
        ambient = buffer
    }

    /// Clouds at their full size right after a cut, for stills.
    var paintsFinely = false

    func update(_ command: MTLCommandBuffer, _ frame: Frame, _ schedule: FrameSchedule) throws {
        guard seeded, !schedule.whole else { return try paintWhole(command, frame) }
        for _ in 0..<schedule.skySteps { try takeStep(command, frame) }
        if schedule.cloudSlices > 0 {
            try command.compute("Clouds") {
                clouds.paint($0, clear: clear, ambient: ambient, slices: schedule.cloudSlices)
            }
        }
    }

    private func paintWhole(_ command: MTLCommandBuffer, _ frame: Frame) throws {
        brush = frame
        try command.compute("Clear air") {
            fillClear($0)
            fillScattered($0)
        }
        // Clouds and sky light each other. After a cut two sketches settle that from the dark, or the first clouds
        // would still wear the light of another hour.
        try command.clear(ambient)
        for sketch in [true, true, false] {
            try command.compute("Sky") { encoder in
                if sketch {
                    clouds.sketch(encoder, clear: clear, ambient: ambient)
                } else {
                    clouds.paintWhole(encoder, clear: clear, ambient: ambient, finely: paintsFinely)
                }
                paint(encoder, strips: 0..<Self.strips)
            }
            try light(command)
        }
        step = 0
        airIsDue = true
        seeded = true
    }

    private func takeStep(_ command: MTLCommandBuffer, _ frame: Frame) throws {
        if step == 0 { brush = frame }
        // The clouds drift on meanwhile, and a finished painting may take the place of an older one.
        (brush.cloud, brush.wind) = (frame.cloud, frame.wind)
        if dust == Dust(brush), step < 2 { step = 2 }
        switch Self.round[step] {
        case .clear: try command.compute("Clear air", fillClear)
        case .scattered: try command.compute("Scattered light", fillScattered)
        case .strip(let index): try command.compute("Sky") { paint($0, strips: index..<index + 1) }
        case .light: try light(command)
        case .air: airIsDue = true
        }
        step = (step + 1) % Self.round.count
    }

    private func fillClear(_ encoder: MTLComputeCommandEncoder) {
        encoder.set(brush, at: 0)
        encoder.setTexture(clear, index: 0)
        encoder.run(transmit, over: clear)
    }

    private func fillScattered(_ encoder: MTLComputeCommandEncoder) {
        encoder.set(brush, at: 0)
        encoder.setTextures([clear, scattered])
        encoder.run(many, over: scattered)
        dust = Dust(brush)
    }

    /// The sky behind the clouds as they are now.
    private func paint(_ encoder: MTLComputeCommandEncoder, strips: Range<Int>) {
        let height = next.sky.height / Self.strips
        encoder.set(brush, at: 0)
        encoder.setBuffer(ambient, offset: 0, index: 1)
        encoder.set(UInt32(strips.lowerBound * height), at: 2)
        encoder.setTextures([clear, scattered, clouds.older, clouds.newer, next.sky, next.blue])
        encoder.run(
            view, over: next.sky, size: MTLSize(width: next.sky.width, height: strips.count * height, depth: 1))
    }

    /// Shows the panorama that is finished, and gathers the light it throws on the lake.
    private func light(_ command: MTLCommandBuffer) throws {
        swap(&shown, &next)
        try command.mipmaps(sky)
        try command.compute("Skylight") { encoder in
            encoder.set(brush, at: 0)
            encoder.setBuffer(ambient, offset: 0, index: 1)
            encoder.setTexture(sky, index: 0)
            encoder.once(gather)
        }
    }

    /// Light the air between the eye and the mountains, once their shade is known.
    func fillAir(_ command: MTLCommandBuffer, _ frame: Frame, terrain: TerrainRenderer) throws {
        let eye = simd_make_float3(frame.eye)
        guard airIsDue || distance(eye, airEye) > 40 else { return }
        try command.compute("Aerial perspective") { encoder in
            encoder.set(frame, at: 0)
            encoder.setTextures([clear, scattered, air, terrain.ridges, terrain.mountains.shade, beams])
            encoder.run(reach, over: air)
        }
        airIsDue = false
        airEye = eye
    }
}
