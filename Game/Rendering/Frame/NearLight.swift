import EngineMetal
import Metal

/// How things close to each other shade and light one another, gathered from each finished picture for the next.
/// See Shaders/Frame/Near.metal.
final class NearLight {
    /// Fragment slots at which every lit surface reads the light and where it was measured.
    static let slots = 21..<23
    private let halve, gather, settle: MTLComputePipelineState
    private typealias Light = (light: MTLTexture, place: MTLTexture)
    /// Two results, so that one is read while the other is written.
    private struct Targets {
        let small, away: MTLTexture
        let raw: Light
        let settled: [Light]
    }
    private var targets = SizedPictures<Targets>()
    /// Bound when it is off: no place matches it, so everything counts as standing free.
    private let nothing: Light
    /// Nil turns it off.
    var rays: GraphicsQuality.NearRays?
    /// What the last frame found, which may have had another size.
    private var kept: Light?
    private var turn = 0

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        halve = try library.kernel("halveScene")
        gather = try library.kernel("gatherNear")
        settle = try library.kernel("settleNear")
        nothing = (
            try device.computeTarget(.rgba16Float, 1, 1, label: "No near light"),
            try device.computeTarget(.rg16Float, 1, 1, label: "No near sun")
        )
    }

    private func select(_ device: MTLDevice, width: Int, height: Int) throws -> Targets? {
        let (wide, high) = (width / 2, height / 2)
        func light(_ label: String) throws -> Light {
            (
                try device.computeTarget(.rgba16Float, wide, high, label: "Near light\(label)"),
                try device.computeTarget(.rg16Float, wide, high, label: "Near sun\(label)")
            )
        }
        try targets.select(wide, high) {
            Targets(
                small: try device.computeTarget(.rgba16Float, wide, high, label: "Near colour"),
                away: try device.computeTarget(.r32Float, wide, high, label: "Near distance"),
                raw: try light(", one frame"), settled: [try light(""), try light("")])
        }
        return targets.last
    }

    func bind(_ encoder: MTLRenderCommandEncoder) {
        let last = rays == nil ? nothing : kept ?? nothing
        encoder.setFragmentTextures([last.light, last.place], range: Self.slots)
    }

    func gather(
        _ command: MTLCommandBuffer, _ frame: Frame, color: MTLTexture, depth: MTLTexture, motion: MTLTexture
    ) throws {
        guard let rays, let target = try select(command.device, width: color.width, height: color.height) else {
            return kept = nil
        }
        turn = 1 - turn
        let (old, new) = (kept ?? nothing, target.settled[turn])
        try command.compute("Near light") { encoder in
            encoder.set(frame, at: 0)
            encoder.setTextures([color, depth, motion, target.small, target.away])
            encoder.run(halve, over: target.away)
            encoder.set(rays, at: 1)
            encoder.setTextures([target.small, target.away, target.raw.light, target.raw.place])
            encoder.run(gather, over: target.away)
            encoder.setTextures([
                target.raw.light, target.raw.place, old.light, old.place, motion, new.light, new.place,
            ])
            encoder.run(settle, over: target.away)
        }
        kept = new
    }
}
