import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// The woods: meshes nearby, pictures of trees far away. The GPU picks what each view needs.
final class ForestRenderer {
    /// Mirrors `Sight` in Shaders/Forest.metal.
    private struct Sight {
        var planes = (V4.zero, V4.zero, V4.zero, V4.zero)
        var near: V4
        var far: V4
        /// Towards the sun, and between which two distances along it a tree still matters.
        var depth = V4(0, 0, 0, 0)
        var span = SIMD2<Float>(-1, 1)
        /// How much larger this view shows things than the one the distances are for.
        var lens: Float = 1
        /// Share of the plants that stand.
        var share: Float = 1
    }

    /// What one view found: draw arguments for each kind and level, then for the pictures, and the plants they list.
    private struct Finding {
        let draws, seen: MTLBuffer
    }

    /// Metres at which the next level takes over, for a tree of 24 m through a lens of 48 degrees.
    private static let swaps = V4(25, 42, 85, 180)
    private static let pictureLevel = Float(Forest.levels)
    /// Squares of shadow fine enough to show single leaves. In the wider ones a texel is larger than a picture's.
    private static let meshShadows = 2
    private static let scene = 0
    private static let mirror = 1
    private static let shadow = 2

    private let meshes: TreeMeshes
    private let pictures: TreePictures
    private let leaves, reliefs: MTLTexture
    private let cover: [Float]
    private let plants, blank: MTLBuffer
    private let count: Int
    private let findings: [Finding]
    private let search: MTLComputePipelineState
    private let paint, paintMirror, card, cast, castCard: MTLRenderPipelineState
    /// Middle and reach of each wedge.
    private let bounds: MTLBuffer
    /// Mirrors `partRoom` in Shaders/Forest.metal.
    private static let wedgeRoom = 1024
    private static let arguments = MemoryLayout<MTLDrawIndexedPrimitivesIndirectArguments>.stride
    private var wholeAt: Int { meshes.wedges.count * Self.arguments }
    private var picturesAt: Int { wholeAt + wholes.count * Self.arguments }
    /// The coarser levels, drawn whole.
    private let wholes: [TreeMeshes.Part]

    init(_ device: MTLDevice, _ library: MTLLibrary, forest: Forest, queue: MTLCommandQueue) throws {
        let textures = TextureLibrary(device)
        leaves = try textures.layers(
            forest.folder.appendingPathComponent("Leaves"), color: true, queue: queue)
        reliefs = try textures.layers(
            forest.folder.appendingPathComponent("LeavesRelief"), color: false, queue: queue)
        cover = try JSONDecoder().decode(
            [[Float]].self, from: Data(contentsOf: forest.folder.appendingPathComponent("Leaves.json"))
        ).flatMap { $0 }
        let meshes = try TreeMeshes(device, forest)
        self.meshes = meshes
        pictures = try TreePictures(device, library, meshes: meshes, leaves: leaves, cover: cover, queue: queue)
        count = forest.count
        guard
            let plants = forest.plants.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)
            })
        else { throw MetalFailure.allocation("plants") }
        self.plants = plants

        // Any view may hold every plant at any level, so each list has room for all of them.
        var room = 0
        var draws = Data()
        var wholes: [TreeMeshes.Part] = []
        func add(_ part: TreeMeshes.Part, first: Int, count: Int, room more: Int) {
            var item = MTLDrawIndexedPrimitivesIndirectArguments(
                indexCount: UInt32(count), instanceCount: 0, indexStart: UInt32(part.first + first),
                baseVertex: Int32(part.base), baseInstance: UInt32(room))
            withUnsafeBytes(of: &item) { draws.append(contentsOf: $0) }
            room += more
        }
        for (index, wedge) in meshes.wedges.enumerated() {
            let (row, _) = index.quotientAndRemainder(dividingBy: TreeMeshes.wedgeCount)
            let (kind, level) = row.quotientAndRemainder(dividingBy: TreeMeshes.wedgeLevels)
            add(meshes.part(kind, level), first: wedge.first, count: wedge.count, room: Self.wedgeRoom)
        }
        for kind in Forest.kinds.indices {
            for level in TreeMeshes.wedgeLevels..<Forest.levels {
                let part = meshes.part(kind, level)
                add(part, first: 0, count: part.indices, room: forest.tally[kind])
                wholes.append(part)
            }
        }
        self.wholes = wholes
        let bounds = meshes.wedges.map { V4($0.middle, $0.count > 0 ? $0.reach : 0) }
        guard let bounds = device.makeBuffer(bytes: bounds, length: bounds.count * 16)
        else { throw MetalFailure.allocation("tree wedges") }
        self.bounds = bounds
        var item = MTLDrawPrimitivesIndirectArguments(
            vertexCount: 4, instanceCount: 0, vertexStart: 0, baseInstance: UInt32(room))
        withUnsafeBytes(of: &item) { draws.append(contentsOf: $0) }
        room += count
        guard let blank = draws.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) })
        else { throw MetalFailure.allocation("tree draws") }
        self.blank = blank
        findings = try (0..<(Self.shadow + ShadowMaps.widths.count)).map { _ in
            guard let draws = device.makeBuffer(length: blank.length, options: .storageModePrivate),
                let seen = device.makeBuffer(length: room * 8, options: .storageModePrivate)
            else { throw MetalFailure.allocation("tree lists") }
            return Finding(draws: draws, seen: seen)
        }
        search = try library.kernel("findPlants")
        func moving(_ spec: MTLRenderPipelineDescriptor) { spec.colorAttachments[1].pixelFormat = .rg16Float }
        func leafPipeline(mirrored: Bool) throws -> MTLRenderPipelineState {
            let constants = MTLFunctionConstantValues()
            withUnsafePointer(to: mirrored) { constants.setConstantValue($0, type: .bool, index: 0) }
            let place = try library.makeFunction(name: "placeLeaf", constantValues: constants)
            return try library.pipeline("placeCard", "paintLeaf") {
                moving($0)
                $0.vertexFunction = place
            }
        }
        paint = try leafPipeline(mirrored: false)
        paintMirror = try leafPipeline(mirrored: true)
        card = try library.pipeline("placeCard", "paintCard", configure: moving)
        cast = try library.pipeline("castLeaf", "cutCast", color: .invalid)
        castCard = try library.pipeline("castCard", "cutCard", color: .invalid)
    }

    /// The sides of a view, facing in.
    private static func sides(_ clip: Matrix) -> (V4, V4, V4, V4) {
        let rows = clip.transpose
        func side(_ v: V4) -> V4 { v / length(simd_make_float3(v)) }
        return (
            side(rows.columns.3 + rows.columns.0), side(rows.columns.3 - rows.columns.0),
            side(rows.columns.3 + rows.columns.1), side(rows.columns.3 - rows.columns.1)
        )
    }

    /// The four sides of a square of shadow.
    private static func sides(_ view: ShadowMaps.View) -> (V4, V4, V4, V4) {
        let centre = simd_make_float3(view.centre)
        func side(_ axis: V3) -> V4 { V4(axis, view.centre.w - dot(axis, centre)) }
        let right = simd_make_float3(view.right)
        let up = simd_make_float3(view.up)
        return (side(right), side(-right), side(up), side(-up))
    }

    /// How far down and up the sun's rays trees can shade a square, from its centre. Low light would otherwise
    /// gather the whole wood behind it, and what is farther off belongs to the shadow of the slopes.
    private static func casting(_ view: ShadowMaps.View) -> SIMD2<Float> {
        let width = view.centre.w
        let middle = dot(simd_make_float3(view.centre), simd_make_float3(view.sun))
        guard view.sun.y > -0.06 else { return [middle, middle] }
        return [middle - 4 * width, middle + max(4 * width, 160)]
    }

    /// List what each view of this frame shows. The shadow views come in the order of `ShadowMaps.widths`,
    /// and those that are not `redrawn` keep the picture they have. So does a missing mirror.
    func find(
        _ command: MTLCommandBuffer, _ frame: Frame, mirror: Frame?, shadows: [ShadowMaps.View],
        redrawn: (Int) -> Bool,
        quality: GraphicsQuality
    ) throws {
        // Half the height of the view at one metre, against that of the lens the distances are meant for.
        let lens = frame.up.w * frame.size.y / 2 / tan(24 * .pi / 180) / quality.treeReach
        let share = quality.treeShare
        var sights = [
            Sight(
                planes: Self.sides(frame.clip), near: Self.swaps,
                far: V4(0.0009, 0, Self.pictureLevel, 0.06), lens: lens, share: share),
            // The lake breaks up what it reflects, so it can do with less.
            Sight(
                planes: Self.sides(mirror?.clip ?? frame.clip), near: Self.swaps * V4(0.6, 0.6, 0.6, 0.5),
                far: V4(0.003, 3, Self.pictureLevel, 0.06), lens: lens, share: share),
        ]
        for (index, view) in shadows.enumerated() {
            let level = index < Self.meshShadows ? Float(index + 2) : Self.pictureLevel
            sights.append(
                Sight(
                    planes: Self.sides(view), near: .zero, far: V4(0, level, level, 0),
                    depth: view.sun, span: Self.casting(view), share: share))
        }
        guard let blit = command.makeBlitCommandEncoder() else { throw MetalFailure.encoding("tree draws") }
        for finding in findings {
            blit.copy(from: blank, sourceOffset: 0, to: finding.draws, destinationOffset: 0, size: blank.length)
        }
        blit.endEncoding()
        try command.compute("Find plants") { encoder in
            encoder.setComputePipelineState(search)
            encoder.set(frame, at: 0)
            encoder.setBuffer(plants, offset: 0, index: 1)
            meshes.kinds.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 2) }
            encoder.setBuffer(bounds, offset: 0, index: 7)
            for (index, (sight, finding)) in zip(sights, findings).enumerated()
            where index < Self.shadow ? index == Self.scene || mirror != nil : redrawn(index - Self.shadow) {
                encoder.set(sight, at: 3)
                encoder.setBuffer(finding.draws, offset: 0, index: 4)
                encoder.setBuffer(finding.draws, offset: picturesAt, index: 5)
                encoder.setBuffer(finding.seen, offset: 0, index: 6)
                encoder.dispatchThreads(
                    MTLSize(width: count, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: search.threadExecutionWidth, height: 1, depth: 1))
            }
        }
    }

    /// `near` adds the finest levels, which only the eye's own view holds.
    private func drawMeshes(_ encoder: MTLRenderCommandEncoder, _ finding: Finding, near: Bool) {
        encoder.setVertexBuffer(meshes.vertices, offset: 0, index: 1)
        func draw(_ index: Int) {
            encoder.drawIndexedPrimitives(
                type: .triangle, indexType: .uint32, indexBuffer: meshes.indices, indexBufferOffset: 0,
                indirectBuffer: finding.draws, indirectBufferOffset: index * Self.arguments)
        }
        // Near trees first, so that they hide what stands behind them before it is painted.
        let row = TreeMeshes.wedgeCount
        for level in 0..<TreeMeshes.wedgeLevels where near {
            for kind in Forest.kinds.indices {
                let start = (kind * TreeMeshes.wedgeLevels + level) * row
                for index in start..<(start + row) where meshes.wedges[index].count > 0 { draw(index) }
            }
        }
        let rest = Forest.levels - TreeMeshes.wedgeLevels
        for level in 0..<rest {
            for index in stride(from: level, to: wholes.count, by: rest) { draw(meshes.wedges.count + index) }
        }
    }

    private func drawPictures(_ encoder: MTLRenderCommandEncoder, _ finding: Finding) {
        encoder.drawPrimitives(
            type: .triangleStrip, indirectBuffer: finding.draws, indirectBufferOffset: picturesAt)
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture, mirror: Bool
    ) {
        let finding = findings[mirror ? Self.mirror : Self.scene]
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(plants, offset: 0, index: 2)
        encoder.setVertexBuffer(finding.seen, offset: 0, index: 4)
        encoder.setFragmentBuffer(plants, offset: 0, index: 2)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        meshes.kinds.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 3)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 4)
        }
        cover.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        encoder.setRenderPipelineState(mirror ? paintMirror : paint)
        encoder.setFragmentTextures([leaves, reliefs, sky.air, ridges, shadows.map])
        drawMeshes(encoder, finding, near: !mirror)
        encoder.setRenderPipelineState(card)
        encoder.setFragmentTextures([pictures.colors, pictures.reliefs])
        encoder.setFragmentTexture(pictures.views, index: 5)
        drawPictures(encoder, finding)
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder, _ index: Int) {
        let finding = findings[Self.shadow + index]
        encoder.setCullMode(.none)
        encoder.setVertexBuffer(plants, offset: 0, index: 2)
        encoder.setVertexBuffer(finding.seen, offset: 0, index: 5)
        meshes.kinds.withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 3)
            encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 3)
        }
        if index < Self.meshShadows {
            encoder.setRenderPipelineState(cast)
            cover.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
            encoder.setFragmentTexture(leaves, index: 0)
            drawMeshes(encoder, finding, near: false)
        } else {
            encoder.setRenderPipelineState(castCard)
            encoder.setFragmentTextures([pictures.colors, pictures.reliefs])
            drawPictures(encoder, finding)
        }
    }
}
