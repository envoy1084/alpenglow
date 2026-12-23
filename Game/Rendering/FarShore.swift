import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Draws the villages, trains, lights and air traffic across the lake. The state is in Game/World/FarShore.
final class FarShore {
    /// Mirrors `Life` in Shaders/FarShore.h.
    private struct Life {
        var lights: V4
        var strike: V4
        var aloft: V4
    }

    /// Mirrors `Body` in Shaders/FarTraffic.metal.
    private struct Body {
        var now: Matrix
        var before: Matrix
        var size: V4
        var look: V4
    }

    private struct Block {
        let houses: Range<Int>
        let middle: V3
        let reach: Float
    }

    private struct Batch {
        let mesh: IndexedMesh
        let bodies: MTLBuffer
        let count: Int
    }

    private static let houseFloats = 12
    private static let gliderKind: Float = 5
    private static let linerKind: Float = 6
    private static let trailVertices = 128

    private let device: MTLDevice
    private let shapes: FarShoreShapes
    private let crestTrees: CrestTrees
    private let farmland: Farmland
    private let houses, streetLamps: MTLBuffer
    private let streetLampCount: Int
    private let blocks: [Block]
    private let paintHouse, paintBody, paintLamp, paintHome, paintShade, paintPuff, paintTrail,
        paintFlash: MTLRenderPipelineState
    private let covered, everywhere: MTLDepthStencilState
    private var life = Life(lights: .zero, strike: V4(0, 1, 0, 0), aloft: .zero)
    private var batches: [Batch] = []
    private var poses: [[Matrix]] = [[], [], []]
    private var lamps, puffs: (buffer: MTLBuffer, count: Int)?
    private var liners: [(place: V4, velocity: V4)] = []

    init(_ device: MTLDevice, _ library: MTLLibrary, life: FarShoreLife, lake: LakeSurvey, assets: URL) throws {
        self.device = device
        shapes = try FarShoreShapes(device)
        crestTrees = try CrestTrees(device, library, lake: lake)
        blocks = Self.blocks(life.houses)
        // Kinds follow Art/FarShore/bake.py: warm and white street lamps, landing stages, huts, the summit.
        let glows: [V3] = [
            V3(1, 0.58, 0.22) * 1.1, V3(1, 0.86, 0.66) * 1.2, V3(1, 0.72, 0.42) * 1.5, V3(1, 0.66, 0.34) * 2.4,
            V3(1, 0.95, 0.88) * 7,
        ]
        let standing = life.lamps.map { lamp in
            Lamp(
                place: V4(lamp.x, lamp.y, lamp.z, 0),
                glow: V4(glows[Int(lamp.w)] * (0.4 + 1.2 * (lamp.w - lamp.w.rounded(.down))), 1))
        }
        guard let houses = device.makeBuffer(bytes: life.houses, length: life.houses.count * 4),
            let lamps = device.makeBuffer(bytes: standing, length: standing.count * MemoryLayout<Lamp>.stride)
        else { throw MetalFailure.allocation("far shore") }
        (self.houses, streetLamps, streetLampCount) = (houses, lamps, standing.count)

        func solid(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            try library.pipeline(vertex, fragment) { $0.colorAttachments[1].pixelFormat = .rg16Float }
        }
        /// Laid over the picture. What shows through keeps its motion.
        func veil(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            try library.pipeline(vertex, fragment) {
                let color = $0.colorAttachments[0]!
                color.isBlendingEnabled = true
                color.destinationRGBBlendFactor = .oneMinusSourceAlpha
                color.destinationAlphaBlendFactor = .one
                color.sourceAlphaBlendFactor = .zero
                $0.colorAttachments[1].pixelFormat = .rg16Float
                $0.colorAttachments[1].writeMask = []
            }
        }
        /// Takes a share of the light already in the picture.
        func shade(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            try library.pipeline(vertex, fragment) {
                let color = $0.colorAttachments[0]!
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .zero
                color.destinationRGBBlendFactor = .sourceColor
                color.sourceAlphaBlendFactor = .zero
                color.destinationAlphaBlendFactor = .one
                $0.colorAttachments[1].pixelFormat = .rg16Float
                $0.colorAttachments[1].writeMask = []
            }
        }
        paintHouse = try solid("raiseHouse", "paintHouse")
        paintBody = try solid("placeBody", "paintBody")
        paintLamp = try veil("placeLamp", "paintSpark")
        paintHome = try veil("placeHomeLight", "paintSpark")
        paintShade = try shade("layHouseShade", "paintHouseShade")
        farmland = try Farmland(device, library, folder: assets.appendingPathComponent("FarShore"), shade: shade)
        paintPuff = try veil("placePuff", "paintPuff")
        paintTrail = try veil("placeTrail", "paintTrail")
        paintFlash = try veil("fullscreen", "paintFlash")
        covered = try device.depthTest(write: false)
        everywhere = try device.depthTest(.always, write: false)
    }

    /// Neighbours lie together in the file, a block of 700 m after another.
    private static func blocks(_ houses: [Float]) -> [Block] {
        var found: [Block] = []
        var start = 0
        let count = houses.count / houseFloats
        func place(_ index: Int) -> V3 { V3(houses[index * 12], houses[index * 12 + 1], houses[index * 12 + 2]) }
        func cell(_ index: Int) -> SIMD2<Float> {
            (SIMD2(place(index).x, place(index).z) / 700).rounded(.down)
        }
        for index in 1...max(1, count) where index == count || cell(index) != cell(start) {
            let places = (start..<index).map(place)
            let low = places.reduce(places[0]) { simd_min($0, $1) }
            let high = places.reduce(places[0]) { simd_max($0, $1) }
            found.append(
                Block(houses: start..<index, middle: (low + high) / 2, reach: distance(low, high) / 2 + 45))
            start = index
        }
        return found
    }

    private func upload<Value: BitwiseCopyable>(_ values: [Value]) throws -> (buffer: MTLBuffer, count: Int)? {
        guard !values.isEmpty else { return nil }
        guard let buffer = device.makeBuffer(bytes: values, length: values.count * MemoryLayout<Value>.stride)
        else {
            throw MetalFailure.allocation("far shore")
        }
        return (buffer, values.count)
    }

    /// Takes over what moved since the last frame.
    func prepare(_ state: FarShoreLife, _ weather: Weather, eye: V3) throws {
        let strike = state.storm.strike.map { $0.place - eye } ?? V3(0, 1000, 0)
        let wind = weather.windDirection * (9 + weather.windSpeed)
        life = Life(
            lights: V4(FarShoreLife.lampsOn(weather), FarShoreLife.windowsLit(weather), state.time, state.flash),
            strike: V4(strike, 0), aloft: V4(wind.x, wind.y, 0, 0))
        let liners = state.air.airliners
        self.liners = liners.map {
            (V4($0.position, $0.trail), V4($0.velocity, min(1, 0.25 + weather.cirrus)))
        }
        let vehicles = state.traffic.vehicles(weather)
        let wings = state.air.gliders(weather)
        let planes = liners.map { liner -> Matrix in
            let ahead = normalize(liner.velocity)
            return Matrix(
                V4(cross(ahead, V3(0, 1, 0)), 0), V4(0, 1, 0, 0), V4(-ahead, 0), V4(liner.position, 1))
        }
        batches = []
        try add(shapes.vehicle, slot: 0, vehicles.map(\.pose)) { index in
            let item = vehicles[index]
            return (V4(item.size, 1), V4(item.vehicle.rawValue, Float(item.number), 0, 0))
        }
        try add(shapes.glider, slot: 1, wings) { (V4(11.2, 1, 1, 0), V4(Self.gliderKind, Float($0), 0, 0)) }
        try add(shapes.liner, slot: 2, planes) { _ in (V4(1, 1, 1, 0), V4(Self.linerKind, 0, 0, 0)) }
        lamps = try upload(state.movingLights(weather))
        puffs = try upload(state.vapours.puffs(weather, traffic: state.traffic))
    }

    private func add(_ mesh: IndexedMesh, slot: Int, _ now: [Matrix], _ look: (Int) -> (V4, V4)) throws {
        let last = poses[slot]
        poses[slot] = now
        let bodies = now.indices.map { index -> Body in
            // Whatever has just come into the world has no motion yet.
            let known = last.count == now.count && distance(last[index].columns.3, now[index].columns.3) < 20
            let (size, kind) = look(index)
            return Body(now: now[index], before: known ? last[index] : now[index], size: size, look: kind)
        }
        if let (buffer, count) = try upload(bodies) {
            batches.append(Batch(mesh: mesh, bodies: buffer, count: count))
        }
    }

    private func sees(_ frame: Frame, _ block: Block) -> Bool {
        let offset = block.middle - simd_make_float3(frame.eye)
        let ahead = dot(offset, normalize(simd_make_float3(frame.forward)))
        guard ahead > -block.reach else { return false }
        // Half the diagonal of the view bounds the angle to its corners.
        let half = max(length(simd_make_float3(frame.right)), length(simd_make_float3(frame.up)))
        let aside = sqrt(max(0, length_squared(offset) - ahead * ahead))
        return aside < max(0, ahead) * half * 1.2 + block.reach * (1 + half)
    }

    private func bind(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, terrain: TerrainRenderer, shadows: ShadowMaps
    ) {
        encoder.setCullMode(.none)
        encoder.set(terrain.survey, at: 2)
        encoder.set(life, at: 4)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        encoder.setVertexTextures([terrain.basin, terrain.shore, sky.air, terrain.ridges, terrain.falls])
        encoder.setFragmentTextures([
            sky.sky, sky.air, terrain.ridges, terrain.basin, sky.clouds.volume, sky.clouds.older,
            sky.clouds.newer, shadows.map,
        ])
    }

    /// Everything solid. The caller has set the frame and a depth state that writes.
    func drawSolids(
        _ encoder: MTLRenderCommandEncoder, _ frame: Frame, sky: SkyLight, terrain: TerrainRenderer,
        shadows: ShadowMaps
    ) {
        bind(encoder, sky: sky, terrain: terrain, shadows: shadows)
        encoder.setRenderPipelineState(paintHouse)
        for block in blocks where sees(frame, block) {
            let offset = block.houses.lowerBound * Self.houseFloats * 4
            encoder.setVertexBuffer(houses, offset: offset, index: 5)
            encoder.setFragmentBuffer(houses, offset: offset, index: 5)
            shapes.house.draw(encoder, instances: block.houses.count)
        }
        encoder.setRenderPipelineState(paintBody)
        for batch in batches {
            encoder.setVertexBuffer(batch.bodies, offset: 0, index: 5)
            batch.mesh.draw(encoder, instances: batch.count)
        }
        farmland.drawSolids(encoder)
        crestTrees.draw(encoder, frame, terrain: terrain)
    }

    /// Lights, vapours and lightning, laid over the finished sky.
    func drawAir(
        _ encoder: MTLRenderCommandEncoder, _ frame: Frame, sky: SkyLight, terrain: TerrainRenderer,
        shadows: ShadowMaps, mirror: Bool
    ) {
        bind(encoder, sky: sky, terrain: terrain, shadows: shadows)
        encoder.setDepthStencilState(covered)
        if !mirror {
            drawHomes(encoder, frame, paintShade)
            farmland.drawShade(encoder)
        }
        if !liners.isEmpty {
            encoder.setRenderPipelineState(paintTrail)
            encoder.setVertexBytes(liners, length: liners.count * 32, index: 1)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: Self.trailVertices, instanceCount: liners.count)
        }
        func quads(_ pipeline: MTLRenderPipelineState, _ list: (buffer: MTLBuffer, count: Int)?) {
            guard let list else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(list.buffer, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: list.count)
        }
        quads(paintPuff, puffs)
        if life.lights.w > 0.001 {
            encoder.setRenderPipelineState(paintFlash)
            // Bright in the sky, and a faint veil of it over the land in front.
            for (state, share) in [(covered, Float(1)), (everywhere, 0.06)] {
                encoder.setDepthStencilState(state)
                encoder.set(share, at: 5)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encoder.setDepthStencilState(covered)
        }
        if life.lights.x > 0 { quads(paintLamp, (streetLamps, streetLampCount)) }
        quads(paintLamp, lamps)
        if life.lights.y > 0.001 { drawHomes(encoder, frame, paintHome) }
    }

    /// Four corners for each house in view.
    private func drawHomes(_ encoder: MTLRenderCommandEncoder, _ frame: Frame, _ pipeline: MTLRenderPipelineState)
    {
        encoder.setRenderPipelineState(pipeline)
        for block in blocks where sees(frame, block) {
            let offset = block.houses.lowerBound * Self.houseFloats * 4
            encoder.setVertexBuffer(houses, offset: offset, index: 5)
            encoder.setFragmentBuffer(houses, offset: offset, index: 5)
            encoder.drawPrimitives(
                type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: block.houses.count)
        }
    }
}
