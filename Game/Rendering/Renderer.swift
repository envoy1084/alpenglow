import EngineCore
import EngineMetal
import Foundation
import Metal
import QuartzCore
import simd

final class Renderer {
    let device: MTLDevice
    private let frames: FrameQueue
    private let sky: SkyLight
    private let terrain: TerrainRenderer
    private var water: WaterRenderer
    private let library: MTLLibrary
    private var shadows: ShadowMaps
    private let lens: LensStage
    private let temporal: TemporalImage
    private let models: ModelRenderer
    private let forest: ForestRenderer
    private let farShore: FarShore
    private let craft: CraftView
    private let person: PersonRenderer
    private let crowd: CrowdRenderer
    private let settlement: Settlement
    let boathouse: BoathouseRenderer
    private let wildlife: WildlifeRenderer
    private let motes: MoteRenderer
    private let lantern: LanternRenderer
    private let bokeh: Bokeh
    private let depths: DepthsRenderer
    private var contact = WaterContact()
    private var film = LensFilm()
    private let mist: MistRenderer
    private let near: NearLight
    private let scatter: ScatterRenderer
    private let streams: StreamRenderer
    private let fleet: Fleet
    private let backdrop: MTLRenderPipelineState
    private let solid, still: MTLDepthStencilState
    let governor: ResolutionGovernor
    private(set) var quality: GraphicsQuality
    var finish = Finish()
    /// Gets the next frame as well.
    var copy: PictureCopy?
    /// Least seconds between two frames, for rates that do not divide the display's.
    var framePause: Double = 0
    var canSmooth: Bool { smoother != nil }
    /// The clouds have no picture yet at their new size.
    private var repaints = false
    private var schedule = FrameSchedule()
    /// Nil where macOS or the GPU cannot make pictures between frames.
    let smoother: PictureInterpolating?
    private var color, motion, depth, mirror, mirrorMotion, mirrorDepth: MTLTexture?
    private var sceneGround: [MTLTexture] = []
    private var mirrorGround: [MTLTexture] = []
    private var last: (matrix: Matrix, eye: V3, shot: Int, time: Float)?
    private var count: Float = 0

    init(
        _ device: MTLDevice, resources: URL, lake: LakeSurvey, farShore farShoreLife: FarShoreLife,
        output: MTLPixelFormat, scale: Float? = nil, quality: GraphicsQuality = GraphicsQuality()
    ) throws {
        self.device = device
        self.quality = quality
        library = try device.makeLibrary(URL: resources.appendingPathComponent("Alpenglow.metallib"))
        guard let setup = device.makeCommandQueue() else { throw MetalFailure.allocation("setup queue") }
        frames = try FrameQueue(device: device)
        sky = try SkyLight(device, library, cloudWidth: quality.cloudWidth)
        terrain = try TerrainRenderer(
            device, library, lake: lake, assets: lake.folder.deletingLastPathComponent(), queue: setup)
        water = try WaterRenderer(
            device, library,
            hull: HullField(
                device, lake.folder.deletingLastPathComponent().appendingPathComponent("Models/Kayak.field")),
            cells: quality.waterCells, grids: quality.waterGrids)
        shadows = try ShadowMaps(device, library, texels: quality.shadowTexels)
        lens = try LensStage(device, library, output: output)
        temporal = TemporalImage(device)
        models = try ModelRenderer(device, library, assets: lake.folder.deletingLastPathComponent())
        craft = try CraftView(models)
        forest = try ForestRenderer(
            device, library, forest: Forest(assets: lake.folder.deletingLastPathComponent()), queue: setup)
        farShore = try FarShore(
            device, library, life: farShoreLife, lake: lake, assets: lake.folder.deletingLastPathComponent())
        mist = try MistRenderer(library)
        near = try NearLight(device, library)
        scatter = try ScatterRenderer(device, library, assets: lake.folder.deletingLastPathComponent())
        streams = try StreamRenderer(device, library, assets: lake.folder.deletingLastPathComponent())
        person = try PersonRenderer(device, library, assets: lake.folder.deletingLastPathComponent())
        crowd = try CrowdRenderer(
            device, library, models,
            file: CrowdFile(lake.folder.deletingLastPathComponent().appendingPathComponent("Models/People.crowd")))
        boathouse = try BoathouseRenderer(
            device, library, models: models, assets: lake.folder.deletingLastPathComponent())
        settlement = try Settlement(models, assets: lake.folder.deletingLastPathComponent())
        motes = try MoteRenderer(library)
        wildlife = try WildlifeRenderer(
            device, library, assets: lake.folder.deletingLastPathComponent(), copies: frames.capacity)
        lantern = try LanternRenderer(device, library)
        bokeh = try Bokeh(library)
        if #available(macOS 26, *), MotionSmoother.isSupported(device) {
            smoother = try MotionSmoother(library)
        } else {
            smoother = nil
        }
        depths = try DepthsRenderer(device, library)
        fleet = try Fleet(models)
        backdrop = try library.pipeline("fullscreen", "drawSky") {
            $0.colorAttachments.addSceneTargets()
        }
        solid = try device.depthTest(write: true)
        still = try device.depthTest(write: false)
        governor = ResolutionGovernor(fixed: scale)
    }

    /// Takes effect with the next frame.
    func adopt(_ quality: GraphicsQuality) throws {
        guard quality != self.quality else { return }
        if quality.shadowTexels != self.quality.shadowTexels {
            shadows = try ShadowMaps(device, library, texels: quality.shadowTexels)
        }
        if quality.mirrorShare != self.quality.mirrorShare { color = nil }
        if quality.waterCells != self.quality.waterCells { try water.remesh(device, cells: quality.waterCells) }
        if quality.cloudWidth != self.quality.cloudWidth {
            try sky.clouds.resize(device, width: quality.cloudWidth)
            repaints = true
        }
        let regrids = quality.waterGrids != self.quality.waterGrids
        self.quality = quality
        if regrids { water = try stillWater() }
    }

    /// Leaves nothing of what was drawn before: no wake, drops on the lens or last picture to build on.
    func forget() throws {
        water = try stillWater()
        contact = WaterContact()
        film = LensFilm()
        last = nil
    }

    private func stillWater() throws -> WaterRenderer {
        try WaterRenderer(
            device, library, hull: water.hull, cells: quality.waterCells, grids: quality.waterGrids)
    }

    /// From where the mirror was last drawn.
    private var pictured: (clip: Matrix, eye: V3, jitter: V4)?

    private func allocate(_ width: Int, _ height: Int) throws {
        guard color?.width != width || color?.height != height else { return }
        color = try device.renderTarget(.rgba16Float, width, height, label: "Scene")
        motion = try device.renderTarget(.rg16Float, width, height, label: "Motion")
        depth = try device.renderTarget(.depth32Float, width, height, label: "Depth")
        let (wide, high) = (Int(Float(width) * quality.mirrorShare), Int(Float(height) * quality.mirrorShare))
        mirror = try device.renderTarget(.rgba16Float, wide, high, label: "Mirror", mipmaps: true)
        mirrorMotion = try device.renderTarget(
            .rg16Float, wide, high, label: "Mirror motion", transient: true)
        mirrorDepth = try device.renderTarget(.depth32Float, wide, high, label: "Mirror depth")
        func ground(_ width: Int, _ height: Int) throws -> [MTLTexture] {
            try MTLRenderPipelineColorAttachmentDescriptorArray.groundFormats.map {
                try device.renderTarget($0, width, height, label: "Ground place", transient: true)
            }
        }
        (sceneGround, mirrorGround) = (try ground(width, height), try ground(wide, high))
        try near.prepare(device, width: width, height: height)
        pictured = nil
    }

    private func compose(_ scene: Scene, dt: Float, elapsed: Float, width: Int, height: Int, output: MTLTexture)
        throws -> Frame
    {
        let resized = try temporal.prepare(
            width: width, height: height, output: output, rebuiltWidth: quality.rebuiltWidth)
        let eye = scene.eye
        let aspect = Float(width) / Float(height)
        let jitter = temporal.jitter(width: width, height: height)
        let turned = view(.zero, eye.forward, eye.up)
        let offset = translation([-2 * eye.shift.x / aspect, -2 * eye.shift.y, 0])
        let matrix = offset * Lens.projection(fov: eye.fov, aspect: aspect) * turned
        let half = tan(eye.fov * .pi / 360)
        let axes = turned.transpose
        count += 1
        var frame = Frame()
        frame.clip = translation([jitter.x, jitter.y, 0]) * matrix
        if let last, !resized, last.shot == eye.shot, scene.time - last.time < 0.2 {
            frame.previous = last.matrix * translation(eye.position - last.eye)
            frame.forward.w = 1
            let shutter: Float = eye.naked ? 1.0 / 1400 : 1.0 / 640
            frame.jitter.z = scene.time > last.time ? min(1, shutter / (scene.time - last.time)) : 0
        }
        last = (matrix, eye.position, eye.shot, scene.time)
        frame.eye = V4(eye.position, scene.time)
        frame.right = V4(simd_make_float3(axes.columns.0) * half * aspect, scene.weather.exposure)
        frame.up = V4(simd_make_float3(axes.columns.1) * half, 2 * half / Float(height))
        frame.forward = V4(-simd_make_float3(axes.columns.2), frame.forward.w)
        frame.forward += (frame.right * (2 * eye.shift.x / aspect) + frame.up * (2 * eye.shift.y)) * V4(1, 1, 1, 0)
        frame.size = V4(Float(width), Float(height), 1 / Float(width), 1 / Float(height))
        frame.jitter = V4(jitter.x, jitter.y, frame.jitter.z, count)
        let weather = scene.weather
        // Only a dunking leaves water before the paddler's own eyes.
        frame.sun = V4(weather.light, eye.naked ? max(0, film.wet * 2 - 1) : film.wet)
        let low = weather.sunlight
        frame.sunlight = V4(low * weather.beam, weather.lightPower)
        frame.night = V4(weather.night, weather.hour * .pi / 12, scene.airPath.x, scene.airPath.y)
        frame.day = V4(weather.sun, elapsed)
        frame.high = V4(weather.sunlight(above: 3) / simd_max(low, V3(repeating: 1e-6)), 1)
        frame.veil = V4(weather.valleyHaze, weather.secondGlow, weather.closed, weather.cloudBase)
        let wind = weather.windDirection
        frame.wind = V4(wind.x, wind.y, weather.windSpeed, 4000 + scene.time * 3)
        frame.air = V4(weather.dust, weather.clouds, 0, weather.rain)
        frame.wake = V4(scene.kayak.position.x, scene.kayak.position.z, WakeField.width, dt)
        let wash = scene.steamer.wash
        frame.steamer = V4(wash.stem.x, wash.stem.y, wash.ahead.x, wash.ahead.y)
        let reach = Self.mirrorReach(frame, half: half)
        frame.sunUp.w = weather.mist
        frame.wash = V4(wash.speed, wash.bend, reach.height, reach.shift)
        return frame
    }

    /// How to squeeze the mirror's picture so that it runs from just above the horizon down to the image of what
    /// stands fifty degrees up. Waves near the boat reflect far above the top of the screen.
    private static func mirrorReach(_ frame: Frame, half: Float) -> (height: Float, shift: Float) {
        guard frame.up.y > 0.1 * half else { return (1, 0) }
        let horizon = (abs(frame.right.y) - frame.forward.y) / frame.up.y
        let top = min(1, max(horizon + 0.25, -0.8))
        let steep = min(asin(frame.forward.y) + 50 * .pi / 180, 75 * .pi / 180)
        let bottom = min(-1, max(-2.6, -tan(max(0, steep)) / half))
        let height = 2 / (top - bottom)
        return (height, -(top + bottom) / 2 * height)
    }

    /// `dt` moves the water and `elapsed` the light meter, which keeps running while the world stands still.
    /// `middle` also gets the picture halfway from the last frame to this one, if the quality asks for it and this Mac
    /// can make it.
    func draw(
        _ scene: Scene, dt: Float, elapsed: Float? = nil, output: MTLTexture, drawable: CAMetalDrawable? = nil,
        whole: Bool = false, middle: MTLTexture? = nil
    ) throws -> MTLCommandBuffer {
        let whole = whole || repaints
        repaints = false
        governor.update(within: quality.leastScale...quality.mostScale)
        let width = Int(Float(output.width) * governor.fraction / 2) * 2
        let height = Int(Float(output.height) * governor.fraction / 2) * 2
        try allocate(width, height)
        guard let color, let motion, let depth, let mirror, let mirrorMotion, let mirrorDepth else {
            throw MetalFailure.allocation("scene targets")
        }
        if let reading = water.wake.reading() { scene.hear(reading, over: dt) }
        contact.update(
            dt, scene.kayak, scene.swell, scene.body,
            others: scene.wildlife.pushes + scene.crowd.pushes(near: scene.kayak.position))
        let opening = BoathouseOpening(eye: scene.eye.position, doors: scene.boathouse.doors)
        film.update(
            dt, eye: scene.eye.position, scene.swell, contact, rain: opening == nil ? scene.weather.rain : 0)
        var frame = try compose(
            scene, dt: dt, elapsed: elapsed ?? dt, width: width, height: height, output: output)
        schedule.begin(
            frame, number: Int(count), anew: frame.forward.w == 0 || pictured == nil, whole: whole,
            quality: quality)
        let mirrors = schedule.mirrors
        try boathouse.prepare(scene, frame: frame)
        opening?.expose(&frame)
        forest.opening = opening
        streams.opening = opening
        wildlife.opening = opening
        sky.clouds.prepare(&frame, cirrus: scene.weather.cirrus, whole: schedule.whole)
        let views = shadows.prepare(
            &frame, eye: scene.eye.position, forward: scene.eye.forward, focus: scene.kayak.position, &schedule)
        let shift = translation([frame.jitter.x, frame.jitter.y, 0])
        let fit =
            shift
            * Matrix([1, 0, 0, 0], [0, frame.wash.z, 0, 0], [0, 0, 1, 0], [0, frame.wash.w, 0, 1])
            * shift.inverse
        if mirrors { pictured = (fit * frame.clip, scene.eye.position, frame.jitter) }
        if let pictured {
            let late = frame.jitter - pictured.jitter
            frame.mirror =
                translation([late.x, late.y, 0]) * pictured.clip * translation(scene.eye.position - pictured.eye)
        }
        // Lamps on board come on while the sun goes down.
        let dusk = min(1, max(0, (0.06 - scene.weather.sun.y) / 0.10))
        person.clothes = scene.kayak.outfit
        person.hour = scene.weather.hour
        near.isOn = quality.nearLight
        let craftObjects = craft.objects(
            scene.kayak, held: scene.body.paddle, deck: contact.deck, eye: scene.eye.position, dusk: dusk,
            moved: frame.forward.w > 0)
        let ashore =
            scene.boathouse.tied
            ? craft.ashore(scene.kayak, eye: scene.eye.position, dusk: dusk) : []
        frame.boat = craftObjects[0].now.inverse
        let sides = ViewSides(frame.clip)
        let objects =
            try craftObjects + ashore
            + settlement.objects(
                eye: scene.eye.position, sides: sides, lamp: scene.warning.lamp(scene.time),
                detail: quality.buildingReach)
            + fleet.objects(scene, sides: sides, moved: frame.forward.w > 0, detail: quality.buildingReach)
            + crowd.boats(scene.crowd, eye: scene.eye.position, moved: frame.forward.w > 0)
        crowd.pose(scene.crowd, eye: scene.eye, moved: frame.forward.w > 0)
        lantern.prepare(
            scene.lantern, swell: scene.swell, eye: scene.eye.position, time: scene.time,
            weather: scene.weather, moved: frame.forward.w > 0)
        person.pose(
            scene.body, boat: craftObjects[0], time: scene.time, fov: scene.eye.fov,
            seated: scene.kayak.crew == .aboard, moved: frame.forward.w > 0)
        let manned = !scene.kayak.unmanned
        frame.lens.x = person.inside ? 0.4 : 0
        try farShore.prepare(scene.farShore, scene.weather, eye: scene.eye.position)
        let command = try frames.submit(presenting: drawable, noSoonerThan: framePause) { command, slot in
            try boathouse.relief(command)
            try wildlife.prepare(scene.wildlife.creatures, frame: frame, index: slot)
            var below = frame
            let turn = Matrix([1, 0, 0, 0], [0, -1, 0, 0], [0, 0, 1, 0], [0, -2 * scene.eye.position.y, 0, 1])
            below.clip = fit * frame.clip * turn
            below.air.z = 1
            below.lens.x = 0
            // What the vertices need comes first, so the GPU can raise them while it works on sky and water.
            try terrain.update(command, frame, &schedule)
            try sky.clouds.shade(command, frame, over: terrain.ridgeShade, schedule)
            try scatter.update(
                command, frame, terrain: terrain, craft: craftObjects, reach: quality.groundReach,
                mirror: mirrors ? below.clip : nil, shadows: views, redrawn: shadows.redraws)
            try forest.find(
                command, frame, mirror: mirrors ? below : nil, shadows: views, redrawn: shadows.redraws,
                ridges: terrain.ridges, quality: quality)
            try sky.update(command, frame, schedule)
            try sky.fillAir(command, frame, terrain: terrain)
            try water.update(
                command, frame, swell: scene.swell, hull: craft.hull(scene.kayak), contact: contact,
                solids: scene.moorings.standing(near: scene.kayak.position, within: 10), terrain: terrain,
                sprayShare: quality.sprayShare, outfit: scene.kayak.outfit)

            try shadows.draw(command, frame, views: views) { encoder, index in
                boathouse.castShadows(encoder, view: views[index])
                models.castShadows(encoder, objects, view: views[index])
                if index < 2 {
                    wildlife.castShadows(encoder)
                    if manned { person.castShadows(encoder) }
                }
                crowd.castShadows(encoder)
                forest.castShadows(encoder, index)
                scatter.castShadows(encoder, index)
            }

            try command.render("Scene", color: color, depth: depth, secondary: motion, notes: sceneGround) {
                encoder in
                try solids(encoder, frame, objects, mirror: false, paddler: manned)
                backdrop(encoder, frame: frame)
                farShore.drawAir(encoder, frame, sky: sky, terrain: terrain, shadows: shadows, mirror: false)
            }
            try forest.depths.capture(command, depth: depth)
            try water.copyScene(command, color: color, depth: depth)
            // Only the lake needs it, so its vertices can be raised while the GPU paints the scene.
            if mirrors {
                try command.render(
                    "Mirror", color: mirror, depth: mirrorDepth, secondary: mirrorMotion, notes: mirrorGround
                ) { encoder in
                    let shown =
                        manned
                        && PaddlerImage.isSeen(
                            scene.body, boat: craftObjects[0].now, in: ViewSides(below.clip))
                    try solids(encoder, below, objects, mirror: true, paddler: shown)
                    var upright = frame
                    upright.air.z = 1
                    backdrop(encoder, frame: upright)
                    encoder.set(below, at: 0)
                    farShore.drawAir(encoder, below, sky: sky, terrain: terrain, shadows: shadows, mirror: true)
                }
                try command.mipmaps(mirror)
            }
            try command.render(
                "Lake", color: color, depth: depth, secondary: motion, notes: water.places, keeping: true
            ) { encoder in
                encoder.setDepthStencilState(solid)
                encoder.set(frame, at: 0)
                boathouse.bind(encoder)
                water.draw(
                    encoder, frame, sky: sky, shadows: shadows, terrain: terrain, mirror: mirror,
                    mirrorDepth: mirrorDepth)
                lantern.drawHalo(encoder)
            }
            try streams.drawSpray(
                command, frame, over: color, depth: depth, bed: water.bed, sky: sky, shadows: shadows,
                ridges: terrain.ridges)
            try depths.draw(
                command, frame, color: color, depth: depth, water: water, sky: sky, shadows: shadows,
                ridges: terrain.ridges)
            try near.gather(command, frame, color: color, depth: depth, motion: motion)
            try water.markSurface(command, depth: depth)
            try mist.layMist(
                command, frame, over: color, depth: depth, sky: sky,
                ridges: terrain.ridges)
            temporal.resolve(
                command, color: color, depth: depth, motion: motion, restless: water.restless,
                fresh: frame.forward.w == 0)
            guard let resolved = temporal.resolved else { throw MetalFailure.encoding("temporal upscaler") }
            if manned {
                try water.spray.draw(
                    command, frame, over: resolved, depth: depth, sky: sky, shadows: shadows,
                    ridges: terrain.ridges)
            }
            try motes.draw(
                command, frame, swarms: opening?.swarms(scene.wildlife.swarms) ?? scene.wildlife.swarms,
                over: resolved, depth: depth, sky: sky,
                shadows: shadows, ridges: terrain.ridges)
            var between: MTLTexture?
            if quality.isMotionSmoothed, middle != nil, let smoother, let scaler = temporal.scaler {
                let halfway = try smoother.middle(
                    command, of: resolved, scaler, eye: scene.eye, passed: dt, isCut: frame.forward.w == 0)
                // Rain is too fast to follow from one frame to the next, so it falls anew at its own moment.
                var moment = frame
                moment.eye.w -= dt / 2
                try mist.drawRain(command, moment, over: halfway, depth: depth, sky: sky, boathouse: boathouse)
                between = halfway
            }
            try mist.drawRain(command, frame, over: resolved, depth: depth, sky: sky, boathouse: boathouse)
            let focused = try bokeh.apply(
                command, scene: resolved, depth: depth, lens: scene.optics, fov: scene.eye.fov)
            try lens.measure(command, frame, scene: focused, skylight: sky.ambient, ridges: terrain.ridges)
            try lens.develop(
                command, frame, scene: focused, grade: scene.grade, finish: finish, motion: motion, output: output)
            if let between, let middle {
                let seen = try bokeh.apply(
                    command, scene: between, depth: depth, lens: scene.optics, fov: scene.eye.fov)
                try lens.develop(
                    command, frame, scene: seen, grade: scene.grade, finish: finish, motion: motion, output: middle
                )
            }
            copy?.encode(command, from: output)
            copy = nil
            governor.watch(command)
        }
        return command
    }

    private func solids(
        _ encoder: MTLRenderCommandEncoder, _ frame: Frame, _ objects: [ModelRenderer.Placed], mirror: Bool,
        paddler: Bool
    ) throws {
        encoder.setDepthStencilState(solid)
        encoder.set(frame, at: 0)
        encoder.setFragmentTexture(water.caustics.map, index: CausticMap.slot)
        near.bind(encoder)
        // Whole surfaces first: the GPU shades only the nearest of them. Leaves have holes, so each layer of them
        // costs its shading, unless something in front is there already. The ground takes long to shade, so it only
        // marks where it is, and what stays in sight is painted last.
        boathouse.draw(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges, mirror: mirror)
        models.draw(
            encoder, objects, sky: sky, shadows: shadows, ridges: terrain.ridges, view: frame.clip,
            far: mirror)
        if paddler {
            person.draw(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges, mirror: mirror)
        }
        terrain.place(
            encoder, frame, mirror: mirror, pixel: mirror ? frame.up.w / quality.mirrorShare : frame.up.w)
        forest.draw(encoder, frame, sky: sky, shadows: shadows, ridges: terrain.ridges, mirror: mirror)
        scatter.draw(encoder, mirror ? .mirror : .seen, terrain: terrain, sky: sky, shadows: shadows)
        wildlife.draw(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges, mirror: mirror)
        lantern.draw(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges)
        farShore.drawSolids(encoder, frame, sky: sky, terrain: terrain, shadows: shadows)
        crowd.draw(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges)
        near.bind(encoder)
        terrain.paint(encoder, sky: sky, shadows: shadows)
        forest.paint(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges)
        // Water thin enough to show its bed is blended over what is painted by now.
        encoder.setDepthStencilState(solid)
        streams.draw(encoder, sky: sky, shadows: shadows, terrain: terrain)
    }

    /// Sky fills whatever nothing else covered.
    private func backdrop(_ encoder: MTLRenderCommandEncoder, frame: Frame) {
        encoder.setRenderPipelineState(backdrop)
        encoder.setDepthStencilState(still)
        encoder.set(frame, at: 0)
        encoder.setFragmentTextures([sky.blue, sky.clouds.older, sky.clouds.newer])
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
