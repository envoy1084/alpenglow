import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Draws the kayak, the paddle, buildings and other solid objects.
final class ModelRenderer {
    /// Mirrors `Item` in Shaders/Models.metal.
    private struct Item {
        var now: Matrix
        var before: Matrix
        var tint: V4
        var finish: V4
        var glow: V4
        var film: simd_float2x4
        var damp: simd_float2x4
        var paint: V4
        var accent: V4
    }

    private struct Skin {
        let color, surface: MTLTexture
    }

    /// One object in the world with its place now and a frame ago.
    struct Placed {
        let model: Model
        let far: Model
        var now: Matrix
        var before: Matrix
        /// Extra motion for named parts, in model axes about their own origin.
        var moves: [String: Matrix] = [:]
        /// The same a frame ago, for parts that turn fast enough to blur.
        var movesBefore: [String: Matrix] = [:]
        /// How bright its part named Lamp shines, 0 to 1.
        var lamp: Float = 0
        /// Height above the lake up to which it is wet.
        var wetLine: Float = -10
        /// Water on the kayak's fore deck.
        var deck: DeckWater?
        /// Names of the gear on board, for models whose parts depend on it.
        var gear: Set<String>?
        /// New colours by skin.
        var coats: [String: Coat] = [:]
    }

    /// Paint that takes the place of a skin's own colour and keeps its marks.
    struct Coat {
        var paint: Paint
        var accent = Paint.white
        var pattern = Outfit.Pattern.plain
        /// Brightest channel of the skin's own colour, linear.
        var base: Float
    }

    private let paint, paintBuilt, cast: MTLRenderPipelineState
    private var skins: [String: Skin] = [:]
    private let textures: TextureLibrary
    private let folder: URL
    private let device: MTLDevice

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        self.device = device
        textures = TextureLibrary(device)
        folder = assets
        paint = try library.pipeline("placeModel", "paintModel") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
        paintBuilt = try library.pipeline("placeBuilt", "paintBuilt") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
        cast = try library.pipeline("castModel", nil)
    }

    func load(_ name: String) throws -> Model {
        let model = try read(name)
        try dress(model)
        return model
    }

    /// Safe off the main thread. The model can be drawn once it is dressed.
    func read(_ name: String) throws -> Model {
        try Model(device, folder.appendingPathComponent("Models/\(name).model"))
    }

    /// Load the skins it wears that no other model has brought in yet.
    func dress(_ model: Model) throws {
        for part in model.parts where skins[part.skin] == nil {
            let base = folder.appendingPathComponent("Skins/\(part.skin)")
            skins[part.skin] = Skin(
                color: try textures.load(URL(fileURLWithPath: base.path + ".color.ktx"), color: true),
                surface: try textures.load(URL(fileURLWithPath: base.path + ".surface.ktx"), color: false))
        }
    }

    /// A coat below zero marks a window pane. `Item.finish.y` of a building is the light its leaves let through.
    private static func finish(_ skin: String) -> (metal: Float, coat: Float) {
        if skin == "Built_Window" { return (0, -1) }
        if skin == "Built_Metal" { return (0.35, 0) }
        // Zinc that has stood in the rain is dull and mostly grey.
        if skin.contains("Zinc") { return (0.3, 0) }
        if skin.contains("Window") || skin.contains("Survey") { return (0, 0.9) }
        if skin.contains("Steel") { return (1, 0) }
        if skin.contains("Shell.1001") { return (0, 0.32) }
        if skin.contains("Carbon") { return (0, 0.9) }
        return (0, 0.03)
    }

    private static func lanes(_ stations: [Float]?) -> simd_float2x4 {
        stations.map { simd_float2x4(V4($0[0..<4]), V4($0[4..<8])) } ?? simd_float2x4()
    }

    private func item(_ placed: Placed, _ part: Model.Part) -> Item {
        let local = translation(part.origin) * (placed.moves[part.name] ?? identity)
        let earlier = placed.movesBefore[part.name].map { translation(part.origin) * $0 } ?? local
        let look = Self.finish(part.skin)
        // Dark trims keep their own colour.
        let coat = part.tint.y > 0.1 ? placed.coats[part.skin] : nil
        return Item(
            now: placed.now * local, before: placed.before * earlier, tint: V4(part.tint, look.metal),
            finish: V4(
                look.coat, part.skin == "Built_Leaf" ? 1 : placed.model.dressing == nil ? placed.wetLine : 0, 1, 1),
            glow: V4(repeating: part.name == "Lamp" ? placed.lamp * 14 : 0),
            film: Self.lanes(placed.deck?.film), damp: Self.lanes(placed.deck?.damp),
            paint: coat.map { V4($0.paint.linear, 1 / $0.base) } ?? .zero,
            accent: coat.map { V4($0.accent.linear, Float($0.pattern.number)) } ?? .zero)
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, _ objects: [Placed], sky: SkyLight, shadows: ShadowMaps,
        ridges: MTLTexture, view: Matrix, far: Bool
    ) {
        let sides = Self.sides(view)
        encoder.setCullMode(.none)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        for (index, texture) in [sky.sky, sky.air, ridges, shadows.map].enumerated() {
            encoder.setFragmentTexture(texture, index: 2 + index)
        }
        for object in objects {
            let model = far ? object.far : object.model
            let middle = object.now * V4(model.middle, 1)
            guard sides.allSatisfy({ dot($0, middle) > -model.reach }) else { continue }
            encoder.setRenderPipelineState(model.dressing == nil ? paint : paintBuilt)
            encoder.setVertexBuffer(model.dressing, offset: 0, index: 3)
            for part in model.parts where part.isShown(object.gear) {
                guard let skin = skins[part.skin] else { continue }
                encoder.set(item(object, part), at: 2)
                encoder.setFragmentTexture(skin.color, index: 0)
                encoder.setFragmentTexture(skin.surface, index: 1)
                model.mesh.draw(encoder, triangles: part.triangles)
            }
        }
    }

    /// The four side planes of a view, facing inwards.
    private static func sides(_ view: Matrix) -> [V4] {
        let rows = view.transpose
        return [
            rows.columns.3 + rows.columns.0, rows.columns.3 - rows.columns.0, rows.columns.3 + rows.columns.1,
            rows.columns.3 - rows.columns.1,
        ].map { $0 / length(simd_make_float3($0)) }
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder, _ objects: [Placed], view: ShadowMaps.View) {
        encoder.setRenderPipelineState(cast)
        encoder.setCullMode(.none)
        for object in objects {
            // Beyond the widest shadow square nothing casts.
            let middle = simd_make_float3(object.now * V4(object.far.middle, 1))
            guard length(middle) - object.far.reach < ShadowMaps.widths.last! * 2.2 else { continue }
            // Nor does what stands beside the column of light that falls on this square.
            let aside = middle - simd_make_float3(view.centre)
            let room = view.centre.w + object.far.reach
            guard abs(dot(aside, simd_make_float3(view.right))) < room,
                abs(dot(aside, simd_make_float3(view.up))) < room
            else { continue }
            for part in object.far.parts where part.isShown(object.gear) {
                encoder.set(item(object, part), at: 2)
                object.far.mesh.draw(encoder, triangles: part.triangles)
            }
        }
    }
}
