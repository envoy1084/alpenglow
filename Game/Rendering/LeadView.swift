import EngineCore
import EngineMetal
import Metal
import simd

/// Draws the boat and the person who paddle ahead of the player.
final class LeadView {
    private let craft: CraftView
    private let person: PersonRenderer
    /// Whether somebody was there in the last picture.
    private var isShown = false

    init(_ craft: CraftView, _ person: PersonRenderer) {
        self.craft = craft
        self.person = person
    }

    /// What is rigid about them. Nothing while nobody is ahead, or too far to be seen.
    func prepare(_ scene: Scene, dusk: Float, moved: Bool) -> [ModelRenderer.Placed] {
        let wasShown = isShown
        isShown = false
        let eye = scene.eye
        guard let guide = scene.lead, distance(guide.kayak.position, eye.position) < Crowd.range else { return [] }
        isShown = true
        let moved = moved && wasShown
        person.clothes = guide.kayak.outfit
        // Dark glasses are for the sun on the water.
        person.clothes.sunglasses = scene.weather.sun.y > 0.12 && scene.weather.beam > 0.5
        person.hour = scene.weather.hour
        let objects = craft.objects(
            guide.kayak, held: guide.body.paddle, grip: person.grip, deck: DeckWater(), eye: eye.position,
            dusk: dusk,
            moved: moved)
        person.pose(guide.body, boat: objects[0], time: scene.time, fov: eye.fov, seated: true, moved: moved)
        return objects + [craft.sternLantern(on: objects[0], dusk: dusk)]
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture,
        view: ViewSides,
        mirror: Bool
    ) {
        guard isShown else { return }
        person.draw(encoder, sky: sky, shadows: shadows, ridges: ridges, view: view, mirror: mirror)
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder) {
        if isShown { person.castShadows(encoder) }
    }
}
