import EngineCore
import EngineMetal
import Metal
import simd

/// The lake bed, the banks and the mountains.
final class TerrainRenderer {
    struct Survey {
        var basin: V4
        var shore: V4
        /// Centre X and Z, width, spacing.
        var falls: V4
    }

    let survey: Survey
    let basin, shore, falls: MTLTexture
    /// Shade of the mountains (height it reaches, openness) and of the clouds.
    let ridges: MTLTexture
    let mountains: Mountains
    let photo, cover, fallsCover, woods, colors, reliefs: MTLTexture
    /// Heights and cover, in the order the shore's shaders take them.
    var land: [MTLTexture] { [basin, shore, falls, cover, fallsCover] }
    private let grid, coarse: TerrainClipmap
    let bounds: HeightBounds
    private let placeGround, placeMountains, paint: MTLRenderPipelineState
    private let always: MTLDepthStencilState
    private let cast: MTLComputePipelineState
    /// Metres of lake that let nothing of the bed through.
    private static let darkness: Float = 20
    private var sun: V3?
    /// The mountain shade was traced again this frame, without its clouds.
    private(set) var shadeIsNew = false

    init(_ device: MTLDevice, _ library: MTLLibrary, lake: LakeSurvey, assets: URL, queue: MTLCommandQueue) throws
    {
        let textures = TextureLibrary(device)
        survey = Survey(
            basin: V4(lake.basin.low, lake.basin.range, lake.basin.width, lake.basin.spacing),
            shore: V4(lake.shore.low, lake.shore.range, lake.shore.width, lake.shore.spacing),
            falls: V4(LakeSurvey.fallsCentre.x, LakeSurvey.fallsCentre.y, lake.falls.width, lake.falls.spacing))
        basin = try textures.heights(lake.basin, float: false, queue: queue)
        shore = try textures.heights(lake.shore, float: true, queue: queue)
        falls = try textures.heights(lake.falls, float: true, queue: queue)
        photo = try textures.load(lake.folder.appendingPathComponent("Basin.ktx"), color: true)
        cover = try textures.load(lake.folder.appendingPathComponent("Cover.png"), color: false)
        fallsCover = try textures.load(lake.folder.appendingPathComponent("FallsCover.png"), color: false)
        woods = try textures.load(lake.folder.appendingPathComponent("Woods.png"), color: false)
        mountains = try Mountains(device, folder: assets.appendingPathComponent("Horizon"), queue: queue)
        let ground = assets.appendingPathComponent("Ground")
        colors = try textures.layers(ground.appendingPathComponent("Ground"), color: true, queue: queue)
        reliefs = try textures.layers(
            ground.appendingPathComponent("GroundRelief"), color: false, queue: queue)
        ridges = try device.computeTarget(.rgba16Float, 1024, 1024, label: "Mountain shade")
        grid = try TerrainClipmap(device: device, halfCells: 128, spacing: 0.1, levels: 10)
        coarse = try TerrainClipmap(device: device, halfCells: 64, spacing: 0.4, levels: 9)
        bounds = HeightBounds(lake)
        func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            try library.pipeline(vertex, fragment) { $0.colorAttachments.addSceneTargets() }
        }
        placeGround = try pipeline("raiseGround", "placeGround")
        placeMountains = try pipeline("raiseMountains", "placeGround")
        paint = try pipeline("fullscreen", "paintGround")
        always = try device.depthTest(.always, write: false)
        cast = try library.kernel("castRidges")
    }

    func update(_ command: MTLCommandBuffer, _ frame: Frame) throws {
        let towards = simd_make_float3(frame.sun)
        shadeIsNew = sun.map { distance($0, towards) > 0.004 } ?? true
        guard shadeIsNew else { return }
        sun = towards
        try command.compute("Mountain shade") { encoder in
            encoder.set(frame, at: 0)
            encoder.set(mountains.extent, at: 2)
            for (extent, heights, shade) in [
                (survey.basin, basin, ridges), (mountains.extent, mountains.heights, mountains.shade),
            ] {
                encoder.set(extent, at: 1)
                encoder.setTextures([heights, mountains.heights, shade])
                encoder.run(cast, over: shade)
            }
        }
    }

    /// Marks the pixels where the ground is the nearest thing so far. `pixel` is its size in radians.
    func place(_ encoder: MTLRenderCommandEncoder, _ frame: Frame, mirror: Bool, pixel: Float) {
        encoder.setRenderPipelineState(placeGround)
        encoder.setCullMode(.none)
        encoder.set(survey, at: 2)
        encoder.setVertexTextures([basin, shore, falls, reliefs, cover, fallsCover, woods])
        let eye = simd_make_float3(frame.eye)
        let sides = ViewSides(frame.clip)
        (mirror ? coarse : grid).draw(encoder, around: [eye.x, eye.z]) { low, high, spacing in
            // Heights are averaged over a cell, rocks stand out by a pace or two, woods add up to forty metres,
            // and the Earth curves away.
            guard let ground = bounds(low - 2 * spacing - 4, high + 2 * spacing + 4) else { return true }
            guard ground.y > (mirror ? -3 : -Self.darkness) else { return false }
            let far = max(abs(low - [eye.x, eye.z]), abs(high - [eye.x, eye.z]))
            let drop = length_squared(far) / 1.272e7
            return sides.sees(
                low: V3(low.x - 4, ground.x - 4 - drop, low.y - 4) - eye,
                high: V3(high.x + 4, ground.y + 4 + (length(far) > 900 ? 40 : 0), high.y + 4) - eye)
        }
        encoder.setRenderPipelineState(placeMountains)
        // Ripples break up what the lake mirrors, so half as fine will do there.
        mountains.draw(encoder, frame, stray: mirror ? pixel : pixel / 2)
    }

    /// Paints the marked pixels that nothing covered since.
    func paint(_ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps) {
        encoder.setRenderPipelineState(paint)
        encoder.setDepthStencilState(always)
        encoder.set(survey, at: 2)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setFragmentTextures([
            basin, shore, photo, cover, colors, reliefs, sky.sky, sky.air, ridges, shadows.map,
            falls, fallsCover, woods, mountains.photo, mountains.normals, mountains.shade,
            sky.clouds.older, sky.clouds.newer,
        ])
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
