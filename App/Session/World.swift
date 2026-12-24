import EngineCore
import EngineMetal
import Foundation
import Metal

/// Everything that takes time to load.
struct World {
    let scene: Scene
    let renderer: Renderer
    let sound: SoundStage
    let places: [Place]
    let tour: Tour
    let credits: [CreditSection]

    /// Blocks for some seconds, so call it off the main thread. `surveyed` gets the first thing worth showing.
    static func load(
        _ resources: URL, device: MTLDevice, scale: Float? = nil, settings: Settings = Settings(),
        surveyed: (Skyline) -> Void = { _ in }
    ) throws -> World {
        TextureLibrary.halvings = settings.graphics.texturesHalved
        let assets = resources.appendingPathComponent("Assets")
        let lake = try LakeSurvey(assets: assets)
        let first = OpeningCamera.place
        surveyed(Skyline(lake, from: SIMD2(first.x, first.z), eye: first.y))
        let scene = try Scene(lake, assets: assets)
        return World(
            scene: scene,
            renderer: try Renderer(
                device, resources: resources, lake: lake, farShore: scene.farShore, output: .bgra8Unorm,
                scale: scale, quality: GraphicsQuality(settings.graphics, settings.display)),
            sound: try SoundStage(lake, assets: assets), places: try Place.load(resources),
            tour: try Tour.load(resources),
            credits: try CreditSection.load(resources))
    }

    /// Puts everything the player set for picture, view and lake in place. `limit` is the most frames a second.
    func adopt(_ settings: Settings, limit: Int, headroom: Float) throws {
        renderer.governor.fixed = settings.display.resolution.share
        renderer.governor.interval = 1 / Double(limit)
        renderer.finish = Finish(settings, headroom: headroom)
        scene.adopt(settings)
        try renderer.adopt(GraphicsQuality(settings.graphics, settings.display))
    }
}

/// One part of the credits. See App/Resources/Credits.json.
struct CreditSection: Decodable, Identifiable {
    let title: String
    let lines: [String]
    var id: String { title }

    static func load(_ resources: URL) throws -> [CreditSection] {
        try JSONDecoder().decode(
            [CreditSection].self, from: Data(contentsOf: resources.appendingPathComponent("Credits.json")))
    }
}
