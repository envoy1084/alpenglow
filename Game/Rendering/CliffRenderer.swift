import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Both sides share an east/elevation grid. The mesh shader walks it in steps of 1, 2, 4 or 8.
struct CliffRenderer {
    private struct Head: Decodable {
        let rows, columns: Int
        let counts: [Int]
        let origin, low, high: V3
    }

    private struct View {
        var planes: (V4, V4, V4, V4)
        var origin: V4
        var eye: V4
        var grid: SIMD4<UInt32>
        var shadow: ShadowMaps.View
    }

    private let head: Head
    private let points, tiles: MTLBuffer
    private let rock, shade: MTLRenderPipelineState

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        let file = assets.appendingPathComponent("Shore/Giessbach.cliff")
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        guard bytes.count >= 8, bytes.prefix(4) == Data("ACLF".utf8) else {
            throw MetalFailure.invalidMesh(file.lastPathComponent)
        }
        let start = 8 + Int(bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        guard start <= bytes.count else { throw MetalFailure.invalidMesh(file.lastPathComponent) }
        let head = try JSONDecoder().decode(Head.self, from: bytes[8..<start])
        guard head.rows == 385, head.columns == 1025,
            head.counts == [1, 4, 16, 64].map({ (head.rows - 1) * (head.columns - 1) / (32 * $0) })
        else { throw MetalFailure.invalidMesh(file.lastPathComponent) }
        self.head = head
        let middle = start + head.columns * head.rows * 16
        guard bytes.count == middle + head.counts.reduce(0, +) * 32 else {
            throw MetalFailure.invalidMesh(file.lastPathComponent)
        }
        func upload(_ range: Range<Int>) throws -> MTLBuffer {
            guard
                let buffer = bytes.withUnsafeBytes({
                    device.makeBuffer(bytes: $0.baseAddress! + range.lowerBound, length: range.count)
                })
            else { throw MetalFailure.allocation("Giessbach cliff") }
            return buffer
        }
        points = try upload(start..<middle)
        tiles = try upload(middle..<bytes.count)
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
        var corner = V4(head.origin + head.low, Float(head.columns))
        encoder.setVertexBytes(&corner, length: MemoryLayout<V4>.stride, index: 4)
    }

    func draw(_ encoder: MTLRenderCommandEncoder, _ frame: Frame, shadow: ShadowMaps.View? = nil) {
        let eye = simd_make_float3(frame.eye)
        let centre = head.origin - eye
        let low = centre + head.low, high = centre + head.high
        let sides = ViewSides(frame.clip)
        let away = length(max(.zero, max(low, -high)))
        let level: Int
        var morph: Float = 0
        if let shadow {
            let q = (low + high) * 0.5 - simd_make_float3(shadow.centre)
            let reach = shadow.centre.w + length(high - low) * 0.5
            guard abs(dot(q, simd_make_float3(shadow.right))) <= reach,
                abs(dot(q, simd_make_float3(shadow.up))) <= reach
            else { return }
            level = shadow.centre.w < 10 ? 0 : shadow.centre.w < 100 ? 1 : shadow.centre.w < 400 ? 2 : 3
        } else {
            guard sides.sees(low: low, high: high), away < 1300 else { return }
            // A single stride keeps neighbours welded. Odd samples move to the next grid before the swap.
            let distance = away * min(1, frame.up.w * 1103)
            let swap: [Float] = [16, 48, 150]
            level = swap.firstIndex { distance < $0 } ?? 3
            if level < 3 { morph = simd_smoothstep(0.70, 1, distance / swap[level]) }
        }
        let count = head.counts[level]
        let grid = SIMD4<UInt32>(UInt32(head.columns), UInt32(head.rows), 1 << level, UInt32(count))
        let empty = ShadowMaps.View(right: .zero, up: .zero, sun: .zero, centre: .zero)
        var view = View(
            planes: sides.each, origin: V4(centre, morph), eye: frame.eye, grid: grid,
            shadow: shadow ?? empty)
        view.eye.w = frame.air.z
        encoder.setRenderPipelineState(shadow == nil ? rock : shade)
        encoder.setCullMode(.none)
        encoder.setObjectBytes(&view, length: MemoryLayout<View>.stride, index: 0)
        encoder.setObjectBuffer(tiles, offset: head.counts.prefix(level).reduce(0, +) * 32, index: 1)
        encoder.setMeshBytes(&view, length: MemoryLayout<View>.stride, index: 0)
        encoder.setMeshBuffer(points, offset: 0, index: 1)
        withUnsafeBytes(of: frame.clip) { encoder.setMeshBytes($0.baseAddress!, length: $0.count, index: 2) }
        encoder.drawMeshThreadgroups(
            MTLSize(width: (count + 31) / 32, height: 1, depth: 1),
            threadsPerObjectThreadgroup: MTLSize(width: 32, height: 1, depth: 1),
            threadsPerMeshThreadgroup: MTLSize(width: 96, height: 1, depth: 1))
    }
}
