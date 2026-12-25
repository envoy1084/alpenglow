import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// The woods: meshes nearby, pictures of trees far away. The GPU picks what each view needs.
final class ForestRenderer {
    var opening: BoathouseOpening?
    /// Mirrors `Sight` in Shaders/Forest/Forest.metal.
    private struct Sight {
        var planes = (V4.zero, V4.zero, V4.zero, V4.zero)
        var near: V4
        var far: V4
        /// Towards the sun, and between which two distances along it a tree still matters. The next wider map
        /// holds what lies beyond the fourth number.
        var depth = V4(0, 0, 0, .infinity)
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
    private static let swaps = V4(14, 40, 62, 107)
    private static let pictureLevel = Float(Forest.levels)
    /// Squares of shadow fine enough to show single leaves. In the wider ones a texel is larger than a picture's.
    private static let meshShadows = 2
    private static let scene = 0
    private static let mirror = 1
    private static let shadow = 2

    private let terrain: TerrainRenderer
    private let meshes: TreeMeshes
    private let pictures: TreePictures
    private let leaves, reliefs: MTLTexture
    private let cover: [Float]
    private let plants, blank, wood: MTLBuffer
    let depths: DepthPyramid
    private let tips: MTLBuffer
    private let dripping: MTLRenderPipelineState
    private var wet: Float = 0
    private let branches: MTLRenderPipelineState
    private let count: Int
    private let findings: [Finding]
    private let search: MTLComputePipelineState
    private let paint, paintMirror, paintLeaves, card, distant, cast, castCard: MTLRenderPipelineState
    private static let arguments = MemoryLayout<MTLDrawIndexedPrimitivesIndirectArguments>.stride
    private var picturesAt: Int { meshes.parts.count * Self.arguments }
    private var closeAt: Int { picturesAt + MemoryLayout<MTLDrawPrimitivesIndirectArguments>.stride }
    private var branchesAt: Int { closeAt + MemoryLayout<MTLDrawPrimitivesIndirectArguments>.stride }

    init(
        _ device: MTLDevice, _ library: MTLLibrary, forest: Forest, terrain: TerrainRenderer,
        queue: MTLCommandQueue
    ) throws {
        self.terrain = terrain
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
        pictures = try TreePictures(
            device, library, meshes: meshes, leaves: leaves, surfaces: reliefs, cover: cover, queue: queue)
        count = forest.count
        guard
            let plants = forest.plants.withUnsafeBytes({
                device.makeBuffer(bytes: $0.baseAddress!, length: $0.count)
            })
        else { throw MetalFailure.allocation("plants") }
        self.plants = plants
        let drops = try Data(contentsOf: forest.folder.appendingPathComponent("Drips.bin"))
        guard !drops.isEmpty, drops.count.isMultiple(of: MemoryLayout<V4>.stride),
            let tips = drops.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) })
        else { throw BuildError.resource("Invalid Drips.bin. Run make bank.") }
        self.tips = tips

        // The eye may see every level of a kind at once, and keeps a separate list for the mesh
        // shader. Each mirror or shadow view asks for only one mesh level, so its levels can overlap.
        var room = count
        var coarse = 0
        var draws = Data(), trunks = Data()
        for (i, part) in meshes.parts.enumerated() {
            var item = MTLDrawIndexedPrimitivesIndirectArguments(
                indexCount: UInt32(part.indices), instanceCount: 0, indexStart: UInt32(part.first),
                baseVertex: Int32(part.base), baseInstance: UInt32(coarse))
            withUnsafeBytes(of: &item) { draws.append(contentsOf: $0) }
            item.indexCount = UInt32(part.wood)
            item.baseInstance = UInt32(room)
            withUnsafeBytes(of: &item) { trunks.append(contentsOf: $0) }
            let size = forest.tally[i / Forest.levels]
            room += size
            if (i + 1).isMultiple(of: Forest.levels) { coarse += size }
        }
        // Nearby cards fill depth before the long line of trees on the slope.
        for _ in 0..<2 {
            var item = MTLDrawPrimitivesIndirectArguments(
                vertexCount: 4, instanceCount: 0, vertexStart: 0, baseInstance: UInt32(coarse))
            withUnsafeBytes(of: &item) { draws.append(contentsOf: $0) }
            item.baseInstance = UInt32(room)
            withUnsafeBytes(of: &item) { trunks.append(contentsOf: $0) }
            coarse += count
            room += count
        }
        let rows = (meshes.kinds.map(\.count).max()! + 31) / 32
        let grid: [UInt32] = [0, rows, 1]
        grid.withUnsafeBytes {
            draws.append(contentsOf: $0); trunks.append(contentsOf: $0)
        }
        guard let wood = trunks.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) }),
            let blank = draws.withUnsafeBytes({ device.makeBuffer(bytes: $0.baseAddress!, length: $0.count) })
        else { throw MetalFailure.allocation("tree draws") }
        self.blank = blank
        self.wood = wood
        findings = try (0..<(Self.shadow + ShadowMaps.widths.count)).map { index in
            let entries: Int
            switch index {
            case Self.scene: entries = room
            case Self.mirror: entries = coarse
            default: entries = index < Self.shadow + Self.meshShadows ? forest.count : 2 * forest.count
            }
            guard let draws = device.makeBuffer(length: blank.length, options: .storageModePrivate),
                let seen = device.makeBuffer(length: entries * 8, options: .storageModePrivate)
            else { throw MetalFailure.allocation("tree lists") }
            return Finding(draws: draws, seen: seen)
        }
        depths = try DepthPyramid(library)
        search = try library.kernel("findPlants")
        let canopy = MTLMeshRenderPipelineDescriptor()
        canopy.objectFunction = try library.requiredFunction("chooseBoughs")
        canopy.meshFunction = try library.requiredFunction("spreadLeaves")
        canopy.fragmentFunction = try library.requiredFunction("placeOnLeaf")
        canopy.colorAttachments[0].pixelFormat = .rgba16Float
        canopy.colorAttachments.addSceneTargets()
        canopy.depthAttachmentPixelFormat = .depth32Float
        canopy.maxTotalThreadsPerObjectThreadgroup = 32
        canopy.maxTotalThreadsPerMeshThreadgroup = 96
        branches = try device.makeRenderPipelineState(descriptor: canopy, options: []).0
        func moving(_ spec: MTLRenderPipelineDescriptor) { spec.colorAttachments.addSceneTargets() }
        func leafPipeline(mirrored: Bool) throws -> MTLRenderPipelineState {
            let constants = MTLFunctionConstantValues()
            withUnsafePointer(to: mirrored) { constants.setConstantValue($0, type: .bool, index: 0) }
            let place = try library.makeFunction(name: "placeLeaf", constantValues: constants)
            return try library.pipeline("placeCard", mirrored ? "placeOnLeaf" : "paintWood") {
                moving($0)
                $0.vertexFunction = place
            }
        }
        paint = try leafPipeline(mirrored: false)
        paintMirror = try leafPipeline(mirrored: true)
        dripping = try library.pipeline("fallFromTwig", "paintDrip", configure: moving)
        paintLeaves = try library.pipeline("fullscreen", "paintLeaves", configure: moving)
        card = try library.pipeline("placeCard", "paintCard", configure: moving)
        distant = try library.pipeline("placeDistant", "paintDistant", configure: moving)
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
        ridges: MTLTexture, quality: GraphicsQuality
    ) throws {
        // Half the height of the view at one metre, against that of the lens the distances are meant for.
        let lens = frame.up.w * frame.size.y / 2 / tan(24 * .pi / 180) / quality.treeReach
        let share = quality.treeShare
        var sights = [
            Sight(
                planes: opening?.forest() ?? Self.sides(frame.clip), near: Self.swaps,
                far: V4(0.0009, 0, Self.pictureLevel, 0.06), lens: lens, share: share),
            // The lake breaks up what it reflects, so it can do with less.
            Sight(
                planes: opening?.forest() ?? Self.sides(mirror?.clip ?? frame.clip),
                near: Self.swaps * V4(repeating: 0.21),
                far: V4(0.003, 3, Self.pictureLevel, 0.06), lens: lens, share: share),
        ]
        for (index, view) in shadows.enumerated() {
            let level = index < Self.meshShadows ? Float(index + 2) : Self.pictureLevel
            let sun = simd_make_float3(view.sun)
            let near = dot(simd_make_float3(view.centre), sun) + ShadowMaps.near(index)
            sights.append(
                Sight(
                    planes: Self.sides(view), near: .zero, far: V4(0, level, level, 0),
                    depth: V4(sun, near), span: Self.casting(view), share: share))
        }
        guard let blit = command.makeBlitCommandEncoder() else { throw MetalFailure.encoding("tree draws") }
        func needed(_ index: Int) -> Bool {
            index < Self.shadow ? index == Self.scene || mirror != nil : redrawn(index - Self.shadow)
        }
        for (index, finding) in findings.enumerated() where needed(index) {
            blit.copy(
                from: index == Self.scene ? wood : blank, sourceOffset: 0, to: finding.draws, destinationOffset: 0,
                size: blank.length)
        }
        blit.endEncoding()
        try command.compute("Find plants", concurrently: true) { encoder in
            encoder.setComputePipelineState(search)
            encoder.setTexture(depths.map, index: 0)
            encoder.setTexture(ridges, index: 1)
            encoder.set(frame, at: 0)
            encoder.setBuffer(plants, offset: 0, index: 1)
            encoder.setBuffer(meshes.groups, offset: 0, index: 8)
            meshes.kinds.withUnsafeBytes { encoder.setBytes($0.baseAddress!, length: $0.count, index: 2) }
            for (index, (sight, finding)) in zip(sights, findings).enumerated()
            where needed(index) {
                encoder.set(sight, at: 3)
                encoder.setBuffer(finding.draws, offset: 0, index: 4)
                encoder.setBuffer(finding.draws, offset: picturesAt, index: 5)
                encoder.setBuffer(finding.seen, offset: 0, index: 6)
                encoder.setBuffer(finding.draws, offset: branchesAt, index: 7)
                encoder.dispatchThreads(
                    MTLSize(width: count, height: 1, depth: 1),
                    threadsPerThreadgroup: MTLSize(width: search.threadExecutionWidth, height: 1, depth: 1))
            }
        }
    }

    private func drawMeshes(_ encoder: MTLRenderCommandEncoder, _ finding: Finding, levels: Range<Int>) {
        encoder.setVertexBuffer(meshes.vertices, offset: 0, index: 1)
        func draw(_ index: Int) {
            encoder.drawIndexedPrimitives(
                type: .triangle, indexType: .uint32, indexBuffer: meshes.indices, indexBufferOffset: 0,
                indirectBuffer: finding.draws, indirectBufferOffset: index * Self.arguments)
        }
        // Near trees first, so that they hide what stands behind them before it is painted.
        for level in levels {
            for kind in Forest.kinds.indices { draw(kind * Forest.levels + level) }
        }
    }

    private func drawPictures(_ encoder: MTLRenderCommandEncoder, _ finding: Finding) {
        encoder.drawPrimitives(
            type: .triangleStrip, indirectBuffer: finding.draws, indirectBufferOffset: picturesAt)
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, _ frame: Frame, sky: SkyLight, shadows: ShadowMaps,
        mirror: Bool
    ) {
        let ridges = terrain.ridges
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
        encoder.setFragmentTexture(sky.sky, index: 6)
        var survey = terrain.survey
        encoder.setVertexBytes(&survey, length: MemoryLayout<TerrainRenderer.Survey>.stride, index: 5)
        encoder.setVertexTextures([terrain.basin, terrain.shore, terrain.falls])
        encoder.setFragmentTexture(terrain.colors, index: 7)
        encoder.setFragmentTexture(terrain.reliefs, index: 8)
        drawMeshes(encoder, finding, levels: (mirror ? 3 : 0)..<Forest.levels)
        if !mirror {
            encoder.setRenderPipelineState(branches)
            var sight = Sight(planes: opening?.forest() ?? Self.sides(frame.clip), near: Self.swaps, far: .zero)
            encoder.setObjectBytes(&sight, length: MemoryLayout<Sight>.stride, index: 5)
            withUnsafeBytes(of: frame) {
                encoder.setObjectBytes($0.baseAddress!, length: $0.count, index: 0)
                encoder.setMeshBytes($0.baseAddress!, length: $0.count, index: 0)
            }
            meshes.kinds.withUnsafeBytes {
                encoder.setObjectBytes($0.baseAddress!, length: $0.count, index: 3)
                encoder.setMeshBytes($0.baseAddress!, length: $0.count, index: 3)
            }
            encoder.setObjectBuffer(meshes.branches, offset: 0, index: 1)
            encoder.setObjectBuffer(plants, offset: 0, index: 2)
            encoder.setObjectBuffer(finding.seen, offset: 0, index: 4)
            encoder.setObjectTexture(depths.map, index: 0)
            encoder.setMeshBuffer(meshes.vertices, offset: 0, index: 1)
            encoder.setMeshBuffer(plants, offset: 0, index: 2)
            encoder.drawMeshThreadgroups(
                indirectBuffer: finding.draws, indirectBufferOffset: branchesAt,
                threadsPerObjectThreadgroup: MTLSize(width: 32, height: 1, depth: 1),
                threadsPerMeshThreadgroup: MTLSize(width: 96, height: 1, depth: 1))
        }
        encoder.setRenderPipelineState(mirror ? distant : card)
        encoder.setVertexTexture(ridges, index: 0)
        encoder.setFragmentTextures([pictures.colors, pictures.reliefs])
        encoder.setFragmentTexture(pictures.views, index: 5)
        encoder.drawPrimitives(
            type: .triangleStrip, indirectBuffer: finding.draws, indirectBufferOffset: closeAt)
        encoder.setRenderPipelineState(distant)
        drawPictures(encoder, finding)

        guard !mirror else { return }
        wet = max(frame.air.w, wet - frame.day.w / 20)
        guard wet > 0 else { return }
        encoder.setRenderPipelineState(dripping)
        encoder.setVertexBuffer(tips, offset: 0, index: 1)
        encoder.setVertexBytes(&wet, length: MemoryLayout<Float>.stride, index: 4)
        encoder.drawPrimitives(
            type: .triangleStrip, vertexStart: 0, vertexCount: 4,
            instanceCount: tips.length / MemoryLayout<V4>.stride)
    }

    /// Lights the leaves that nothing covered since they were drawn. Depth plays no part any more.
    func paint(_ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture) {
        encoder.setRenderPipelineState(paintLeaves)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setFragmentTextures([leaves, reliefs, sky.air, ridges, shadows.map])
        encoder.setFragmentTexture(sky.sky, index: 6)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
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
            drawMeshes(encoder, finding, levels: (index + 2)..<(index + 3))
        } else {
            encoder.setRenderPipelineState(castCard)
            encoder.setFragmentTextures([pictures.colors, pictures.reliefs])
            drawPictures(encoder, finding)
        }
    }
}
