import EngineCore
import EngineMetal
import Metal
import simd

/// The shade that mountains throw over the basin and over the wide survey. A strip at a time is traced for a sun a
/// little ahead of the real one. Between two traces the edge of the shade glides along with the sun.
final class RidgeShade {
    /// One survey, and what is kept for each of its places.
    struct Map {
        let extent: V4
        let heights, shade: MTLTexture
        /// The shade of the clouds as it was cast last. See moveRidges in Shaders/Land/Ridges.metal.
        let clouds: MTLTexture

        init(_ device: MTLDevice, extent: V4, heights: MTLTexture, shade: MTLTexture) throws {
            (self.extent, self.heights, self.shade) = (extent, heights, shade)
            clouds = try device.computeTarget(.r16Float, shade.width, shade.height, label: "Shade of clouds")
        }
    }

    /// Where on its way the sun stood for the two traces that a strip lies between, and for what is shown.
    private struct Strip { var from, to, shown: Double }

    private static let strips = 32
    /// Radians that a trace looks ahead. It is less than the width of the sun, so nothing between is missed.
    private static let ahead: Double = 0.008
    /// Radians the sun may move before a strip is moved on. The edge of a shade is thirty-five times as wide.
    private static let glide: Double = 0.00026
    /// Under a quick sun, how many strips a frame are moved on, and by how much of what their clouds have changed.
    private static let brisk = 16
    private static let gain: Float = 0.12
    /// The pole of the sky over Lake Brienz.
    private static let pole = V3(0, 0.7280, -0.6856)

    let maps: [Map]
    /// Height and edge of the shade for the earlier and the later sun.
    private let courses: [MTLTexture]
    private let measure, trace, move: MTLComputePipelineState
    private var strips: [Strip] = []
    private var way = 0.0
    private var traced = 0
    private var moved = 0

    /// The second map must reach past the first.
    init(_ device: MTLDevice, _ library: MTLLibrary, _ maps: [Map]) throws {
        self.maps = maps
        courses = try maps.map {
            try device.computeTarget(.rgba16Float, $0.shade.width, $0.shade.height, label: "Course of the shade")
        }
        measure = try library.kernel("measureOpenness")
        trace = try library.kernel("castRidges")
        move = try library.kernel("moveRidges")
    }

    func update(_ command: MTLCommandBuffer, _ frame: Frame, _ schedule: inout FrameSchedule) throws {
        let sun = simd_make_float3(frame.sun)
        if schedule.whole || strips.isEmpty {
            try command.compute("Mountain shade") { encoder in
                if strips.isEmpty { measureOpenness(encoder) }
                cast(encoder, towards: sun, strip: nil)
                shift(encoder, strip: nil, share: 0, gain: 0)
            }
            way = 0
            strips = Array(repeating: Strip(from: 0, to: 0, shown: 0), count: Self.strips)
            return
        }
        guard schedule.sunStep > 0 else { return }
        let step = Double(schedule.sunStep)
        way += step
        let due = strips[traced].to <= way && schedule.claimStrip()
        // Enough strips to be round before the sun has moved on by `glide`.
        let count = Int((Double(Self.strips) * step / Self.glide).rounded(.up))
        let late = (0..<min(Self.strips, max(count, schedule.isQuick ? Self.brisk : 0)))
            .map { (moved + $0) % Self.strips }
            .filter { schedule.isQuick || way - strips[$0].shown > Self.glide / 2 }
        guard due || !late.isEmpty else { return }
        try command.compute("Mountain shade") { encoder in
            if due {
                cast(encoder, towards: Self.sun(sun, after: Self.ahead), strip: traced)
                strips[traced] = Strip(from: way, to: way + Self.ahead, shown: strips[traced].shown)
                traced = (traced + 1) % Self.strips
            }
            for index in late {
                let strip = strips[index]
                let share = min(1, (way - strip.from) / max(1e-9, strip.to - strip.from))
                shift(encoder, strip: index, share: Float(share), gain: schedule.isQuick ? Self.gain : 0)
                strips[index].shown = way
                moved = (index + 1) % Self.strips
            }
        }
    }

    /// Where the sun will be once it has moved by some radians. Like the stars it turns about the pole.
    private static func sun(_ sun: V3, after arc: Double) -> V3 {
        simd_quatf(angle: -Float(arc) / max(0.1, length(cross(pole, sun))), axis: normalize(pole)).act(sun)
    }

    private func measureOpenness(_ encoder: MTLComputeCommandEncoder) {
        for map in maps {
            encoder.set(map.extent, at: 1)
            encoder.setTextures([map.heights, nil, map.shade])
            encoder.run(measure, over: map.shade)
        }
    }

    /// Nil stands for all strips.
    private func run(
        _ encoder: MTLComputeCommandEncoder, _ kernel: MTLComputePipelineState, over target: MTLTexture,
        strip: Int?
    ) {
        let height = strip == nil ? target.height : target.height / Self.strips
        encoder.run(kernel, over: target, size: MTLSize(width: target.width, height: height, depth: 1))
    }

    private func row(_ strip: Int?) -> UInt32 { UInt32((strip ?? 0) * maps[0].shade.height / Self.strips) }

    private func cast(_ encoder: MTLComputeCommandEncoder, towards sun: V3, strip: Int?) {
        encoder.set(V4(sun, 0), at: 0)
        encoder.set(maps[1].extent, at: 2)
        encoder.set(row(strip), at: 3)
        encoder.set(strip == nil, at: 4)
        for (map, course) in zip(maps, courses) {
            encoder.set(map.extent, at: 1)
            encoder.setTextures([map.heights, maps[1].heights, course])
            run(encoder, trace, over: course, strip: strip)
        }
    }

    private func shift(_ encoder: MTLComputeCommandEncoder, strip: Int?, share: Float, gain: Float) {
        encoder.set(row(strip), at: 0)
        encoder.set(share, at: 1)
        encoder.set(gain, at: 2)
        for (map, course) in zip(maps, courses) {
            encoder.setTextures([course, map.clouds, map.shade])
            run(encoder, move, over: course, strip: strip)
        }
    }
}
