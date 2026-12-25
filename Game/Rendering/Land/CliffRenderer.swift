import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// The rock walls at the water. A mesh shader walks the grid of each in steps of 1, 2, 4 or 8.
final class CliffRenderer {
    /// Where the ground hides behind a wall, see Shaders/Land/Cliff.h.
    private struct Place {
        var corner: V4
        var turn: V4
    }

    private struct View {
        var planes: (V4, V4, V4, V4)
        var origin: V4
        var turn: V4
        var eye: V4
        var grid: SIMD4<UInt32>
        var shadow: ShadowMaps.View
    }

    private let walls: [CliffWall]
    private let places: [Place]
    private let points, tiles: MTLBuffer
    private let rock, shade: MTLRenderPipelineState

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        let folder = assets.appendingPathComponent("Shore")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        walls = try files.filter { $0.pathExtension == "cliff" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }.map(CliffWall.init)
        guard !walls.isEmpty else { throw BuildError.resource("No cliffs in Assets/Shore. Run make cliffs.") }
        places = walls.map {
            Place(
                corner: V4($0.head.origin.x, $0.head.origin.y + $0.head.low.y, $0.head.origin.z, $0.head.low.x),
                turn: V4($0.head.along.x, $0.head.along.y, 0, 0))
        }
        func upload(_ parts: [Data]) throws -> MTLBuffer {
            let whole = parts.reduce(into: Data()) { $0.append($1) }
            let buffer = whole.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }
            guard let buffer else { throw MetalFailure.allocation("Cliffs") }
            return buffer
        }
        points = try upload(walls.map(\.points))
        tiles = try upload(walls.map(\.tiles))
        let pipeline = MTLMeshRenderPipelineDescriptor()
        pipeline.objectFunction = try library.requiredFunction("chooseCliff")
        pipeline.meshFunction = try library.requiredFunction("raiseCliff")
        pipeline.depthAttachmentPixelFormat = .depth32Float
        pipeline.maxTotalThreadsPerObjectThreadgroup = 32
        pipeline.maxTotalThreadsPerMeshThreadgroup = 96
        shade = try device.makeRenderPipelineState(descriptor: pipeline, options: []).0
        pipeline.colorAttachments[0].pixelFormat = .rgba16Float
        pipeline.colorAttachments.addSceneTargets()
        pipeline.fragmentFunction = try library.requiredFunction("placeCliff")
        rock = try device.makeRenderPipelineState(descriptor: pipeline, options: []).0
    }

    func bindGround(_ encoder: MTLRenderCommandEncoder) {
        encoder.setVertexBuffer(points, offset: 0, index: 3)
        encoder.setVertexBytes(places, length: places.count * MemoryLayout<Place>.stride, index: 4)
        var count = Int32(places.count)
        encoder.setVertexBytes(&count, length: MemoryLayout<Int32>.stride, index: 5)
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, _ frame: Frame, shadow: ShadowMaps.View? = nil,
        through opening: BoathouseOpening? = nil
    ) {
        encoder.setRenderPipelineState(shadow == nil ? rock : shade)
        encoder.setCullMode(.none)
        withUnsafeBytes(of: frame.clip) { encoder.setMeshBytes($0.baseAddress!, length: $0.count, index: 2) }
        let sides = ViewSides(frame.clip, through: opening)
        for (index, wall) in walls.enumerated() {
            guard let (level, morph) = detail(wall, frame, sides, shadow: shadow) else { continue }
            let count = CliffWall.counts[level]
            let empty = ShadowMaps.View(right: .zero, up: .zero, sun: .zero, centre: .zero)
            var view = View(
                planes: sides.each, origin: V4(wall.head.origin - simd_make_float3(frame.eye), morph),
                turn: places[index].turn, eye: frame.eye,
                grid: [UInt32(CliffWall.grid.x), UInt32(CliffWall.grid.y), 1 << level, UInt32(count)],
                shadow: shadow ?? empty)
            view.eye.w = frame.air.z
            encoder.setObjectBytes(&view, length: MemoryLayout<View>.stride, index: 0)
            let first = CliffWall.counts.prefix(level).reduce(0, +) * 32
            encoder.setObjectBuffer(tiles, offset: index * CliffWall.tileBytes + first, index: 1)
            encoder.setMeshBytes(&view, length: MemoryLayout<View>.stride, index: 0)
            encoder.setMeshBuffer(points, offset: index * CliffWall.pointBytes, index: 1)
            encoder.drawMeshThreadgroups(
                MTLSize(width: (count + 31) / 32, height: 1, depth: 1),
                threadsPerObjectThreadgroup: MTLSize(width: 32, height: 1, depth: 1),
                threadsPerMeshThreadgroup: MTLSize(width: 96, height: 1, depth: 1))
        }
    }

    /// The level to draw a wall at and how far it has moved to the next, or nothing where it does not show.
    private func detail(
        _ wall: CliffWall, _ frame: Frame, _ sides: ViewSides, shadow: ShadowMaps.View?
    ) -> (Int, Float)? {
        let centre = wall.head.origin - simd_make_float3(frame.eye)
        let low = centre + wall.low, high = centre + wall.high
        if let shadow {
            let q = (low + high) * 0.5 - simd_make_float3(shadow.centre)
            let reach = shadow.centre.w + length(high - low) * 0.5
            guard abs(dot(q, simd_make_float3(shadow.right))) <= reach,
                abs(dot(q, simd_make_float3(shadow.up))) <= reach
            else { return nil }
            return (shadow.centre.w < 10 ? 0 : shadow.centre.w < 100 ? 1 : shadow.centre.w < 400 ? 2 : 3, 0)
        }
        let away = length(max(.zero, max(low, -high)))
        guard sides.sees(low: low, high: high), away < 1300 else { return nil }
        // A single stride keeps neighbours welded. Odd samples move to the next grid before the swap.
        let distance = away * min(1, frame.up.w * 1103)
        let swap: [Float] = [16, 48, 150]
        let level = swap.firstIndex { distance < $0 } ?? 3
        return (level, level < 3 ? simd_smoothstep(0.70, 1, distance / swap[level]) : 0)
    }
}
