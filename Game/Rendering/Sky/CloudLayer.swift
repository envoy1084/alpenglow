import EngineCore
import EngineMetal
import Metal
import simd

/// Clouds painted over a panorama a slice at a time, and the shade they throw over the basin.
/// Two finished paintings drift with the wind and blend while the next is made.
final class CloudLayer {
    static let slices = 512
    private static let shadeSlices = 32
    private let vapour, cumulus, cast: MTLComputePipelineState
    /// Tiling noise: soft masses, puffs, fine puffs.
    let volume: MTLTexture
    private var paintings: [MTLTexture]
    /// The three at full size, and a coarse one for what must be there at once: the first look at a new light, and the
    /// clouds behind the dark of a cut until a full painting takes their place.
    private var canvases: [MTLTexture]
    private let draft: MTLTexture
    private var coarse: MTLTexture
    private var isSketching = false
    /// Cloud clock at which each painting was begun, oldest first. The last is in progress.
    private var times: [Float] = [0, 0, 0]
    private var brush = Frame()
    private var slice = 0
    private var shadeSlice = 0
    private var seeded = false

    var older: MTLTexture { isSketching ? draft : paintings[0] }
    var newer: MTLTexture { isSketching ? draft : paintings[1] }

    init(_ device: MTLDevice, _ library: MTLLibrary, width: Int) throws {
        vapour = try library.kernel("bakeVapour")
        cumulus = try library.kernel("bakeClouds")
        cast = try library.kernel("castClouds")
        volume = try device.computeTarget(.rgba8Unorm, 128, 128, depth: 128, label: "Vapour")
        canvases = try Self.canvases(device, width)
        paintings = canvases
        coarse = try Self.canvas(device, width / 2)
        draft = try Self.canvas(device, 640)
    }

    private static func canvas(_ device: MTLDevice, _ width: Int) throws -> MTLTexture {
        try device.computeTarget(.rgba16Float, width, width / 4, label: "Clouds, \(width) wide")
    }

    private static func canvases(_ device: MTLDevice, _ width: Int) throws -> [MTLTexture] {
        try (0..<3).map { _ in try canvas(device, width) }
    }

    /// The next frame has to be painted whole.
    func resize(_ device: MTLDevice, width: Int) throws {
        canvases = try Self.canvases(device, width)
        paintings = canvases
        coarse = try Self.canvas(device, width / 2)
        slice = 0
    }

    /// `whole` paints everything at once, for stills and after a cut in the weather.
    func prepare(_ frame: inout Frame, cirrus: Float, whole: Bool) {
        if slice == Self.slices {
            slice = 0
            // The coarse one leaves for good, and a full one that nobody shows is painted next.
            paintings.removeFirst()
            paintings.append(canvases.first { free in !paintings.contains { $0 === free } } ?? canvases[0])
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

    /// A small painting for a first look at the light it throws. Until `paint` it is the one that shows.
    func sketch(_ encoder: MTLComputeCommandEncoder, clear: MTLTexture, ambient: MTLBuffer) {
        isSketching = true
        brush(encoder, over: draft, from: 0, width: draft.width, clear, ambient)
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

    /// Everything at once, `finely` for a still and else fast enough to stay unseen behind the dark of a cut.
    /// The shade of the same frame comes first: it makes the noise.
    func paintWhole(_ encoder: MTLComputeCommandEncoder, clear: MTLTexture, ambient: MTLBuffer, finely: Bool) {
        (seeded, isSketching) = (true, false)
        slice = 0
        let target = finely ? canvases[0] : coarse
        paintings = [target, target, canvases[1]]
        brush(encoder, over: target, from: 0, width: target.width, clear, ambient)
    }

    func paint(_ encoder: MTLComputeCommandEncoder, clear: MTLTexture, ambient: MTLBuffer, slices: Int) {
        let target = paintings[2]
        let count = min(slices, Self.slices - slice)
        let columns = Self.columns(of: target.width, from: slice, count: count)
        brush(encoder, over: target, from: columns.lowerBound, width: columns.count, clear, ambient)
        slice += count
    }

    /// The columns that some slices cover. A width need not divide by the slices: every column belongs to one of them.
    static func columns(of width: Int, from slice: Int, count: Int) -> Range<Int> {
        slice * width / slices..<(slice + count) * width / slices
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
