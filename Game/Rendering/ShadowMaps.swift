import EngineCore
import EngineMetal
import Metal
import simd

/// Four squares of sun shadow around the eye: the boat, the bank, the near forest and the slopes above it.
final class ShadowMaps {
    static let widths: [Float] = [4.5, 34, 210, 1700]

    /// Mirrors `ShadowView` in the shaders.
    struct View {
        var right: V4
        var up: V4
        var sun: V4
        /// Centre relative to the eye, half width.
        var centre: V4
    }

    let map: MTLTexture
    private let test: MTLDepthStencilState
    private static let bank = 1
    /// All but the first are kept for a while: the two wide squares hold only trees and stay until the sun moves or the view has drifted this far from them.
    private static let drift: [Int: Float] = [bank: 2, 2: 22, 3: 260]
    private var kept: [Int: (centre: V3, sun: V3)] = [:]
    private var stale: Set<Int> = []

    init(_ device: MTLDevice, texels: Int) throws {
        map = try device.renderTarget(
            .depth32Float, texels, texels, label: "Sun shadow", layers: Self.widths.count)
        test = try device.depthTest(write: true)
    }

    /// `focus` is what the sharpest square should hold, usually the kayak. `bank` draws the second square anew.
    func prepare(_ frame: inout Frame, eye: V3, forward: V3, focus: V3, bank: Bool) -> [View] {
        let sun = simd_make_float3(frame.sun)
        let right = normalize(cross([0, 1, 0.001], sun))
        let up = cross(sun, right)
        // Depth covers four half widths each way. Casters farther up the ray are clamped, not lost.
        frame.sunRight = V4(right, 0.125)
        frame.sunUp = V4(up, 0)
        let flat = normalize(V3(forward.x, 0, forward.z) + V3(0, 0, 1e-4))
        let views = Self.widths.enumerated().map { index, width in
            var centre = index == 0 ? focus + V3(0, 0.4, 0) : index == 3 ? eye : eye + flat * width * 0.72
            if let drift = Self.drift[index] {
                if let old = kept[index], !(index == Self.bank && bank), distance(old.centre, centre) < drift,
                    distance(old.sun, sun) < 0.003
                {
                    centre = old.centre
                } else {
                    kept[index] = (centre, sun)
                    stale.insert(index)
                }
            }
            // Whole texels keep edges still while the boat moves.
            let texel = 2 * width / Float(map.width)
            let x = (dot(centre, right) / texel).rounded() * texel
            let y = (dot(centre, up) / texel).rounded() * texel
            centre = right * x + up * y + sun * dot(centre, sun)
            return View(
                right: V4(right, 0.125), up: V4(up, 0), sun: V4(sun, 0), centre: V4(centre - eye, width))
        }
        frame.cascade = (views[0].centre, views[1].centre, views[2].centre, views[3].centre)
        return views
    }

    /// Whether this frame draws the square anew.
    func redraws(_ index: Int) -> Bool { Self.drift[index] == nil || stale.contains(index) }

    func draw(
        _ command: MTLCommandBuffer, _ frame: Frame, views: [View],
        _ encode: (MTLRenderCommandEncoder, Int) throws -> Void
    ) throws {
        for (index, view) in views.enumerated() where redraws(index) {
            try command.render("Shadow \(index)", depth: map, layer: index) { encoder in
                encoder.setDepthStencilState(test)
                encoder.setDepthClipMode(.clamp)
                encoder.setDepthBias(-2, slopeScale: -2.2, clamp: 0)
                encoder.set(frame, at: 0)
                encoder.set(view, at: 4)
                try encode(encoder, index)
            }
        }
        stale = []
    }
}
