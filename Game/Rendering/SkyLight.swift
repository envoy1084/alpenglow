import EngineCore
import EngineMetal
import Metal
import simd

/// Air, cloud and the soft light of the sky. Everything is stored by direction,
/// so the main picture, the mirror and every material read the same sky.
final class SkyLight {
    private static let slices = 64
    private let transmit, many, view, reach, gather, vapour, cumulus: MTLComputePipelineState
    private let vapourVolume, scattered: MTLTexture
    let clear: MTLTexture
    let sky: MTLTexture
    let clouds: MTLTexture
    let air: MTLTexture
    let ambient: MTLBuffer
    private var slice = 0
    private var known: Weather?
    private var seeded = false

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        transmit = try library.kernel("bakeTransmittance")
        many = try library.kernel("bakeManyScatter")
        view = try library.kernel("bakeSky")
        reach = try library.kernel("bakeAir")
        gather = try library.kernel("gatherSkylight")
        vapour = try library.kernel("bakeVapour")
        cumulus = try library.kernel("bakeClouds")
        vapourVolume = try device.computeTarget(.rgba8Unorm, 128, 128, depth: 128, label: "Vapour")
        clear = try device.computeTarget(.rgba16Float, 256, 64, label: "Clear air")
        scattered = try device.computeTarget(.rgba16Float, 32, 32, label: "Scattered light")
        sky = try device.computeTarget(.rgba16Float, 1536, 768, label: "Sky", mipmaps: true)
        clouds = try device.computeTarget(.rgba16Float, 3072, 768, label: "Clouds")
        air = try device.computeTarget(.rgba16Float, 64, 32, depth: 32, label: "Aerial perspective")
        guard let buffer = device.makeBuffer(length: 9 * MemoryLayout<V4>.stride, options: .storageModePrivate)
        else { throw MetalFailure.allocation("skylight") }
        ambient = buffer
    }

    /// `whole` paints every cloud at once, for stills and after a change of weather.
    func update(_ command: MTLCommandBuffer, _ frame: Frame, weather: Weather, whole: Bool) throws {
        let changed = known != weather
        let all = whole || !seeded
        try command.compute("Sky") { encoder in
            encoder.set(frame, at: 0)
            if !seeded {
                encoder.setTexture(vapourVolume, index: 0)
                encoder.run(vapour, over: vapourVolume)
            }
            if changed {
                encoder.setTexture(clear, index: 0)
                encoder.run(transmit, over: clear)
                encoder.setTexture(scattered, index: 1)
                encoder.run(many, over: scattered)
                encoder.setTextures([clear, scattered, air])
                encoder.run(reach, over: air)
            }
            // The first pass needs skylight before there is a sky, so it runs twice.
            for _ in 0..<(all ? 2 : 1) {
                let width = all ? clouds.width : clouds.width / Self.slices
                encoder.set(SIMD2<UInt32>(all ? 0 : UInt32(slice * width), 0), at: 1)
                encoder.setBuffer(ambient, offset: 0, index: 2)
                encoder.setTextures([vapourVolume, clear, scattered, clouds])
                encoder.run(cumulus, over: clouds, size: MTLSize(width: width, height: clouds.height, depth: 1))
                guard all || slice % 8 == 7 else { continue }
                encoder.setTextures([clear, scattered, clouds, sky])
                encoder.run(view, over: sky)
                encoder.setBuffer(ambient, offset: 0, index: 1)
                encoder.setTexture(sky, index: 0)
                encoder.once(gather)
            }
        }
        if all || slice % 8 == 7 {
            try command.mipmaps(sky)
            if all {
                try command.compute("Skylight") { encoder in
                    encoder.setBuffer(ambient, offset: 0, index: 1)
                    encoder.setTexture(sky, index: 0)
                    encoder.once(gather)
                }
            }
        }
        slice = (slice + 1) % Self.slices
        known = weather
        seeded = true
    }
}
