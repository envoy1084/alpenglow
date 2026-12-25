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
    /// The guided day as it is written, in July.
    private let written: Trip
    /// The guided day at the time of year the player wants.
    private(set) var trip: Trip
    /// How to paddle, in a few minutes off the boathouse.
    let lesson: Trip
    let events: [StagedEvent]
    let spots: [PhotoSpot]
    let credits: [CreditSection]

    /// Blocks for some seconds, so call it off the main thread. `passed` gets the share that is done, after each part.
    static func load(
        _ resources: URL, device: MTLDevice, scale: Float? = nil, settings: Settings = Settings(),
        passed: (Double) -> Void = { _ in }
    ) throws -> World {
        TextureLibrary.halvings = settings.graphics.texturesHalved
        let assets = resources.appendingPathComponent("Assets")
        let lake = try LakeSurvey(assets: assets)
        passed(0.08)
        let hearing = LoadingPart { try SoundStage(lake, assets: assets) }
        let scene = try Scene(lake, assets: assets)
        passed(0.25)
        let renderer = try Renderer(
            device, resources: resources, lake: lake, farShore: scene.farShore, output: .bgra8Unorm,
            scale: scale, quality: GraphicsQuality(settings.graphics, settings.display)
        ) { passed(0.25 + 0.65 * $0) }
        let sound = try hearing.value()
        passed(1)
        let trip = try Trip.load(resources)
        return World(
            scene: scene, renderer: renderer, sound: sound, places: try Place.load(resources),
            written: trip, trip: trip, lesson: try Trip.load(resources, "Lesson"),
            events: try StagedEvent.load(resources),
            spots: try PhotoSpot.load(resources),
            credits: try CreditSection.load(resources))
    }

    mutating func hold(tripIn season: Outing.Season) { trip = written.on(season) }

    /// Puts everything the player set for picture, view and lake in place. `limit` is the most frames a second.
    func adopt(_ settings: Settings, limit: Int, headroom: Float) throws {
        renderer.governor.interval = 1 / Double(limit)
        renderer.finish = Finish(settings, headroom: headroom)
        scene.adopt(settings)
        try renderer.adopt(GraphicsQuality(settings.graphics, settings.display))
    }
}

/// One part of the credits. See App/Resources/Data/Credits.json.
struct CreditSection: Decodable, Identifiable {
    let title: String
    let lines: [String]
    var id: String { title }

    static func load(_ resources: URL) throws -> [CreditSection] {
        try JSONDecoder().decode(
            [CreditSection].self, from: Data(contentsOf: resources.appendingPathComponent("Data/Credits.json")))
    }
}
