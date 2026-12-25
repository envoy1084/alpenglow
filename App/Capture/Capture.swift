import EngineCore
import EngineMetal
import Foundation
import Metal
import QuartzCore
import simd

/// Draws stills and measures frames without a window:
/// Alpenglow --capture out.png [--eye x,y,z --look x,y,z --fov 48 | --view 0] [--drive 1] [--after 4] [--hour 17.4] [--day 196]
/// [--weather clear|fair|breezy|mist|overcast|rain]
/// [--rain 0] [--shot crane, with --view 3] [--beside x,y,z --at x,y,z]
/// [--room main|table|boat|wall|doors|set|seat|bench] [--doors 0..1] [--lamps table=1,boat=0,wall=0,bench=0]
/// [--event leap --since 1.5] [--passes] [--script "drive=1:6 slide=1:0.8"] [--place x,z,heading] [--watch grebe --from 2,0.5,3]
/// [--size 3024x1964] [--frames 60] [--steady] [--times list.txt] [--set graphics.water=low]
/// `--scale .5` draws at that share of the size. `--scale .33-.5` moves it up and down between the two, a step every ten
/// frames. `--goal 60` asks for a new frame 60 times a second and, without a scale, leaves the share to the game.
/// `--smooth` draws 30 frames a second and also writes the frame before, `out.before.png`, and the generated picture
/// between the two, `out.middle.png`. A film gets all of them.
/// A film can move its camera, see CameraTravel. `--play "drive=1:6"` steers while it records, `--until 21.5` lets the
/// hours pass to that one, `--opens 1-5` opens the boathouse doors between two seconds. `--bits 12` sets its bit rate.
/// `--captures list.txt` loads the game once and draws every line of the list: "out.png --view 0 --after 4".
/// `--screens list.txt` does the same with screens: "out.png --screen main --row 2".
enum Capture {
    /// What the picture at hand was asked for with.
    private static var arguments = CommandLine.arguments

    static func value(_ name: String) -> String? {
        let all = arguments
        guard let index = all.firstIndex(of: "--" + name), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    static var isTimed: Bool { arguments.contains("--passes") }

    /// Frames follow each other as in the game, without waiting for each to finish, and the time from one to the
    /// next counts. Without it each frame has the GPU to itself, which hides what neighbours do side by side.
    static var isSteady: Bool { arguments.contains("--steady") }

    /// Every second picture is generated, as with smooth motion in the game.
    static var isSmooth: Bool { arguments.contains("--smooth") }

    static func vector(_ name: String) -> V3? {
        guard let parts = value(name)?.split(separator: ",").compactMap({ Float($0) }), parts.count == 3 else {
            return nil
        }
        return V3(parts[0], parts[1], parts[2])
    }

    /// A camera that rides beside the kayak: metres right, up and ahead of the cockpit, aimed at another such point.
    static func ride(_ scene: Scene) {
        guard let from = vector("beside") else { return }
        let kayak = value("watch") == "lead" ? scene.lead?.kayak ?? scene.kayak : scene.kayak
        let ahead = normalize(kayak.forward * V3(1, 0, 1))
        func place(_ p: V3) -> V3 {
            V3(kayak.position.x, 0, kayak.position.z) + V3(-ahead.z, 0, ahead.x) * p.x + V3(0, p.y, 0) + ahead
                * p.z
        }
        let eye = place(from)
        scene.fixedEye = Eye(
            position: eye, forward: normalize(place(vector("at") ?? .zero) - eye),
            fov: value("fov").flatMap(Float.init) ?? 48)
    }

    /// The share after some steps up and down between two.
    static func moved(_ step: Int, _ ends: [Float]) -> Float {
        let steps = max(1, Int(((ends[1] - ends[0]) / DrawnShare.step).rounded()))
        let place = step % (2 * steps)
        return min(ends[1], ends[0] + Float(min(place, 2 * steps - place)) * DrawnShare.step)
    }

    /// The lake as the arguments describe it.
    static func scene(_ lake: LakeSurvey, resources: URL, around space: FreeSpace? = nil) throws -> Scene {
        let scene = try Scene(lake, assets: resources.appendingPathComponent("Assets"), around: space)
        if let hour = value("hour").flatMap(Float.init) { scene.weather.hour = hour }
        let day = value("day").flatMap(Float.init) ?? scene.weather.dayOfYear
        if let kind = value("weather").flatMap(Weather.Kind.init) {
            scene.weather = Weather(kind, hour: scene.weather.hour)
        }
        scene.weather.dayOfYear = day
        if let wind = value("wind").flatMap(Float.init) { scene.weather.windSpeed = wind }
        if let clouds = value("clouds").flatMap(Float.init) { scene.weather.clouds = clouds }
        if let age = value("moon").flatMap(Float.init) { scene.weather.moonAge = age }
        if let cirrus = value("cirrus").flatMap(Float.init) { scene.weather.cirrus = cirrus }
        if let mist = value("mist").flatMap(Float.init) { scene.weather.mist = mist }
        if let rain = value("rain").flatMap(Float.init) { scene.weather.rain = rain }
        if let haze = value("haze").flatMap(Float.init) { scene.weather.haze = haze }
        scene.days.pace = value("pace").flatMap(Float.init) ?? 0
        if let rate = value("storm").flatMap(Float.init).flatMap(StormWarning.init) { scene.calledWarning = rate }
        if let eye = vector("eye") {
            scene.fixedEye = Eye(
                position: eye, forward: vector("look") ?? [0, 0, -1], fov: value("fov").flatMap(Float.init) ?? 48)
        }
        if let view = value("view").flatMap(Int.init).flatMap(CameraRig.View.init) { scene.camera.select(view) }
        scene.camera.film.only = value("shot").flatMap(FilmShot.Kind.init)
        if let drive = value("drive").flatMap(Float.init) { scene.controls.drive = drive }
        if let turn = value("turn").flatMap(Float.init) { scene.controls.turn = turn }
        if let edge = value("edge").flatMap(Float.init) { scene.controls.edge = edge }
        if let name = value("start") { scene.begin(at: Start.all.first { $0.name == name } ?? Start.all[0]) }
        if let place = vector("place") {
            scene.begin(at: Start(name: "", note: "", place: [place.x, place.y], heading: place.z))
        }
        if let look = value("film").flatMap(Int.init).flatMap(FilmLook.init) { scene.grade = look.grade }
        if let aperture = value("aperture").flatMap(Float.init) { scene.lens.aperture = aperture }
        if let focus = value("focus").flatMap(Float.init) { scene.lens.focus = focus }
        if let veil = value("veil").flatMap(Float.init) { scene.lens.veil = veil }
        // Lena: metres ahead and to the right, and how far her bow points to the right of the player's.
        if let spot = vector("lead") {
            let there = scene.kayak.point([spot.y, 0, -spot.x])
            let bow = scene.kayak.forward
            scene.meet(at: [there.x, there.z], heading: atan2(bow.x, -bow.z) + spot.z * .pi / 180)
            // Her mouth as it is in the middle of a word, 0 to 1.
            scene.lead?.speaking = value("speaking").flatMap(Float.init) ?? 0
            if let act = value("act") {
                scene.lead?.ask(["greet": .greet, "point": .point, "knock": .knock][act] ?? .shake)
            }
        }
        if let spot = vector("lantern") {
            let goal = SIMD2(spot.x, spot.z)
            let place = SIMD2(scene.kayak.position.x, scene.kayak.position.z)
            let way = TripWay([place, goal])
            let bow = scene.kayak.forward
            scene.beacons = [Beacon(spot: goal)]
            scene.lane = CalmLane(way, from: place, heading: atan2(bow.x, -bow.z), along: 0, to: way.total)
        }
        scene.adopt(settings)
        if let name = value("room") {
            guard let view = Boathouse.View(rawValue: name) else {
                throw BuildError.resource("Unknown room view " + name)
            }
            let p = Boathouse.berth
            scene.kayak.reset(at: [p.x, p.z], heading: Boathouse.bearing)
            scene.kayak.unmanned = true
            scene.boathouse.tied = true
            if vector("eye") == nil { scene.fixedEye = view.camera.eye }
            switch view {
            case .main: scene.boathouse.lamps.x = 1
            case .boat: scene.boathouse.lamps.y = 1
            case .wall: scene.boathouse.lamps.z = 1
            case .bench: scene.boathouse.lamps.w = 1
            case .table: scene.boathouse.lightRelief(hour: scene.weather.hour)
            default: break
            }
        }
        if let opening = value("doors").flatMap(Float.init) { scene.boathouse.doors = opening }
        if let lamps = value("lamps") {
            scene.boathouse.lamps = .zero
            for setting in lamps.split(separator: ",") {
                let pair = setting.split(separator: "=")
                guard pair.count == 2,
                    let light = Boathouse.Lamp.allCases.first(where: { String(describing: $0) == pair[0] }),
                    let strength = Float(pair[1]), strength.isFinite, strength >= 0
                else { throw BuildError.resource("Invalid lamp setting " + setting) }
                scene.boathouse.lamps[light.rawValue] = strength
            }
        }
        if let reel = value("reel") { scene.camera.play(reel == "ending" ? .ending : .day) }
        // Let the boat find its stroke before the first frame.
        for _ in 0..<Int((value("after").flatMap(Float.init) ?? 0) * 60) { scene.update(1.0 / 60) }
        if let event = value("event").flatMap(StagedEvent.Kind.init) {
            if let place = scene.stage(event) {
                scene.camera.lure = place
            } else {
                print("no place for \(event)", terminator: " ")
            }
            for _ in 0..<Int((value("since").flatMap(Float.init) ?? 1.5) * 60) { scene.update(1.0 / 60) }
        }
        if scene.camera.view == .title { scene.grade.light = scene.camera.opening.light }
        if let script = value("script") { try ControlScript(script).play(scene) }
        // On the way the view would drift back ahead.
        if let turn = vector("orbit") { scene.camera.turn(SIMD2(turn.x, turn.y)) }
        return scene
    }

    @MainActor static func runIfAsked(resources: URL) throws -> Bool {
        if let list = value("captures") {
            try draw(String(contentsOfFile: list, encoding: .utf8), resources: resources)
            return true
        }
        if let list = value("screens") {
            let world = try ScreenCapture.load(resources)
            try each(String(contentsOfFile: list, encoding: .utf8)) { path in
                try ScreenCapture.shoot(value("screen") ?? "main", to: URL(fileURLWithPath: path), world)
                print("")
            }
            return true
        }
        guard let path = value("capture") else { return false }
        if let screen = value("screen") {
            try ScreenCapture.run(screen, to: URL(fileURLWithPath: path), resources: resources)
            return true
        }
        var studio = try Studio(resources)
        try studio.shoot(path)
        return true
    }

    /// Words apart by spaces, except between quotes.
    @MainActor private static func draw(_ list: String, resources: URL) throws {
        var studio = try Studio(resources)
        try each(list) { try studio.shoot($0) }
    }

    private static func each(_ list: String, _ draw: (String) throws -> Void) rethrows {
        for line in list.split(separator: "\n") {
            arguments = line.split(separator: "\"", omittingEmptySubsequences: false).enumerated().flatMap {
                $0.offset % 2 == 1 ? [String($0.element)] : $0.element.split(separator: " ").map(String.init)
            }
            guard let path = arguments.first else { continue }
            print(URL(fileURLWithPath: path).lastPathComponent, terminator: ": ")
            try draw(path)
        }
    }
}

/// The lake and the renderer, kept from one picture to the next.
@MainActor private struct Studio {
    let resources: URL
    let device: MTLDevice
    let lake: LakeSurvey
    var renderer: Renderer?
    var space: FreeSpace?

    init(_ resources: URL) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw BuildError.resource("No Metal GPU.") }
        self.device = device
        self.resources = resources
        lake = try LakeSurvey(assets: resources.appendingPathComponent("Assets"))
    }

    mutating func shoot(_ path: String) throws {
        func value(_ name: String) -> String? { Capture.value(name) }
        let size = (value("size") ?? "3024x1964").split(separator: "x").compactMap { Int($0) }
        let scene = try Capture.scene(lake, resources: resources, around: space)
        space = scene.around
        Capture.ride(scene)
        try renderer?.forget()
        let settings = Capture.settings
        if renderer == nil { TextureLibrary.halvings = settings.graphics.texturesHalved }
        let renderer =
            try renderer
            ?? Renderer(
                device, resources: resources, lake: lake, farShore: scene.farShore, output: .bgra8Unorm)
        self.renderer = renderer
        renderer.isForStills = true
        var quality = GraphicsQuality(settings.graphics, settings.display)
        quality.isMotionSmoothed = Capture.isSmooth
        try renderer.adopt(quality)
        scene.kayak.outfit = Capture.outfit
        if value("room") != nil, value("wear") == nil { scene.kayak.outfit.gear = [.compass, .deckLines] }
        renderer.finish = Finish(settings, headroom: value("headroom").flatMap(Float.init) ?? 1)
        let shares = (value("scale") ?? "0.5").split(separator: "-").compactMap { Float($0) }
        let pace = value("goal").flatMap(Double.init).map { 1 / $0 }
        renderer.governor.fixed = pace == nil || value("scale") != nil ? shares.first ?? 0.5 : nil
        renderer.governor.interval = pace ?? renderer.governor.interval
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size[0], height: size[1], mipmapped: false)
        spec.usage = [.renderTarget, .shaderRead]
        // The last two frames, and the picture between them if one is generated.
        let pictures = try (0..<(Capture.isSmooth ? 3 : 1)).map { _ in
            guard let picture = device.makeTexture(descriptor: spec) else {
                throw MetalFailure.allocation("capture")
            }
            return picture
        }
        let middle = Capture.isSmooth ? pictures[2] : nil
        // A name ending in .mp4 records every frame after the picture has settled.
        let movie =
            path.hasSuffix(".mp4")
            ? try MovieFile(
                URL(fileURLWithPath: path), width: size[0], height: size[1], rate: 60,
                bits: value("bits").flatMap(Int.init) ?? 12) : nil
        var times: [Double] = []
        var ends: [MTLCommandBuffer] = []
        let list = FrameTimes(value("times"))
        let timer = Capture.isTimed ? PassTimer(device) : nil
        let count = value("frames").flatMap(Int.init) ?? 48
        var watched: Int?
        let steps = Capture.isSmooth ? 2 : 1
        var course = try FilmCourse(scene, frames: count)
        func output(_ index: Int) -> MTLTexture { pictures[Capture.isSmooth ? index % 2 : 0] }
        // When the display would ask for the next frame.
        var due = 0.0
        let step = Float(pace ?? 1.0 / 60)
        for index in 0..<count {
            while CACurrentMediaTime() < due { usleep(300) }
            let began = CACurrentMediaTime()
            if let pace { due = max(due + pace, began) }
            if shares.count == 2 { renderer.governor.fixed = Capture.moved(index / 10, shares) }
            Capture.ride(scene)
            course.lead(scene, index)
            for _ in 0..<steps { scene.update(step) }
            course.follow(scene, index)
            // Follow the nearest animal of a kind from a fixed offset.
            if let kind = value("watch").flatMap(AnimalKind.init), let from = Capture.vector("from") {
                watched = watched ?? scene.wildlife.nearest(kind, to: scene.kayak.position)?.id
                if let animal = scene.wildlife.creatures.first(where: { $0.id == watched }) {
                    scene.fixedEye = Eye(
                        position: animal.position + from, forward: normalize(-from),
                        fov: value("fov").flatMap(Float.init) ?? 30)
                }
            }
            if let place = Capture.vector("aboard") {
                let from = scene.kayak.point(place)
                scene.fixedEye = Eye(
                    position: from,
                    forward: normalize(scene.kayak.point(Capture.vector("at") ?? [0, 0.6, 0]) - from),
                    fov: value("fov").flatMap(Float.init) ?? 30)
            }
            PassTimer.current = index >= 8 ? timer : nil
            let stepped = CACurrentMediaTime()
            // The light meter settles at once.
            let command = try renderer.draw(
                scene, dt: Float(steps) * step, elapsed: index == 0 ? 60 : nil, output: output(index),
                whole: index == 0 || course.isHurrying, middle: middle)
            list?.add(
                index, command, began: began, stepped: stepped, drawn: CACurrentMediaTime(),
                share: renderer.governor.fraction, relief: renderer.governor.relief)
            if Capture.isSteady {
                if index >= 8 { ends.append(command) }
                if index == count - 1 { command.waitUntilCompleted() }
                continue
            }
            command.waitUntilCompleted()
            if let passes = PassTimer.current?.finishFrame() { list?.add(passes) }
            if let error = command.error { throw error }
            if index >= 8 {
                if let middle { try movie?.add(middle) }
                try movie?.add(output(index))
            }
            if index >= 8 { times.append((command.gpuEndTime - command.gpuStartTime) * 1000) }
        }
        if Capture.isSteady { times = zip(ends, ends.dropFirst()).map { ($1.gpuEndTime - $0.gpuEndTime) * 1000 } }
        try list?.write()
        times.sort()
        if !times.isEmpty {
            print(
                String(
                    format: "GPU ms at %dx%d: mean %.2f, 95th percentile %.2f, 99th %.2f, worst %.2f, %d MB held",
                    size[0], size[1], times.reduce(0, +) / Double(times.count), times[times.count * 95 / 100],
                    times[times.count * 99 / 100], times[times.count - 1], device.currentAllocatedSize >> 20))
        }
        for (name, span) in timer?.medians() ?? [] where span.work + span.fragments > 0.1 {
            let label = name.padding(toLength: 24, withPad: " ", startingAt: 0)
            print(label, String(format: "%6.2f %6.2f", span.work, span.fragments))
        }
        if value("room") != nil || Capture.isTimed {
            print("Boathouse GPU bytes \(renderer.boathouse.bytes)")
        }
        if let movie {
            try movie.finish()
            try course.write()
        } else {
            let file = URL(fileURLWithPath: path)
            try PictureFile.write(PictureFile.image(output(count - 1)), to: file)
            guard let middle else { return }
            for (name, picture) in [("before", output(count)), ("middle", middle)] {
                let other = file.deletingPathExtension().appendingPathExtension("\(name).\(file.pathExtension)")
                try PictureFile.write(PictureFile.image(picture), to: other)
            }
        }
    }
}
