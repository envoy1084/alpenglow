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
    private let lead: LeadView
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
    private let litAir: LitAir
    private let woodLight: WoodLight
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
    /// For stills: nothing is left to settle in the frames after a cut.
    var isForStills: Bool {
        get { sky.paintsFinely }
        set { sky.paintsFinely = newValue }
    }
    var canSmooth: Bool { smoother != nil }
    /// The clouds have no picture yet at their new size.
    private var repaints = false
    private var schedule = FrameSchedule()
    /// Nil where macOS or the GPU cannot make pictures between frames.
    let smoother: PictureInterpolating?
    private var targets = SizedPictures<SceneTargets>()
    private var pictured: MirrorPicture?
    private var last: (matrix: Matrix, eye: V3, shot: Int, time: Float, size: V4)?
    private var count: Float = 0

    /// `passed` gets the share that is done, after each part.
    init(
        _ device: MTLDevice, resources: URL, lake: LakeSurvey, farShore farShoreLife: FarShoreLife,
        output: MTLPixelFormat, scale: Float? = nil, quality: GraphicsQuality = GraphicsQuality(),
        passed: (Double) -> Void = { _ in }
    ) throws {
        self.device = device
        self.quality = quality
        let library = try device.makeLibrary(URL: resources.appendingPathComponent("Alpenglow.metallib"))
        self.library = library
        let assets = lake.folder.deletingLastPathComponent()
        guard let setup = device.makeCommandQueue() else { throw MetalFailure.allocation("setup queue") }
        let frames = try FrameQueue(device: device)
        self.frames = frames
        // These need nothing but the device, so they load side by side.
        let plants = LoadingPart { try ScatterRenderer(device, library, assets: assets) }
        let animals = LoadingPart {
            try WildlifeRenderer(device, library, assets: assets, copies: frames.capacity)
        }
        let bank = LoadingPart { try FarShore(device, library, life: farShoreLife, lake: lake, assets: assets) }
        let people = LoadingPart {
            let skins = try PersonSkins(device, library, assets: assets)
            return try ["Paddler", "Lena"].map {
                try PersonRenderer(device, skins, model: assets.appendingPathComponent("Models/\($0).person"))
            }
        }
        sky = try SkyLight(device, library, cloudWidth: quality.cloudWidth)
        terrain = try TerrainRenderer(device, library, lake: lake, assets: assets, queue: setup)
        passed(0.2)
        water = try WaterRenderer(
            device, library, hull: HullField(device, assets.appendingPathComponent("Models/Kayak.field")),
            cells: quality.waterCells, grids: quality.waterGrids)
        shadows = try ShadowMaps(device, library, texels: quality.shadowTexels)
        lens = try LensStage(device, library, output: output)
        temporal = TemporalImage(device)
        passed(0.3)
        models = try ModelRenderer(device, library, assets: assets)
        craft = try CraftView(models)
        passed(0.45)
        forest = try ForestRenderer(
            device, library, forest: Forest(assets: assets), terrain: terrain, queue: setup)
        passed(0.7)
        mist = try MistRenderer(library)
        litAir = try LitAir(library)
        woodLight = try WoodLight(device, assets: assets)
        near = try NearLight(device, library)
        streams = try StreamRenderer(device, library, assets: assets)
        crowd = try CrowdRenderer(
            device, library, models, file: CrowdFile(assets.appendingPathComponent("Models/People.crowd")))
        boathouse = try BoathouseRenderer(device, library, models: models, assets: assets)
        settlement = try Settlement(models, assets: assets)
        fleet = try Fleet(models)
        passed(0.85)
        scatter = try plants.value()
        wildlife = try animals.value()
        farShore = try bank.value()
        let persons = try people.value()
        person = persons[0]
        lead = LeadView(CraftView(like: craft), persons[1])
        passed(0.95)
        motes = try MoteRenderer(library)
        lantern = try LanternRenderer(device, library)
        bokeh = try Bokeh(library)
        if #available(macOS 26, *), MotionSmoother.isSupported(device) {
            smoother = try MotionSmoother(library)
        } else {
            smoother = nil
        }
        depths = try DepthsRenderer(device, library)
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
        if quality.mirrorShare != self.quality.mirrorShare {
            targets.forget()
            pictured = nil
        }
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

    /// 1 in the boathouse, where the camera opens up for lamplight and not for the sky. Follows as an eye does.
    private var roof: Float = 0

    private func stillWater() throws -> WaterRenderer {
        try WaterRenderer(
            device, library, hull: water.hull, cells: quality.waterCells, grids: quality.waterGrids)
    }

    /// Pixels of a share of the picture. Even, since some work is done at half the size.
    private static func size(_ share: Float, of output: MTLTexture) -> SIMD2<Int> {
        SIMD2(Int(Float(output.width) * share / 2) * 2, Int(Float(output.height) * share / 2) * 2)
    }

    private func compose(_ scene: Scene, dt: Float, elapsed: Float, width: Int, height: Int, output: MTLTexture)
        throws -> Frame
    {
        let isNew = try temporal.prepare(
            largest: Self.size(max(governor.fixed ?? 0, quality.drawn.upperBound), of: output), output: output,
            rebuiltWidth: quality.rebuiltWidth)
        let eye = scene.eye
        // The display's shape. The drawn size is rounded, and a view that followed it would jump with the share.
        let aspect = Float(output.width) / Float(output.height)
        let jitter = temporal.jitter(width: width, height: height)
        let turned = view(.zero, eye.forward, eye.up)
        let offset = translation([-2 * eye.shift.x / aspect, -2 * eye.shift.y, 0])
        let matrix = offset * Lens.projection(fov: eye.fov, aspect: aspect) * turned
        let half = tan(eye.fov * .pi / 360)
        let axes = turned.transpose
        count += 1
        var frame = Frame()
        frame.clip = translation([jitter.x, jitter.y, 0]) * matrix
        if let last, !isNew, last.shot == eye.shot, scene.time - last.time < 0.2 {
            frame.previous = last.matrix * translation(eye.position - last.eye)
            frame.forward.w = 1
            frame.lens = last.size
            let shutter = eye.naked ? finish.blur / 120 : min(1, 2 * finish.blur) / 640
            frame.jitter.z = scene.time > last.time ? min(1, shutter / (scene.time - last.time)) : 0
        }
        last = (matrix, eye.position, eye.shot, scene.time, V4(0, Float(width), Float(height), 0))
        frame.eye = V4(eye.position, scene.time)
        frame.year = V4(scene.weather.autumn, scene.weather.spring, scene.weather.melt, scene.runoff)
        frame.right = V4(
            simd_make_float3(axes.columns.0) * half * aspect,
            scene.weather.indoorExposure * roof + scene.weather.exposure * (1 - roof))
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
        if let squall = scene.squall {
            let boat = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
            frame.squall = V4(dot(boat, wind) - squall.away, squall.strength, 0, 0)
        }
        frame.squall.z = contact.deck.soak ?? 0
        frame.squall.w = contact.deck.drips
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
        let opening = BoathouseOpening(eye: scene.eye.position, doors: scene.boathouse.doors)
        let isInside = opening != nil
        let quality = isInside ? quality.indoors : quality
        roof += ((isInside ? 1 : 0) - roof) * (last == nil || whole ? 1 : 1 - exp(-dt * 1.5))
        governor.update(within: quality.drawn)
        let size = Self.size(governor.fraction, of: output)
        let (width, height) = (size.x, size.y)
        try targets.select(width, height) {
            try SceneTargets(device, width, height, mirrorShare: quality.mirrorShare)
        }
        guard let target = targets.last else { throw MetalFailure.allocation("scene targets") }
        let (color, motion, depth) = (target.color, target.motion, target.depth)
        if let reading = water.wake.reading() { scene.hear(reading, over: dt) }
        contact.update(
            dt, scene.kayak, scene.swell, scene.body,
            animals: scene.wildlife.pushes,
            others: scene.crowd.pushes(near: scene.kayak.position)
                + (scene.lead?.pushes ?? []) + scene.beacons.compactMap { $0.push(at: scene.time) },
            rain: isInside ? 0 : scene.weather.rain)
        film.update(
            dt, eye: scene.eye.position, naked: scene.eye.naked, scene.swell, contact,
            rain: opening == nil ? scene.weather.rain : 0)
        var frame = try compose(
            scene, dt: dt, elapsed: elapsed ?? dt, width: width, height: height, output: output)
        schedule.begin(
            frame, number: Int(count), anew: frame.forward.w == 0 || pictured == nil, whole: whole,
            quality: quality, relief: governor.relief)
        let mirrors = schedule.mirrors
        try boathouse.prepare(scene, frame: frame)
        opening?.expose(&frame)
        forest.opening = opening
        streams.opening = opening
        terrain.opening = opening
        water.opening = opening
        wildlife.opening = opening
        sky.clouds.prepare(&frame, cirrus: scene.weather.cirrus, whole: schedule.whole)
        let views = shadows.prepare(
            &frame, eye: scene.eye.position, forward: scene.eye.forward, focus: scene.kayak.position, &schedule)
        let shift = translation([frame.jitter.x, frame.jitter.y, 0])
        let fit =
            shift
            * Matrix([1, 0, 0, 0], [0, frame.wash.z, 0, 0], [0, 0, 1, 0], [0, frame.wash.w, 0, 1])
            * shift.inverse
        let mirror =
            mirrors || pictured == nil
            ? MirrorPicture(
                clip: fit * frame.clip, eye: scene.eye.position, jitter: frame.jitter, color: target.mirror,
                depth: target.mirrorDepth) : pictured!
        pictured = mirror
        let late = frame.jitter - mirror.jitter
        frame.mirror =
            translation([late.x, late.y, 0]) * mirror.clip * translation(scene.eye.position - mirror.eye)
        // Lamps on board come on while the sun goes down.
        let dusk = min(1, max(0, (0.06 - scene.weather.sun.y) / 0.10))
        person.clothes = scene.kayak.outfit
        person.hour = scene.weather.hour
        near.rays = quality.nearLight
        let craftObjects = craft.objects(
            scene.kayak, held: scene.body.paddle, deck: contact.deck, eye: scene.eye.position, dusk: dusk,
            moved: frame.forward.w > 0)
        let ashore =
            scene.boathouse.tied
            ? craft.ashore(scene.kayak, eye: scene.eye.position, dusk: dusk) : []
        frame.boat = craftObjects[0].now.inverse
        let company = lead.prepare(scene, dusk: dusk, moved: frame.forward.w > 0)
        let sides = ViewSides(frame.clip, through: opening)
        let objects =
            try craftObjects + ashore + company
            + settlement.objects(
                eye: scene.eye.position, sides: sides, lamp: scene.warning.lamp(scene.time),
                detail: quality.buildingReach)
            + fleet.objects(scene, sides: sides, moved: frame.forward.w > 0, detail: quality.buildingReach)
            + crowd.boats(scene.crowd, eye: scene.eye.position, moved: frame.forward.w > 0)
        crowd.pose(scene.crowd, eye: scene.eye, moved: frame.forward.w > 0)
        lantern.prepare(
            scene.beacons, swell: scene.swell, eye: scene.eye.position, time: scene.time,
            weather: scene.weather, moved: frame.forward.w > 0)
        lantern.glow(round: craftObjects + ashore + company, weather: scene.weather)
        person.pose(
            scene.body, boat: craftObjects[0], time: scene.time, fov: scene.eye.fov,
            seated: scene.kayak.crew == .aboard, moved: frame.forward.w > 0)
        let manned = !scene.kayak.unmanned
        frame.lens.x = person.inside ? 0.4 : 0
        frame.lens.w = scene.eye.naked ? 1 : 0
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
                sprayShare: quality.sprayShare, outfit: scene.kayak.outfit,
                isTied: isInside && scene.boathouse.tied)

            try shadows.draw(command, frame, views: views) { encoder, index in
                boathouse.castShadows(encoder, view: views[index])
                models.castShadows(encoder, objects, view: views[index])
                if index < 2 {
                    wildlife.castShadows(encoder)
                    if manned { person.castShadows(encoder) }
                }
                lead.castShadows(encoder)
                crowd.castShadows(encoder)
                forest.castShadows(encoder, index)
                scatter.castShadows(encoder, index)
                terrain.cliff.draw(encoder, frame, shadow: views[index])
            }

            try command.render("Scene", color: color, depth: depth, secondary: motion, notes: target.ground) {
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
                    "Mirror", color: mirror.color, depth: mirror.depth, secondary: target.mirrorMotion,
                    notes: target.mirrorGround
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
                try command.mipmaps(mirror.color)
            }
            try command.render(
                "Lake", color: color, depth: depth, secondary: motion, notes: water.places, keeping: true
            ) { encoder in
                encoder.setDepthStencilState(solid)
                encoder.set(frame, at: 0)
                boathouse.bind(encoder)
                water.lane = Lane(scene.lane, wind: scene.weather.windSpeed)
                water.draw(
                    encoder, frame, sky: sky, shadows: shadows, terrain: terrain, mirror: mirror.color,
                    mirrorDepth: mirror.depth)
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
            try litAir.draw(command, frame, over: color, depth: depth, sky: sky, terrain: terrain)
            try mist.layMist(
                command, frame, over: color, depth: depth, sky: sky,
                ridges: terrain.ridges, shadows: shadows)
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
            try lens.measure(
                command, frame, scene: focused, motion: motion, skylight: sky.ambient, ridges: terrain.ridges)
            try lens.develop(
                command, frame, scene: focused, grade: scene.grade, finish: finish, target: target,
                restless: water.restless, output: output)
            if let between, let middle {
                let seen = try bokeh.apply(
                    command, scene: between, depth: depth, lens: scene.optics, fov: scene.eye.fov)
                try lens.develop(
                    command, frame, scene: seen, grade: scene.grade, finish: finish, target: target,
                    restless: water.restless, output: middle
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
        woodLight.bind(encoder)
        // Whole surfaces first: the GPU shades only the nearest of them. Leaves have holes, so each layer of them
        // costs its shading, unless something in front is there already. The ground takes long to shade, so it only
        // marks where it is, and what stays in sight is painted last.
        boathouse.draw(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges, mirror: mirror)
        let pixel = mirror ? frame.up.w / quality.mirrorShare : frame.up.w
        models.draw(
            encoder, objects, sky: sky, shadows: shadows, ridges: terrain.ridges, view: frame.clip, pixel: pixel,
            far: mirror)
        let view = ViewSides(frame.clip)
        if paddler {
            person.draw(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges, view: view, mirror: mirror)
        }
        lead.draw(encoder, sky: sky, shadows: shadows, ridges: terrain.ridges, view: view, mirror: mirror)
        terrain.place(
            encoder, frame, mirror: mirror, pixel: pixel)
        forest.draw(encoder, frame, sky: sky, shadows: shadows, mirror: mirror)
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
