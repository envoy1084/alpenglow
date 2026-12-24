import EngineCore
import EngineMetal
import Metal
import SwiftUI

/// Photographs a screen of the game without a window:
/// Alpenglow --capture out.png --screen title|main|places|graphics|...|pause|hud|tour|name|photo|loading
/// [--size 3024x1964] [--row 2] [--drive 1] [--after 8] [--view 0] [--set reading.text=1.5] [--stop 2]
@MainActor
enum ScreenCapture {
    static func run(_ screen: String, to url: URL, resources: URL) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw BuildError.resource("No Metal GPU.") }
        Typeface.register(resources)
        let size = (Capture.value("size") ?? "3024x1964").split(separator: "x").compactMap { Int($0) }
        // Captures start from fresh settings and never touch the player's own.
        let saves = SaveFolder(
            folder: FileManager.default.temporaryDirectory.appendingPathComponent("Alpenglow-\(UUID().uuidString)")
        )
        defer { try? FileManager.default.removeItem(at: saves.folder) }
        let director = Director(saves: saves)
        director.settings = Capture.settings
        director.outfits.worn = Capture.outfit
        // The same share every time makes two pictures comparable.
        if director.settings.display.resolution == .automatic { director.settings.display.resolution = .medium }
        let world = try World.load(resources, device: device, scale: 0.5, settings: director.settings) {
            director.interface.skyline = $0
        }
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size[0], height: size[1], mipmapped: false)
        spec.usage = [.renderTarget, .shaderRead]
        guard let output = device.makeTexture(descriptor: spec) else { throw MetalFailure.allocation("capture") }
        if screen != "loading" {
            director.enter(world)
            settle(director, seconds: 5)
            open(screen, director)
            director.wish.drive = Capture.value("drive").flatMap(Float.init) ?? 0
            settle(director, seconds: Capture.value("after").flatMap(Float.init) ?? 3)
            if let row = Capture.value("row").flatMap(Int.init) { director.interface.point(at: row) }
            for _ in 0..<48 {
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

    private static func open(_ screen: String, _ director: Director) {
        let pages: [String: Interface.Page] = [
            "places": .places, "tours": .tour, "settings": .settings, "controls": .controls, "credits": .credits,
            "bindings": .bindings(.hands), "keys": .keys(.steering, .hands), "strokes": .keys(.strokes, .hands),
            "buttons": .keys(.steering, .pad), "boat": .boat,
        ]
        if screen == "title" { return }
        director.showMenu()
        if let page = pages[screen] ?? SettingPage(rawValue: screen).map(Interface.Page.page)
            ?? OutfitPage(rawValue: screen).map(Interface.Page.outfit)
        {
            return director.interface.open(page)
        }
        guard ["hud", "tour", "pause", "photo"].contains(screen) else { return }
        if screen == "tour" {
            director.beginTour(from: Capture.value("stop").flatMap(Int.init) ?? 0)
        } else {
            director.begin(at: Start.all.first { $0.name == Capture.value("start") } ?? Start.all[0])
        }
        settle(director, seconds: 1)
        if let view = Capture.value("view").flatMap(Int.init).flatMap(CameraRig.View.init) {
            director.scene?.camera.select(view)
        }
        settle(director, seconds: 1)
        if screen == "pause" { director.pause() }
        if screen == "photo" {
            director.wish.drive = 1
            settle(director, seconds: 5)
            director.openPhoto()
            director.scene?.lens.aperture = 1.4
        }
    }

    private static func compose(_ director: Director, _ picture: MTLTexture, loading: Bool) throws -> CGImage {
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
