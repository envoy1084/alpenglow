import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// The Giessbach and the small streams beside the lake, from Art/Shore/water.py: water, mist, drops, and foam at the mouth.
final class StreamRenderer {
    var opening: BoathouseOpening?
    /// Mirrors `Splash` in Shaders/Water/Streams.h.
    private struct Splash {
        var place: SIMD4<Float>
        var way: SIMD4<Float>
    }

    private static let rowBytes = 112
    private static let across = 13
    /// Puffs of mist and drops at each splash.
    private static let sprites = 150 + 170

    private let water: MTLRenderPipelineState
    private let spray, foam: MTLRenderPipelineState
    private let rows, triangles: MTLBuffer
    private let streams: [(centre: V3, radius: Float, span: Range<Int>)]
    private let splashes, mouths: [Splash]

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        let data = try Data(contentsOf: assets.appendingPathComponent("Shore/Streams.water"))
        guard data.prefix(4) == Data("AWTR".utf8) else {
            throw BuildError.resource("Streams.water is not a stream file. Run make assets.")
        }
        func number(_ at: Int) -> Int {
            Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: UInt32.self) })
        }
        let sizes = (0..<number(4)).map { (rows: number(8 + $0 * 8), splashes: number(12 + $0 * 8)) }
        var indices: [UInt32] = []
        let start = 8 + sizes.count * 8
        var first = 0
        var courses: [(V3, Float, Range<Int>)] = []
        for size in sizes {
            let lower = indices.count
            var low = V3(repeating: Float.infinity), high = -low
            for row in first..<first + size.rows {
                let point = data.withUnsafeBytes {
                    $0.loadUnaligned(fromByteOffset: start + row * Self.rowBytes, as: V4.self)
                }
                low = simd_min(low, simd_make_float3(point))
                high = simd_max(high, simd_make_float3(point))
            }
            for row in first..<first + size.rows - 1 {
                for k in 0..<Self.across - 1 {
                    let a = UInt32(row * Self.across + k)
                    let b = a + UInt32(Self.across)
                    indices += [a, b, a + 1, a + 1, b, b + 1]
                }
            }
            courses.append(((low + high) * 0.5, distance(low, high) * 0.5 + 15, lower..<indices.count))
            first += size.rows
        }
        streams = courses
        var next = start + first * Self.rowBytes
        var splashes: [Splash] = []
        var mouths: [Splash] = []
        for size in sizes {
            let here = (0..<size.splashes).map { index in
                data.withUnsafeBytes {
                    $0.loadUnaligned(fromByteOffset: next + index * MemoryLayout<Splash>.stride, as: Splash.self)
                }
            }
            splashes += here
            mouths += here.suffix(1)
            next += size.splashes * MemoryLayout<Splash>.stride
        }
        (self.splashes, self.mouths) = (splashes, mouths)
        guard
            let rows = data.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress! + start, length: first * Self.rowBytes)
            }), let triangles = device.makeBuffer(bytes: indices, length: indices.count * 4)
        else { throw MetalFailure.allocation("streams") }
        (self.rows, self.triangles) = (rows, triangles)
        water = try library.pipeline("pourStream", "paintStream") {
            $0.colorAttachments.addSceneTargets()
            // Ground and stones are already painted, and the curtains come back to front. The motion blends too, so
            // the bed seen through thin water stays sharp.
            for index in 0...1 {
                let target = $0.colorAttachments[index]!
                target.isBlendingEnabled = true
                target.sourceRGBBlendFactor = .sourceAlpha
                target.destinationRGBBlendFactor = .oneMinusSourceAlpha
                target.sourceAlphaBlendFactor = .zero
                target.destinationAlphaBlendFactor = .one
            }
        }
        func layer(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            try library.pipeline(vertex, fragment, depth: .invalid) {
                let color = $0.colorAttachments[0]!
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .one
                color.destinationRGBBlendFactor = .sourceAlpha
                color.sourceAlphaBlendFactor = .zero
                color.destinationAlphaBlendFactor = .one
            }
        }
        spray = try layer("throwSpray", "paintSpray")
        foam = try layer("spreadFoam", "paintFoam")
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, terrain: TerrainRenderer
    ) {
        encoder.setRenderPipelineState(water)
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(rows, offset: 0, index: 1)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        withUnsafeBytes(of: terrain.survey) {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2)
        }
        encoder.setFragmentTextures([
            sky.sky, sky.air, terrain.ridges, shadows.map, terrain.cover, terrain.fallsCover,
        ])
        func draw(_ span: Range<Int>) {
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: span.count, indexType: .uint32, indexBuffer: triangles,
                indexBufferOffset: span.lowerBound * 4, instanceCount: 3)
        }
        if let opening {
            for course in streams where opening.sees(course.centre, radius: course.radius) { draw(course.span) }
        } else {
            draw(0..<(triangles.length / 4))
        }
    }

    /// After the lake. `bed` is the depth of the picture before the lake was drawn.
    func drawSpray(
        _ command: MTLCommandBuffer, _ frame: Frame, over color: MTLTexture, depth: MTLTexture, bed: MTLTexture?,
        sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture
    ) throws {
        func near(_ all: [Splash], _ reach: Float) -> [Splash] {
            all.filter {
                let spot = simd_make_float3($0.place)
                return distance(spot, simd_make_float3(frame.eye)) < reach
                    && (opening?.sees(spot, radius: 20) ?? true)
            }
            .sorted {
                distance_squared(simd_make_float3($0.place), simd_make_float3(frame.eye))
                    > distance_squared(simd_make_float3($1.place), simd_make_float3(frame.eye))
            }
        }
        let falls = near(splashes, 900)
        let foams = near(mouths, 250)
        guard !falls.isEmpty, let bed else { return }
        try command.render("Spray", color: color, keeping: true) { encoder in
            encoder.set(frame, at: 0)
            encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
            encoder.setFragmentTextures([depth, ridges, shadows.map, sky.sky, bed])
            if !foams.isEmpty {
                encoder.setRenderPipelineState(foam)
                encoder.setVertexBytes(foams, length: foams.count * MemoryLayout<Splash>.stride, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: foams.count)
            }
            encoder.setRenderPipelineState(spray)
            encoder.setVertexBytes(falls, length: falls.count * MemoryLayout<Splash>.stride, index: 1)
            encoder.drawPrimitives(
                type: .triangle, vertexStart: 0, vertexCount: Self.sprites * 6, instanceCount: falls.count)
        }
    }
}
