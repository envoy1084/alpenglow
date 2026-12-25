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
        if whole || !seeded {
            times = [frame.wind.w, frame.wind.w, frame.wind.w]
            // The first look at the new light must see nothing of the newer painting, which is still from before.
            slice = 0
        }
        frame.cloud = V4(
            frame.wind.w - times[0], frame.wind.w - times[1], Float(slice) / Float(Self.slices), cirrus)
        if slice == 0 {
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

    /// Paints everything where `slices` is nil. The shade of the same frame comes first: it makes the noise.
    func paint(_ encoder: MTLComputeCommandEncoder, clear: MTLTexture, ambient: MTLBuffer, slices: Int?) {
        seeded = true
        guard let slices else {
            for target in paintings { brush(encoder, over: target, from: 0, width: target.width, clear, ambient) }
            slice = 0
            return
        }
        let target = paintings[2]
        let width = target.width / Self.slices
        let count = min(slices, Self.slices - slice)
        brush(encoder, over: target, from: slice * width, width: count * width, clear, ambient)
        slice += count
    }

    func shade(_ command: MTLCommandBuffer, _ frame: Frame, over ridges: RidgeShade, _ schedule: FrameSchedule)
        throws
    {
        guard schedule.whole || schedule.cloudSlices > 0 else { return }
        let first = schedule.whole ? 0 : shadeSlice
        let count = schedule.whole ? Self.shadeSlices : min(schedule.cloudSlices, Self.shadeSlices - first)
        let height = ridges.maps[0].shade.height / Self.shadeSlices
        try command.compute("Cloud shade") { encoder in
            if !seeded {
                encoder.setTexture(volume, index: 0)
                encoder.run(vapour, over: volume)
            }
            encoder.set(frame, at: 0)
            encoder.set(SIMD2<UInt32>(0, UInt32(first * height)), at: 1)
            encoder.set(!schedule.whole && schedule.isQuick, at: 3)
            for map in ridges.maps {
                encoder.set(map.extent, at: 2)
                encoder.setTextures([volume, map.heights, map.shade, map.clouds])
                encoder.run(
                    cast, over: map.shade,
                    size: MTLSize(width: map.shade.width, height: count * height, depth: 1))
            }
        }
        shadeSlice = (first + count) % Self.shadeSlices
    }
}
