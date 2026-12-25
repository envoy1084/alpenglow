import EngineCore
import EngineMetal
import Metal
import simd

/// The lake surface: swell shared with the physics, wind ripples, and the waves the boat makes.
final class WaterRenderer {
    /// Points along each side of the tiles the lake is drawn with. Mirrors `finest` in Shaders/Water/Waves.metal.
    private static let tile = 512

    private let ripplePoints: Int
    private let raise, seed, grow, finish, store: MTLComputePipelineState
    private let place, paint: MTLRenderPipelineState
    private let cover: MTLDepthStencilState
    private var grid: TerrainClipmap
    private let slope, chopSeed, rippleSeed, ripples, leans, chop, ripple: MTLTexture
    /// Direction and speed of the wind the ripples were seeded for.
    private var seeded: V3?
    /// Set while the eye is in the boathouse.
    var opening: BoathouseOpening?
    private var turn = 0
    /// Sideways and upward shift of the swell, and the foam on its crests.
    let shape: MTLTexture
    let wake: WakeField
    let caustics: CausticMap
    let spray: SprayRenderer
    /// Pictures of the scene's size.
    private struct Targets {
        let behind, bed, restless: MTLTexture
        let places: [MTLTexture]
    }
    private var targets = SizedPictures<Targets>()
    var behind: MTLTexture? { targets.last?.behind }
    var bed: MTLTexture? { targets.last?.bed }
    /// Where the picture is lake, for the temporal rebuild.
    var restless: MTLTexture? { targets.last?.restless }
    private(set) var hull: HullField
    /// Where the nearest water of each pixel is, while the lake is drawn.
    var places: [MTLTexture] { targets.last?.places ?? [] }
    private var swirls: [WakeField.Swirl] = []
    /// Shows the way on the guided day.
    var lane = Lane(nil, wind: 0)
    private let mark: MTLComputePipelineState

    /// Every pipeline of the lake pass names all its targets: motion, then `WaterPlace` in Shaders/Water/Water.metal.
    static func addTargets(_ spec: MTLRenderPipelineDescriptor) {
        spec.colorAttachments[1].pixelFormat = .rg16Float
        for (index, format) in placeFormats.enumerated() { spec.colorAttachments[2 + index].pixelFormat = format }
    }
    private static let placeFormats: [MTLPixelFormat] = [.rgba32Float, .rg32Float, .rgba16Float]

    init(
        _ device: MTLDevice, _ library: MTLLibrary, hull: HullField, cells: Int, grids: GraphicsQuality.WaterGrids
    )
        throws
    {
        let n = grids.ripples
        ripplePoints = n
        raise = try library.kernel(
            "raiseSwell", constants: .waves(Self.tile, columns: false, inverse: true))
        seed = try library.kernel("seedRipples")
        grow = try library.kernel("growRipples", constants: .waves(n, columns: false, inverse: true))
        finish = try library.kernel("finishRipples", constants: .waves(n, columns: true, inverse: true))
        store = try library.kernel("storeRipples")
        mark = try library.kernel("markWater")
        place = try library.pipeline("raiseWater", "placeWater", configure: Self.addTargets)
        paint = try library.pipeline("fullscreen", "paintWater", configure: Self.addTargets)
        cover = try device.depthTest(.always, write: false)
        self.hull = hull
        grid = try Self.surface(device, cells: cells)
        let wide = Self.tile
        shape = try device.computeTarget(.rgba16Float, wide, wide, label: "Swell", mipmaps: true)
        slope = try device.computeTarget(.rgba16Float, wide, wide, label: "Swell slope", mipmaps: true)
        chopSeed = try device.computeTarget(.rgba16Float, n, n, label: "Chop at the start")
        rippleSeed = try device.computeTarget(.rgba16Float, n, n, label: "Ripples at the start")
        ripples = try device.computeTarget(.rgba16Float, n, n, label: "Ripple spectrum")
        leans = try device.computeTarget(.rgba16Float, n, n, label: "Ripple lean")
        chop = try device.computeTarget(
            .rgba16Float, wide, wide, label: "Chop slope and its square", mipmaps: true)
        ripple = try device.computeTarget(
            .rgba16Float, wide, wide, label: "Ripple slope and its square", mipmaps: true)
        wake = try WakeField(device, library, points: grids.wake)
        caustics = try CausticMap(device, library, cells: grids.caustics)
        spray = try SprayRenderer(device, library)
    }

    func update(
        _ command: MTLCommandBuffer, _ frame: Frame, swell: Swell, hull: WakeField.Hull, contact: WaterContact,
        solids: [Obstacle], terrain: TerrainRenderer, sprayShare: Float, outfit: Outfit, isTied: Bool
    ) throws {
        self.hull.wear(outfit)
        try command.compute("Waves") { encoder in
            let order = SwellOrder(swell.packed)
            encoder.setList(order.waves, at: 0)
            encoder.setList(order.starts, at: 1)
            encoder.set(frame.wake.w, at: 2)
            encoder.setTextures([shape, slope])
            encoder.transform(raise, points: Self.tile, signals: 4)
            let wind = V3(frame.wind.x, frame.wind.y, frame.wind.z)
            // A shift this small does not show, and a turn of the weather is made of thousands of them.
            if seeded.map({ distance($0, wind) > 0.01 * min($0.z, 1) }) ?? true {
                seeded = wind
                encoder.set(wind, at: 0)
                encoder.setTextures([chopSeed, rippleSeed])
                encoder.run(seed, over: chopSeed)
            }
            encoder.set(frame.eye.w, at: 0)
            encoder.setTextures([chopSeed, rippleSeed, ripples, leans])
            encoder.transform(grow, points: ripplePoints, signals: 4)
            encoder.setTextures([ripples, leans])
            encoder.transform(finish, points: ripplePoints, signals: 4)
            encoder.setTextures([ripples, leans, chop, ripple, rippleSeed])
            encoder.run(store, over: chop)
        }
        try command.mipmaps(shape, slope, chop, ripple)
        // A boat that lies tied up in its house leaves no wake and throws no drops.
        turn += 1
        if isTied {
            swirls = []
            if turn % 2 == 0 {
                try caustics.update(command, frame, waves: [slope, chop, ripple, wake.shape, wake.trail])
            }
            return
        }
        try spray.update(command, frame, spouts: contact.spouts, shape: shape, wake: wake, share: sprayShare)
        try wake.advance(
            command, frame, hull: hull, contact: contact, solids: solids, swell: shape, terrain: terrain)
        swirls = contact.swirls
        try caustics.update(command, frame, waves: [slope, chop, ripple, wake.shape, wake.trail])
    }

    func remesh(_ device: MTLDevice, cells: Int) throws {
        grid = try Self.surface(device, cells: cells)
    }

    /// Rings that reach equally far however fine they are.
    private static func surface(_ device: MTLDevice, cells: Int) throws -> TerrainClipmap {
        try TerrainClipmap(device: device, halfCells: cells, spacing: 0.04 * 128 / Float(cells), levels: 13)
    }

    /// The water bends light from what lies under it, so it needs a copy of the picture so far.
    func copyScene(_ command: MTLCommandBuffer, color: MTLTexture, depth: MTLTexture) throws {
        let device = color.device
        try targets.select(color.width, color.height) {
            Targets(
                behind: try device.renderTarget(
                    color.pixelFormat, color.width, color.height, label: "Under water"),
                bed: try device.renderTarget(
                    depth.pixelFormat, depth.width, depth.height, label: "Under water depth"),
                restless: try device.computeTarget(.r8Unorm, color.width, color.height, label: "Restless"),
                places: try Self.placeFormats.map {
                    try device.renderTarget(
                        $0, color.width, color.height, label: "Water place", transient: true)
                })
        }
        guard let blit = command.makeBlitCommandEncoder(), let behind, let bed else {
            throw MetalFailure.encoding("water copy")
        }
        blit.copy(from: color, to: behind)
        blit.copy(from: depth, to: bed)
        blit.endEncoding()
    }

    func markSurface(_ command: MTLCommandBuffer, depth: MTLTexture) throws {
        guard let restless else { return }
        try command.compute("Restless") { encoder in
            encoder.setTextures([bed, depth, restless])
            encoder.run(mark, over: restless)
        }
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, _ frame: Frame, sky: SkyLight, shadows: ShadowMaps,
        terrain: TerrainRenderer, mirror: MTLTexture, mirrorDepth: MTLTexture
    ) {
        encoder.setRenderPipelineState(place)
        encoder.set(terrain.survey, at: 2)
        encoder.setVertexTextures([shape, wake.shape, terrain.basin, terrain.shore, terrain.falls])
        encoder.setFragmentList(swirls, at: 6)
        encoder.set(Int32(swirls.count), at: 7)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setFragmentTextures([
            slope, wake.shape, chop, ripple, mirror, behind, bed, sky.sky, sky.air, terrain.ridges, shadows.map,
            wake.trail, terrain.basin, terrain.shore, shape, mirrorDepth, terrain.falls,
        ])
        encoder.setFragmentTexture(hull.grid, index: HullField.slot)
        encoder.set(hull.look, at: 8)
        encoder.set(lane, at: 9)
        encoder.setFragmentTexture(caustics.map, index: CausticMap.slot)
        encoder.setFragmentTexture(sky.clouds.volume, index: 21)
        let eye = simd_make_float3(frame.eye)
        let sides = ViewSides(frame.clip, through: opening)
        grid.draw(encoder, around: [eye.x, eye.z]) { low, high, _ in
            // Dry land hides the lake that is drawn under it.
            if let ground = terrain.bounds(low - 4, high + 4), ground.x > 5 { return false }
            let far = max(abs(low - [eye.x, eye.z]), abs(high - [eye.x, eye.z]))
            // No wave reaches higher than a few metres, nor sideways.
            return sides.sees(
                low: V3(low.x - 3, -4 - length_squared(far) / 1.272e7, low.y - 3) - eye,
                high: V3(high.x + 3, 4, high.y + 3) - eye)
        }
        encoder.setRenderPipelineState(paint)
        encoder.setDepthStencilState(cover)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
