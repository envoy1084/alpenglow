import EngineCore
import EngineMetal
import Metal
import simd

/// Clouds painted over a panorama a slice at a time, and the shade they throw over the basin.
/// Two finished paintings drift with the wind and blend while the next is made.
final class CloudLayer {
    private static let slices = 512
    private static let shadeSlices = 32
    private let vapour, cumulus, cast: MTLComputePipelineState
    /// Tiling noise: soft masses, puffs, fine puffs.
    let volume: MTLTexture
    private var paintings: [MTLTexture]
    /// Cloud clock at which each painting was begun, oldest first. The last is in progress.
    private var times: [Float] = [0, 0, 0]
    private var brush = Frame()
    private var slice = 0
    private var shadeSlice = 0
    private var seeded = false

    var older: MTLTexture { paintings[0] }
    var newer: MTLTexture { paintings[1] }

    init(_ device: MTLDevice, _ library: MTLLibrary, width: Int) throws {
        vapour = try library.kernel("bakeVapour")
        cumulus = try library.kernel("bakeClouds")
        cast = try library.kernel("castClouds")
        volume = try device.computeTarget(.rgba8Unorm, 128, 128, depth: 128, label: "Vapour")
        paintings = try Self.canvases(device, width)
    }

    private static func canvases(_ device: MTLDevice, _ width: Int) throws -> [MTLTexture] {
        try (0..<3).map { try device.computeTarget(.rgba16Float, width, width / 4, label: "Clouds \($0)") }
    }

    /// The next frame has to be painted whole.
    func resize(_ device: MTLDevice, width: Int) throws { paintings = try Self.canvases(device, width) }

    /// `whole` paints everything at once, for stills and after a cut in the weather.
    func prepare(_ frame: inout Frame, cirrus: Float, whole: Bool) {
        if slice == Self.slices {
            slice = 0
            paintings.append(paintings.removeFirst())
            times.append(times.removeFirst())
        }
        if whole || !seeded { times = [frame.wind.w, frame.wind.w, frame.wind.w] }
        frame.cloud = V4(
            frame.wind.w - times[0], frame.wind.w - times[1], Float(slice) / Float(Self.slices), cirrus)
        if whole || !seeded || slice == 0 {
            brush = frame
            times[2] = frame.wind.w
        }
    }

    /// The painting the picture shows after a cut, for a first look at the light it throws.
    func sketch(_ encoder: MTLComputeCommandEncoder, clear: MTLTexture, ambient: MTLBuffer) {
        brush(encoder, over: older, from: 0, width: older.width, clear, ambient)
    }

    private func brush(
        _ encoder: MTLComputeCommandEncoder, over target: MTLTexture, from start: Int, width: Int,
        _ clear: MTLTexture, _ ambient: MTLBuffer
    ) {
        encoder.set(brush, at: 0)
        encoder.setBuffer(ambient, offset: 0, index: 2)
        encoder.set(SIMD2<UInt32>(UInt32(start), 0), at: 1)
        encoder.setTextures([volume, clear, target])
        encoder.run(cumulus, over: target, size: MTLSize(width: width, height: target.height, depth: 1))
    }

    /// The shade of the same frame comes first: it makes the noise.
    func paint(
        _ encoder: MTLComputeCommandEncoder, clear: MTLTexture, ambient: MTLBuffer, whole: Bool
    ) {
        seeded = true
        for target in whole ? paintings : [paintings[2]] {
            let width = whole ? target.width : target.width / Self.slices
            brush(encoder, over: target, from: whole ? 0 : slice * width, width: width, clear, ambient)
        }
        guard !whole else {
            slice = 0
            return
        }
        slice += 1
    }

    func shade(_ command: MTLCommandBuffer, _ frame: Frame, terrain: TerrainRenderer, whole: Bool) throws {
        let all = whole || terrain.shadeIsNew
        let mountains = terrain.mountains
        let height = all ? terrain.ridges.height : terrain.ridges.height / Self.shadeSlices
        try command.compute("Cloud shade") { encoder in
            if !seeded {
                encoder.setTexture(volume, index: 0)
                encoder.run(vapour, over: volume)
            }
            encoder.set(frame, at: 0)
            encoder.set(SIMD2<UInt32>(0, all ? 0 : UInt32(shadeSlice * height)), at: 1)
            for (extent, heights, shade) in [
                (terrain.survey.basin, terrain.basin, terrain.ridges),
                (mountains.extent, mountains.heights, mountains.shade),
            ] {
                encoder.set(extent, at: 2)
                encoder.setTextures([volume, heights, shade])
                encoder.run(cast, over: shade, size: MTLSize(width: shade.width, height: height, depth: 1))
            }
        }
        shadeSlice = (shadeSlice + 1) % Self.shadeSlices
    }
}
