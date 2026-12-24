import EngineMetal
import Metal

/// How things close to each other shade and light one another, gathered from each finished picture for the next.
/// See Shaders/Near.metal.
final class NearLight {
    /// Fragment slots at which every lit surface reads the light and where it was measured.
    static let slots = 21..<23
    private let halve, gather, settle: MTLComputePipelineState
    private var small, away, rawLight, rawPlace: MTLTexture?
    /// Bound when it is off: no place matches it, so everything counts as standing free.
    private let nothing: (light: MTLTexture, place: MTLTexture)
    var isOn = true
    private var kept: [(light: MTLTexture, place: MTLTexture)] = []

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        halve = try library.kernel("halveScene")
        gather = try library.kernel("gatherNear")
        settle = try library.kernel("settleNear")
        nothing = (
            try device.computeTarget(.rgba16Float, 1, 1, label: "No near light"),
            try device.computeTarget(.rg16Float, 1, 1, label: "No near sun")
        )
    }

    func prepare(_ device: MTLDevice, width: Int, height: Int) throws {
        let (wide, high) = (width / 2, height / 2)
        small = try device.computeTarget(.rgba16Float, wide, high, label: "Near colour")
        away = try device.computeTarget(.r32Float, wide, high, label: "Near distance")
        rawLight = try device.computeTarget(.rgba16Float, wide, high, label: "Near light, one frame")
        rawPlace = try device.computeTarget(.rg16Float, wide, high, label: "Near sun, one frame")
        kept = try (0..<2).map { _ in
            (
                try device.computeTarget(.rgba16Float, wide, high, label: "Near light"),
                try device.computeTarget(.rg16Float, wide, high, label: "Near sun")
            )
        }
    }

    func bind(_ encoder: MTLRenderCommandEncoder) {
        let last = isOn ? kept.last ?? nothing : nothing
        encoder.setFragmentTextures([last.light, last.place], range: Self.slots)
    }

    func gather(
        _ command: MTLCommandBuffer, _ frame: Frame, color: MTLTexture, depth: MTLTexture, motion: MTLTexture
    ) throws {
        guard isOn, let small, let away, let rawLight, let rawPlace, let old = kept.last, let new = kept.first
        else {
            return
        }
        try command.compute("Near light") { encoder in
            encoder.set(frame, at: 0)
            encoder.setTextures([color, depth, motion, small, away])
            encoder.run(halve, over: away)
            encoder.setTextures([small, away, rawLight, rawPlace])
            encoder.run(gather, over: away)
            encoder.setTextures([rawLight, rawPlace, old.light, old.place, motion, new.light, new.place])
            encoder.run(settle, over: away)
        }
        kept.swapAt(0, 1)
    }
}
