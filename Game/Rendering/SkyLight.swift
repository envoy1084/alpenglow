import EngineCore
import EngineMetal
import Metal
import simd

/// Air, cloud and the soft light of the sky. Everything is stored by direction,
/// so the main picture, the mirror and every material read the same sky.
final class SkyLight {
    private let transmit, many, view, reach, gather: MTLComputePipelineState
    private let clear, scattered: MTLTexture
    /// With clouds and mip levels, for light and reflections.
    let sky: MTLTexture
    /// Without clouds, for the picture. Clouds are laid over it at their own, higher resolution.
    let blue: MTLTexture
    let clouds: CloudLayer
    let air: MTLTexture
    let ambient: MTLBuffer
    private var count = 0
    private var known: Weather?
    private var airIsOld = true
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
        sky = try device.computeTarget(.rgba16Float, 1536, 768, label: "Sky", mipmaps: true)
        blue = try device.computeTarget(.rgba16Float, 1536, 768, label: "Clear sky")
        clouds = try CloudLayer(device, library, width: cloudWidth)
        air = try device.computeTarget(.rgba16Float, 64, 32, depth: 32, label: "Aerial perspective")
        guard let buffer = device.makeBuffer(length: 9 * MemoryLayout<V4>.stride, options: .storageModePrivate)
        else { throw MetalFailure.allocation("skylight") }
        ambient = buffer
    }

    /// `whole` paints every cloud at once, for stills and after a change of weather.
    func update(_ command: MTLCommandBuffer, _ frame: Frame, weather: Weather, whole: Bool) throws {
        let changed = known != weather
        let all = whole || !seeded
        let fresh = count % 8 == 7
        try command.compute("Sky") { encoder in
            encoder.set(frame, at: 0)
            if changed {
                encoder.setTexture(clear, index: 0)
                encoder.run(transmit, over: clear)
                encoder.setTexture(scattered, index: 1)
                encoder.run(many, over: scattered)
            }
            // The first pass needs skylight before there is a sky, so it runs twice.
            for _ in 0..<(all ? 2 : 1) {
                clouds.paint(encoder, frame, clear: clear, ambient: ambient, whole: all)
                guard all || fresh else { continue }
                encoder.set(frame, at: 0)
                encoder.setBuffer(ambient, offset: 0, index: 1)
                encoder.setTextures([clear, scattered, clouds.older, clouds.newer, sky, blue])
                encoder.run(view, over: sky)
                encoder.setBuffer(ambient, offset: 0, index: 1)
                encoder.setTexture(sky, index: 0)
                encoder.once(gather)
            }
        }
        if all || fresh { try command.mipmaps(sky) }
        if all {
            try command.compute("Skylight") { encoder in
                encoder.setBuffer(ambient, offset: 0, index: 1)
                encoder.setTexture(sky, index: 0)
                encoder.once(gather)
            }
        }
        count += 1
        known = weather
        seeded = true
        airIsOld = airIsOld || changed
    }

    /// Light the air between the eye and the mountains, once their shade is known.
    func fillAir(_ command: MTLCommandBuffer, _ frame: Frame, terrain: TerrainRenderer) throws {
        let eye = simd_make_float3(frame.eye)
        guard airIsOld || terrain.shadeIsNew || distance(eye, airEye) > 40 else { return }
        try command.compute("Aerial perspective") { encoder in
            encoder.set(frame, at: 0)
            encoder.setTextures([clear, scattered, air, terrain.ridges, terrain.mountains.shade])
            encoder.run(reach, over: air)
        }
        airIsOld = false
        airEye = eye
    }
}
