import EngineCore
import EngineMetal
import Metal
import SwiftUI

/// Photographs a screen of the game without a window:
/// Alpenglow --capture out.png --screen title|main|leaving|opening|trip|boat|picture|strokes|...|pause|hud|tour|photo|loading
/// [--size 3024x1964] [--row 2] [--drive 1] [--follow 600, seconds that the guided day is paddled first] [--after 8] [--view 0] [--set reading.text=1.5] [--stop 2]
@MainActor
enum ScreenCapture {
    static func run(_ screen: String, to url: URL, resources: URL) throws {
        try shoot(screen, to: url, load(resources))
    }

    static func load(_ resources: URL) throws -> World {
        guard let device = MTLCreateSystemDefaultDevice() else { throw BuildError.resource("No Metal GPU.") }
        Typeface.register(resources)
        return try World.load(resources, device: device, scale: 0.5, settings: Capture.settings)
    }

    /// A game without a window, with fresh settings that never touch the player's own, and the picture it draws into.
    private static func stage(_ world: World, _ play: (Director, MTLTexture) throws -> Void) throws {
        let size = (Capture.value("size") ?? "3024x1964").split(separator: "x").compactMap { Int($0) }
        let saves = SaveFolder(
            folder: FileManager.default.temporaryDirectory.appendingPathComponent("Alpenglow-\(UUID().uuidString)")
        )
        defer { try? FileManager.default.removeItem(at: saves.folder) }
        let director = Director(saves: saves)
        director.interface.isStill = true
        director.interface.size = CGSize(width: size[0] / 2, height: size[1] / 2)
        director.settings = Capture.settings
        director.outfits.worn = Capture.outfit
        if Capture.value("rest") != nil {
            director.progress.rest = Progress.Rest(
                place: Start.all[1].place, heading: Start.all[1].heading, near: "off Iseltwald", hour: 20,
                weather: .fair, season: .july, when: Date().addingTimeInterval(-7300))
        }
        // The same share every time makes two pictures comparable.
        world.renderer.isForStills = !["lobby", "playthrough"].contains { Capture.value($0) != nil }
        world.renderer.governor.fixed = director.settings.display.resolution.share ?? 0.5
        director.interface.loaded = Capture.value("loaded").flatMap(Double.init) ?? 0.6
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size[0], height: size[1], mipmapped: false)
        spec.usage = [.renderTarget, .shaderRead]
        guard let output = world.renderer.device.makeTexture(descriptor: spec) else {
            throw MetalFailure.allocation("capture")
        }
        try play(director, output)
    }

    /// The same, waiting on its title.
    static func open(_ resources: URL, _ play: (Director, MTLTexture) throws -> Void) throws {
        let world = try load(resources)
        try stage(world) { director, output in
            director.enter(world)
            settle(director, seconds: 5)
            try play(director, output)
        }
    }

    /// The world serves one screen after another.
    static func shoot(_ screen: String, to url: URL, _ world: World) throws {
        try stage(world) { director, output in try shoot(screen, to: url, world, director, output) }
    }

    private static func shoot(
        _ screen: String, to url: URL, _ world: World, _ director: Director, _ output: MTLTexture
    ) throws {
        if screen != "loading" {
            director.enter(world)
            settle(director, seconds: 5)
            try live(screen, director, output)
            open(screen, director)
            director.wish.drive = Capture.value("drive").flatMap(Float.init) ?? 0
            try follow(director, seconds: Capture.value("follow").flatMap(Float.init) ?? 0, output)
            if screen == "homeward" {
                // The day is over and has looked back. `--after 0` shows the offer.
                settle(director, seconds: 36)
                if Capture.value("after") != "0" { director.reelKey(skips: true, accepts: true) }
                director.wish.drive = Capture.value("drive").flatMap(Float.init) ?? 0
            }
            settle(director, seconds: Capture.value("after").flatMap(Float.init) ?? 3)
            if let row = Capture.value("row").flatMap(Int.init) {
                director.focus(on: row)
                settle(director, seconds: 3)
            }
            for _ in 0..<(Capture.value("frames").flatMap(Int.init) ?? 48) {
                director.tick(1.0 / 60)
                try director.draw(1.0 / 60, to: output)?.waitUntilCompleted()
            }
            // The horizon is drawn on another thread and arrives through the main queue.
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        }
        try PictureFile.write(compose(director, output, loading: screen == "loading"), to: url)
    }

    private static func settle(_ director: Director, seconds: Float) {
        for _ in 0..<Int(seconds * 60) { director.tick(1.0 / 60) }
    }

    /// Paddles whole trips first, for the pages that look back at them. `--trips` says how many.
    private static func live(_ screen: String, _ director: Director, _ output: MTLTexture) throws {
        guard screen == "home" || screen == "wall" else { return }
        let hours: [Float] = [8, 18.6, 12, 20.6, 7]
        for trip in 0..<(Capture.value("trips").flatMap(Int.init) ?? 1) {
            director.settings.outing.hour = hours[trip % hours.count]
            director.begin(at: Start.all[(trip + 1) % Start.all.count])
            director.wish.drive = 1
            for _ in 0..<Int((Capture.value("paddle").flatMap(Float.init) ?? 100) * 60) {
                director.tick(1.0 / 60)
                try takeMoment(director, output)
            }
            director.wish.drive = 0
            director.leave(home: true)
            settle(director, seconds: 4)
            RunLoop.main.run(until: Date().addingTimeInterval(1))
        }
    }

    private static func takeMoment(_ director: Director, _ output: MTLTexture) throws {
        guard director.momentWanted else { return }
        // The light meter needs a while.
        for _ in 0..<40 { try director.draw(1.0 / 60, to: output)?.waitUntilCompleted() }
        director.momentWanted = true
        try director.draw(1.0 / 60, to: output)?.waitUntilCompleted()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
    }

    /// Does what the guide asks, up to so many seconds or until the day is over. Then the hands rest.
    private static func follow(_ director: Director, seconds: Float, _ output: MTLTexture) throws {
        guard seconds > 0 else { return }
        for _ in 0..<Int(seconds * 60) {
            guard let guide = director.journey?.guide, !guide.isFree else { break }
            let isLast = guide.chapter == guide.trip.chapters.count - 1
            let course = isLast ? 1.5 * .pi : guide.course ?? guide.next.map { guide.facts.bearing(to: $0.at) }
            let off = course.map { angleDelta($0 - guide.facts.heading) } ?? 0
            director.wish.turn = abs(off) > 0.2 ? (off > 0 ? 1 : -1) : 0
            director.wish.drive = isLast || course == nil ? 0 : 1
            director.tick(1.0 / 60)
            try takeMoment(director, output)
        }
        director.wish = Wish()
    }

    private static func open(_ screen: String, _ director: Director) {
        let pages: [String: Interface.Page] = [
            "trip": .trip(.free), "day": .trip(.guided), "boat": .boat, "credits": .credits, "journal": .journal,
            "wall": .journal, "find": .find, "strokes": .keys(.strokes), "keys": .keys(.hands), "pad": .keys(.pad),
        ]
        if screen == "title" || screen == "home" { return }
        director.showMenu()
        if let name = Capture.value("start"), let start = Start.all.first(where: { $0.name == name }) {
            director.interface.start = start
        }
        if screen == "leaving" {
            // The way out through the doors. `--after` picks the moment.
            director.interface.isStill = false
            let name = Capture.value("start")
            director.interface.open(.trip(.free))
            settle(director, seconds: 2)
            return director.begin(at: Start.all.first { $0.name == name } ?? Start.all[1])
        }
        if let page = pages[screen] ?? SettingPage(rawValue: screen).map(Interface.Page.settings) {
            if let name = Capture.value("drawer") {
                director.interface.drawer = Drawer.allCases.first { "\($0)" == name }
            }
            if Capture.value("paused") != nil {
                director.begin(at: Start.all[0])
                settle(director, seconds: 6)
                director.pause()
            }
            director.interface.query = Capture.value("query") ?? ""
            return director.interface.open(page)
        }
        if screen == "opening" {
            // `--after` picks the second.
            director.interface.isStill = false
            return director.beginTrip(from: 0)
        }
        guard ["hud", "tour", "homeward", "pause", "question", "photo", "map"].contains(screen) else { return }
        if ["tour", "homeward"].contains(screen) {
            director.beginTrip(from: Capture.value("chapter").flatMap(Int.init) ?? 0)
        } else {
            director.begin(at: Start.all.first { $0.name == Capture.value("start") } ?? Start.all[0])
        }
        settle(director, seconds: 1)
        if let view = Capture.value("view").flatMap(Int.init).flatMap(CameraRig.View.init) {
            director.scene?.camera.select(view)
        }
        settle(director, seconds: 1)
        // `--lena` has her out by herself, `--filming` keeps the key for the view down.
        if Capture.value("lena") != nil, let world = director.world {
            director.setLenaOut(world.scene, world, roll: 0)
        }
        if Capture.value("filming") != nil {
            director.pressCamera()
            director.cameraHeldDown = true
            director.wish.drive = 1
        }
        if screen == "map" {
            director.wish.drive = 1
            settle(director, seconds: Capture.value("paddle").flatMap(Float.init) ?? 60)
        }
        if screen == "pause" || screen == "question" { director.pause() }
        // `--goal` picks a place on the map, and on the water it shows the way there.
        if let name = Capture.value("goal"), let goal = director.goals.firstIndex(where: { $0.name == name }) {
            director.choosePlace(goal)
            if screen == "hud" {
                director.pressMap()
                director.mapHeldDown = true
            }
        }
        if screen == "map" { director.openMap() }
        if screen == "question" { director.press(8) }
        if screen == "photo" {
            director.wish.drive = 1
            settle(director, seconds: 5)
            director.openPhoto()
            director.scene?.lens.aperture = 1.4
        }
    }

    static func compose(_ director: Director, _ picture: MTLTexture, loading: Bool) throws -> CGImage {
        let scale = 2.0
        let size = CGSize(width: Double(picture.width) / scale, height: Double(picture.height) / scale)
        let back = loading ? nil : try PictureFile.image(picture)
        let view = ZStack {
            if let back { Image(decorative: back, scale: scale) }
            RootView(director: director)
        }
        .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        guard let image = renderer.cgImage else { throw BuildError.resource("The interface could not be drawn.") }
        return image
    }
}
