import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Everything that lies or grows on the shore: boulders, ledges, dead wood, cobbles, ferns, grass, reeds, water plants.
/// Large things have fixed places from Art/Shore/scatter.py. Small ones grow around the eye by rule. The GPU picks what to
/// draw and at which of three levels of detail.
final class ScatterRenderer {
    /// Mirrors `Kind` in Shaders/Land/Planted.h.
    private struct Kind {
        var shape: V4
        var use: SIMD4<Int32>
    }

    /// Mirrors `Field` in Shaders/Land/Planting.metal: one square of places tried around the eye.
    private struct Field {
        var spacing: Float
        var cells: Int32
        var group: Int32
        var reach: Float
    }

    // Mirrors Brush in Fronds.h. Both poses use this frame's eye as the origin.
    private struct Brush {
        var lastHull = identity
        var paddle = Matrix(diagonal: .zero)
        var lastPaddle = Matrix(diagonal: .zero)
    }

    private var brush = Brush()

    private struct Entry: Decodable {
        let name, sort: String
        let reach: Float
        /// Most of them near the eye at once, for kinds that grow by rule.
        var grown: Int?
        var sway: Float?
        var shadow: Bool?
    }

    private struct Skin {
        let color, surface: MTLTexture
    }

    enum View {
        /// What the eye sees.
        case seen
        /// What is near, one level coarser: in the mirror, and over a square of sun shadow, counted from the nearest.
        case mirror
        case shade(Int)

        static let all: [View] = [.seen, .mirror] + (0..<squares).map { .shade($0) }
        /// The widest square holds only trees.
        static let squares = 3

        var index: Int {
            switch self {
            case .seen: 0
            case .mirror: 1
            case .shade(let square): 2 + square
            }
        }

        /// Whether it ever shows a kind. Leaves matter only in the sharpest shadow.
        func holds(shadow: Bool, solid: Bool) -> Bool {
            switch self {
            case .seen: true
            case .mirror: shadow
            case .shade(let square): shadow && (solid || square == 0)
            }
        }
    }

    /// Mirrors `Others` in Shaders/Land/Planting.metal: what the views besides the eye's reach.
    private struct Others {
        var mirror: (V4, V4, V4, V4)
        var right, up: V4
        var squares: (V4, V4, V4)
        var drawn: SIMD4<Int32>
    }

    private static let levels = 3
    private static let fields = [
        Field(spacing: 0.15, cells: 320, group: 0, reach: 24),
        Field(spacing: 0.55, cells: 256, group: 1, reach: 70),
        Field(spacing: 0.42, cells: 264, group: 2, reach: 55),
        Field(spacing: 0.95, cells: 316, group: 3, reach: 150),
        Field(spacing: 0.40, cells: 180, group: 4, reach: 36),
    ]

    private let sift, grow, cap: MTLComputePipelineState
    private let stone, leaf, castStone, castLeaf: MTLRenderPipelineState
    private let kinds: [Kind]
    private let casts: [Bool]
    private let models: [Model]
    private var skins: [String: Skin] = [:]
    private let planted, lakeside, table, buckets, blank, drawings, seen: MTLBuffer
    private let count: Int

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        let folder = assets.appendingPathComponent("Shore")
        let list = folder.appendingPathComponent("kinds.json")
        guard let text = try? Data(contentsOf: list) else {
            throw BuildError.resource("kinds.json is missing. Run make assets.")
        }
        let entries = try JSONDecoder().decode([Entry].self, from: text)
        // What lies on the ground, and what grows on the rock walls.
        let records = try ["Scatter.bin", "Nooks.bin"].reduce(into: Data()) { all, name in
            guard let file = try? Data(contentsOf: folder.appendingPathComponent(name)) else {
                throw BuildError.resource("\(name) is missing. Run make assets.")
            }
            all.append(file.dropFirst(8))
        }
        let band = try Data(contentsOf: folder.appendingPathComponent("Lakeside.bin"))
        count = records.count / 32
        let models = try entries.map {
            try Model(device, folder.appendingPathComponent("\($0.name).model"))
        }
        self.models = models
        let textures = TextureLibrary(device)
        for skin in Set(models.flatMap { $0.parts.map(\.skin) }) {
            let base = folder.appendingPathComponent(skin)
            skins[skin] = Skin(
                color: try textures.load(base.appendingPathExtension("color.ktx"), color: true),
                surface: try textures.load(base.appendingPathExtension("surface.ktx"), color: false))
        }
        let sorts = ["rock", "wood", "leaf", "weed"]
        casts = entries.map { $0.shadow ?? true }
        kinds = zip(entries, models).map { entry, model in
            Kind(
                shape: V4(model.middle.y, model.reach, entry.reach, entry.sway ?? 0),
                use: SIMD4(
                    Int32(sorts.firstIndex(of: entry.sort) ?? 0), entry.shadow ?? true ? 1 : 0,
                    model.parts[0].skin == "Limestone" ? 1 : 0, 0))
        }
        // Room for each kind, level and view, and a draw for each that starts with no instances.
        var rooms: [SIMD2<UInt32>] = []
        var draws: [MTLDrawIndexedPrimitivesIndirectArguments] = []
        var start: UInt32 = 0
        for view in View.all {
            for ((entry, model), kind) in zip(zip(entries, models), kinds) {
                let isHeld = view.holds(shadow: entry.shadow ?? true, solid: kind.use.x < 2)
                for level in 0..<Self.levels {
                    let full = entry.grown ?? 1600
                    let room = UInt32(!isHeld ? 1 : level == 2 ? full : full / 2)
                    let part = model.parts[level]
                    rooms.append(SIMD2(start, room))
                    draws.append(
                        MTLDrawIndexedPrimitivesIndirectArguments(
                            indexCount: UInt32(part.triangles.count * 3), instanceCount: 0,
                            indexStart: UInt32(part.triangles.lowerBound * 3), baseVertex: 0, baseInstance: start))
                    start += room
                }
            }
        }
        func buffer<Value: BitwiseCopyable>(_ values: [Value], _ label: String) throws -> MTLBuffer {
            let size = values.count * MemoryLayout<Value>.stride
            guard let buffer = device.makeBuffer(bytes: values, length: size) else {
                throw MetalFailure.allocation(label)
            }
            buffer.label = label
            return buffer
        }
        table = try buffer(kinds, "Shore kinds")
        buckets = try buffer(rooms, "Shore buckets")
        blank = try buffer(draws, "Shore draws, empty")
        guard
            let planted = records.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!, length: records.count)
            }),
            let lakeside = band.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!, length: band.count)
            }), let drawings = device.makeBuffer(length: blank.length, options: .storageModePrivate),
            let seen = device.makeBuffer(length: Int(start) * 32, options: .storageModePrivate)
        else { throw MetalFailure.allocation("shore") }
        self.lakeside = lakeside
        (self.planted, self.drawings, self.seen) = (planted, drawings, seen)
        sift = try library.kernel("siftScatter")
        grow = try library.kernel("growScatter")
        cap = try library.kernel("capScatter")
        stone = try library.pipeline("placeScatter", "paintStone") {
            $0.colorAttachments.addSceneTargets()
        }
        leaf = try library.pipeline("placeScatter", "paintHerb") {
            $0.colorAttachments.addSceneTargets()
        }
        castStone = try library.pipeline("castScatter", nil)
        castLeaf = try library.pipeline("castScatter", "cutShade") {
            $0.colorAttachments[0].pixelFormat = .invalid
        }
    }

    /// Choose what to draw. Runs before the shadow maps. `reach` is how far things lie, against the usual. Lists for
    /// a missing `mirror` and for squares that are not `redrawn` stay empty.
    func update(
        _ command: MTLCommandBuffer, _ frame: Frame, terrain: TerrainRenderer, craft: [ModelRenderer.Placed],
        reach: Float, mirror: Matrix?, shadows: [ShadowMaps.View], redrawn: (Int) -> Bool
    ) throws {
        let others = Others(
            mirror: ViewSides(mirror ?? frame.clip).each, right: shadows[0].right, up: shadows[0].up,
            squares: (shadows[0].centre, shadows[1].centre, shadows[2].centre),
            drawn: SIMD4(redrawn(0) ? 1 : 0, redrawn(1) ? 1 : 0, redrawn(2) ? 1 : 0, mirror == nil ? 0 : 1))
        brush = Brush(lastHull: craft[0].before.inverse)
        if craft.count > 1 {
            brush.paddle = craft[1].now.inverse
            brush.lastPaddle = craft[1].before.inverse
        }
        guard let blit = command.makeBlitCommandEncoder() else { throw MetalFailure.encoding("shore") }
        blit.copy(from: blank, sourceOffset: 0, to: drawings, destinationOffset: 0, size: blank.length)
        blit.endEncoding()
        try command.compute("Shore", concurrently: true) { encoder in
            encoder.set(frame, at: 0)
            encoder.setBuffer(table, offset: 0, index: 1)
            encoder.set(Int32(kinds.count), at: 2)
            encoder.setBuffer(drawings, offset: 0, index: 3)
            encoder.setBuffer(buckets, offset: 0, index: 4)
            encoder.setBuffer(seen, offset: 0, index: 5)
            encoder.setBuffer(planted, offset: 0, index: 6)
            encoder.set(reach, at: 9)
            encoder.set(others, at: 10)
            encoder.setComputePipelineState(sift)
            let group = MTLSize(width: 64, height: 1, depth: 1)
            encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1), threadsPerThreadgroup: group)
            encoder.set(terrain.survey, at: 6)
            encoder.setTextures(terrain.land + [terrain.photo, terrain.reliefs])
            encoder.setBuffer(lakeside, offset: 0, index: 8)
            encoder.setComputePipelineState(grow)
            for usual in Self.fields {
                var field = usual
                field.reach *= reach
                // More places are tried where the square would end before the reach does.
                field.cells = Int32(min(512, (Float(usual.cells) * max(1, reach) / 4).rounded(.up) * 4))
                encoder.set(field, at: 7)
                encoder.dispatchThreads(
                    MTLSize(width: Int(field.cells), height: Int(field.cells), depth: 1),
                    threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            }
            encoder.memoryBarrier(scope: .buffers)
            encoder.setComputePipelineState(cap)
            let draws = blank.length / MemoryLayout<MTLDrawIndexedPrimitivesIndirectArguments>.stride
            encoder.dispatchThreads(MTLSize(width: draws, height: 1, depth: 1), threadsPerThreadgroup: group)
        }
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, _ view: View, terrain: TerrainRenderer, sky: SkyLight,
        shadows: ShadowMaps
    ) {
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(seen, offset: 0, index: 2)
        withUnsafeBytes(of: terrain.survey) {
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 2)
        }
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setFragmentTextures(
            terrain.land + [terrain.colors, terrain.reliefs, sky.sky, sky.air, terrain.ridges, shadows.map])
        each(encoder, view, solid: stone, cut: leaf, kindSlot: 4)
    }

    /// `square` counts the shadow maps from the nearest.
    func castShadows(_ encoder: MTLRenderCommandEncoder, _ square: Int) {
        guard square < View.squares else { return }
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(seen, offset: 0, index: 2)
        each(encoder, .shade(square), solid: castStone, cut: castLeaf, kindSlot: 5)
    }

    private func each(
        _ encoder: MTLRenderCommandEncoder, _ view: View, solid: MTLRenderPipelineState,
        cut: MTLRenderPipelineState, kindSlot: Int
    ) {
        withUnsafeBytes(of: brush) {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 6)
        }
        let stride = MemoryLayout<MTLDrawIndexedPrimitivesIndirectArguments>.stride
        for (index, model) in models.enumerated()
        where view.holds(shadow: casts[index], solid: kinds[index].use.x < 2) {
            guard let skin = skins[model.parts[0].skin] else { continue }
            encoder.setRenderPipelineState(kinds[index].use.x < 2 ? solid : cut)
            encoder.set(kinds[index], at: kindSlot)
            encoder.setFragmentTexture(skin.color, index: 11)
            encoder.setFragmentTexture(skin.surface, index: 12)
            encoder.setVertexBuffer(model.mesh.vertices, offset: 0, index: 1)
            for level in 0..<Self.levels {
                let slot = (view.index * models.count + index) * Self.levels + level
                encoder.drawIndexedPrimitives(
                    type: .triangle, indexType: .uint32, indexBuffer: model.mesh.indices, indexBufferOffset: 0,
                    indirectBuffer: drawings, indirectBufferOffset: slot * stride)
            }
        }
    }
}
