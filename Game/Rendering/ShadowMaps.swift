import EngineCore
import EngineMetal
import Metal
import simd

/// Four squares of sun shadow around the eye: the boat, the bank, the near forest and the slopes above it.
final class ShadowMaps {
    static let widths: [Float] = [3.2, 34, 210, 1700]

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
    /// Metres up the sun's rays, beyond the half width, after which the sun's own breadth has blurred a shadow by
    /// more than a texel of the next wider square. The narrow squares take those shadows from there. Drawing every
    /// tree along a low ray into them would cost more than the whole picture.
    private static let blurred: [Float] = [8, 26]
    /// Squares that take their distant shadows from the next.
    private static let filled = 2
    private let fill: MTLRenderPipelineState
    /// What the second and third square hold, to read while a narrower one is drawn.
    private let wider: [MTLTexture]
    private static let bank = 1
    /// All but the first are kept for a while: the two wide squares hold only trees and stay until the sun moves or
    /// the view has drifted this far from them.
    private static let drift: [Float] = [0, 2, 22, 260]
    /// Radians the sun may move away from a kept square. A tree's shadow then lies a hand's breadth off.
    private static let turn: Float = 0.003
    /// A square as it was drawn, its centre in the world. It is read with the axes it was drawn with, or its shadows
    /// would slide until it is drawn anew.
    private var kept: [View?] = Array(repeating: nil, count: widths.count)
    private var stale: Set<Int> = []

    init(_ device: MTLDevice, _ library: MTLLibrary, texels: Int) throws {
        map = try device.renderTarget(
            .depth32Float, texels, texels, label: "Sun shadow", layers: Self.widths.count)
        test = try device.depthTest(write: true)
        fill = try library.pipeline("fullscreen", "castDistant", color: .invalid)
        wider = try (1...Self.filled).map {
            try device.renderTarget(.depth32Float, texels, texels, label: "Sun shadow \($0), read")
        }
    }

    /// How far up the sun's rays from its centre a square draws what casts shadows itself.
    static func near(_ index: Int) -> Float { index < filled ? widths[index] + blurred[index] : .infinity }

    /// `focus` is what the sharpest square should hold, usually the kayak. `schedule` says when the others may be
    /// drawn anew. A square that no longer reaches the view does not wait.
    func prepare(_ frame: inout Frame, eye: V3, forward: V3, focus: V3, _ schedule: inout FrameSchedule) -> [View]
    {
        let flat = normalize(V3(forward.x, 0, forward.z) + V3(0, 0, 1e-4))
        let fresh = Self.widths.enumerated().map { index, width in
            square(
                index, around: index == 0 ? focus + V3(0, 0.4, 0) : index == 3 ? eye : eye + flat * width * 0.72,
                sun: simd_make_float3(frame.sun))
        }
        for (index, view) in fresh.enumerated() where index != Self.bank {
            if needs(index, view, limit: schedule.whole ? 1 : 3) || (needs(index, view) && schedule.claimShadow())
            {
                keep(index, view)
            }
        }
        if schedule.bank || needs(Self.bank, fresh[Self.bank]) { keep(Self.bank, fresh[Self.bank]) }
        let views = zip(kept, fresh).map { kept, fresh -> View in
            var view = kept ?? fresh
            view.centre -= V4(eye, 0)
            return view
        }
        // Depth covers four half widths each way. Casters farther up the ray are clamped, not lost.
        func each(_ value: (View) -> V4) -> (V4, V4, V4, V4) {
            (value(views[0]), value(views[1]), value(views[2]), value(views[3]))
        }
        (frame.cascade, frame.squareSun) = (each(\.centre), each(\.sun))
        (frame.squareRight, frame.squareUp) = (each(\.right), each(\.up))
        (frame.sunRight, frame.sunUp) = (views[0].right, V4(simd_make_float3(views[0].up), frame.sunUp.w))
        return views
    }

    private func keep(_ index: Int, _ view: View) {
        kept[index] = view
        stale.insert(index)
    }

    /// Whether the kept square has fallen behind by `limit` times what may be seen of it.
    private func needs(_ index: Int, _ view: View, limit: Float = 1) -> Bool {
        guard index > 0, let old = kept[index] else { return true }
        return distance(old.centre, view.centre) >= Self.drift[index] * limit
            || distance(old.sun, view.sun) >= Self.turn * limit
    }

    /// Whole texels keep edges still while the boat moves.
    private func square(_ index: Int, around centre: V3, sun: V3) -> View {
        let width = Self.widths[index]
        let right = normalize(cross([0, 1, 0.001], sun))
        let up = cross(sun, right)
        let texel = 2 * width / Float(map.width)
        let x = (dot(centre, right) / texel).rounded() * texel
        let y = (dot(centre, up) / texel).rounded() * texel
        return View(
            right: V4(right, 0.125), up: V4(up, 0), sun: V4(sun, 0),
            centre: V4(right * x + up * y + sun * dot(centre, sun), width))
    }

    /// Whether this frame draws the square anew.
    func redraws(_ index: Int) -> Bool { stale.contains(index) }

    func draw(
        _ command: MTLCommandBuffer, _ frame: Frame, views: [View],
        _ encode: (MTLRenderCommandEncoder, Int) throws -> Void
    ) throws {
        for (index, view) in views.enumerated().reversed() where redraws(index) {
            try command.render("Shadow \(index)", depth: map, layer: index) { encoder in
                encoder.setDepthStencilState(test)
                encoder.setDepthClipMode(.clamp)
                encoder.setDepthBias(-2, slopeScale: -2.2, clamp: 0)
                encoder.set(frame, at: 0)
                encoder.set(view, at: 4)
                if index < Self.filled {
                    encoder.setRenderPipelineState(fill)
                    encoder.set(views[index + 1], at: 5)
                    encoder.set(Self.near(index), at: 6)
                    encoder.setFragmentTexture(wider[index], index: 0)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                }
                try encode(encoder, index)
            }
            if (1...Self.filled).contains(index) {
                guard let blit = command.makeBlitCommandEncoder() else {
                    throw MetalFailure.encoding("Shadow copy")
                }
                blit.copy(
                    from: map, sourceSlice: index, sourceLevel: 0, to: wider[index - 1], destinationSlice: 0,
                    destinationLevel: 0, sliceCount: 1, levelCount: 1)
                blit.endEncoding()
            }
        }
        stale = []
    }
}
