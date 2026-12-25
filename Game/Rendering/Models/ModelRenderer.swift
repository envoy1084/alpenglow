import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Draws the kayak, the paddle, buildings and other solid objects.
final class ModelRenderer {
    /// Mirrors `Item` in Shaders/Models/Models.metal.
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

    /// One object in the world with its place now and a frame ago.
    struct Placed {
        var model: Model
        let far: Model
        var now: Matrix
        var before: Matrix
        /// Extra motion for named parts, in model axes about their own origin.
        var moves: [String: Matrix] = [:]
        /// The same a frame ago, for parts that turn fast enough to blur.
        var movesBefore: [String: Matrix] = [:]
        /// How bright its part named Lamp shines, 0 to 1.
        var lamp: Float = 0
        /// Height above the lake up to which it is wet. From -5 to 0, how far from its middle it is dry along X.
        var wetLine: Float = -10
        /// Water on the kayak's fore deck.
        var deck: DeckWater?
        /// Metres its slack cord hangs out and down, now and a frame ago.
        var slack = V4.zero
        /// Names of the gear on board, for models whose parts depend on it.
        var gear: Set<String>?
        /// New colours by skin.
        var coats: [String: Coat] = [:]
        /// Millimetre relief above a continuous backing. Its parent casts the shadow and reflection.
        var relief = false
        /// The close mesh covers this fraction of pixels. Its partner takes the complement.
        var coverage: Float = 1

        static func closeCoverage(_ gap: Float) -> Float {
            let fraction = min(1, max(0, (30 - gap) / 6))
            return fraction * fraction * (3 - 2 * fraction)
        }

        /// Both shells need identical motion and the same pixel sample, including moving wheel parts.
        mutating func blend(with other: Model, gap: Float) -> Self {
            coverage = Self.closeCoverage(gap)
            var partner = self
            partner.model = other
            partner.coverage = -coverage
            return partner
        }
    }

    /// Paint that takes the place of a skin's own colour and keeps its marks.
    struct Coat {
        var paint: Paint
        var accent = Paint.white
        var pattern = Outfit.Pattern.plain
        /// Brightest channel of the skin's own colour, linear.
        var base: Float
    }

    private let paint, paintBuilt, paintCut, paintBuiltCut, cast: MTLRenderPipelineState
    /// The one skin of buildings with holes in it.
    private static let lattice = "Built_Gallery"
    private let skins = NSMapTable<NSString, ModelSkin>.strongToWeakObjects()
    private let lock = NSLock()
    private let textures: TextureLibrary
    private let folder: URL
    private let device: MTLDevice

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        self.device = device
        textures = TextureLibrary(device)
        folder = assets
        paint = try library.painted("placeModel", "paintModel", cuts: false)
        paintCut = try library.painted("placeModel", "paintModel", cuts: true)
        paintBuilt = try library.painted("placeBuilt", "paintBuilt", cuts: false)
        paintBuiltCut = try library.painted("placeBuilt", "paintBuilt", cuts: true)
        cast = try library.pipeline("castModel", nil)
    }

    /// The shelf can read ahead while the main thread loads a new view after a jump.
    func load(_ name: String, distant: Bool = false, sliced: Bool = false) throws -> Model {
        try Model(device, folder.appendingPathComponent("Models/\(name).model"), sliced: sliced) { [self] skin in
            let reduced =
                distant && (skin.hasPrefix("Built_") || skin.hasPrefix("Shore_") || skin.hasPrefix("Boats_"))
            let key = reduced ? skin + ".far" : skin
            return try self.skin(key)
        }
    }

    func skin(_ key: String) throws -> ModelSkin {
        try lock.withLock {
            if let known = skins.object(forKey: key as NSString) { return known }
            let maps = try ModelSkin(textures, folder.appendingPathComponent("Skins/\(key)"))
            skins.setObject(maps, forKey: key as NSString)
            return maps
        }
    }

    /// Buildings mark windows with -1. Boats use negative coats for wet wood, 2 or 3 for glass and 4 for enamel.
    private static func finish(_ skin: String) -> (metal: Float, coat: Float) {
        if skin == "Built_Window" { return (0, -1) }
        if skin == "Shore_Window" { return (0, 2) }
        if skin == "Shore_Enamel" { return (0, 4) }
        if skin == "Shore_Chrome" { return (1, 0) }
        if skin == "Shore_Varnish" { return (0, -0.88) }
        if skin == "Boats_Timber" { return (0, -0.38) }
        if skin == "Built_Metal" { return (0.35, 0) }
        // Zinc that has stood in the rain is dull and mostly grey.
        if skin.contains("Zinc") { return (0.3, 0) }
        if skin.contains("Window") || skin.contains("Survey") { return (0, 0.9) }
        if skin.contains("Steel") { return (1, 0) }
        if skin.contains("Shell.1001") { return (0, 0.32) }
        if skin.contains("Carbon") { return (0, 0.9) }
        return (0, 0.03)
    }

    private static let cord = "Kayak_Cord"

    private static func lanes(_ stations: [Float]?) -> simd_float2x4 {
        stations.map { simd_float2x4(V4($0[0..<4]), V4($0[4..<8])) } ?? simd_float2x4()
    }

    private func item(_ placed: Placed, _ part: Model.Part) -> Item {
        let local = translation(part.origin) * (placed.moves[part.name] ?? identity)
        let earlier = placed.movesBefore[part.name].map { translation(part.origin) * $0 } ?? local
        let look = Self.finish(part.skin)
        // Dark trims keep their own colour.
        let coat = part.tint.y > 0.1 ? placed.coats[part.skin] : nil
        let foliage: Float = part.skin == Self.lattice ? -1 : part.skin == "Built_Leaf" ? 1 : 0
        let flame = part.lanternGlass
        let stone = part.skin == "Built_Ashlar" || part.skin == "Built_Rubble"
        return Item(
            now: placed.now * local, before: placed.before * earlier, tint: V4(part.tint, look.metal),
            finish: V4(
                part.name == "Cabin" ? 3 : look.coat, placed.model.dressing == nil ? placed.wetLine : foliage,
                placed.relief && placed.model.dressing != nil ? 2 : stone ? -1 : 1, 1),
            glow: V4(
                flame != nil ? V3(placed.lamp, -1, 0) : V3(repeating: part.name == "Lamp" ? placed.lamp * 14 : 0),
                placed.coverage),
            film: Self.lanes(placed.deck?.film), damp: Self.lanes(placed.deck?.damp),
            paint: coat.map { V4($0.paint.linear, 1 / $0.base) } ?? .zero,
            accent: flame
                ?? (part.skin == Self.cord && part.name.isEmpty
                    ? placed.slack : coat.map { V4($0.accent.linear, Float($0.pattern.number)) } ?? .zero))
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, _ objects: [Placed], sky: SkyLight, shadows: ShadowMaps,
        ridges: MTLTexture, view: Matrix, pixel: Float, far: Bool
    ) {
        let sides = ViewSides(view)
        encoder.setCullMode(.none)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        for (index, texture) in [sky.sky, sky.air, ridges, shadows.map].enumerated() {
            encoder.setFragmentTexture(texture, index: 2 + index)
        }
        for object in objects {
            if far && (object.relief || object.coverage < 0) { continue }
            let model = far ? object.far : object.model
            let middle = simd_make_float3(object.now * V4(model.middle, 1))
            guard sides.sees(middle, reach: model.reach) else { continue }
            encoder.setVertexBuffer(model.dressing, offset: 0, index: 3)
            let fades = !far && object.coverage != 1
            let away = max(0, length(middle) - model.reach)
            for part in model.parts where part.isShown(object.gear) && !part.isLost(at: away, pixel: pixel) {
                guard let skin = part.maps else { continue }
                let cuts = fades || part.skin == Self.lattice
                encoder.setRenderPipelineState(
                    model.dressing == nil ? (cuts ? paintCut : paint) : (cuts ? paintBuiltCut : paintBuilt))
                let item = item(object, part)
                encoder.set(item, at: 2)
                encoder.setFragmentTexture(skin.color, index: 0)
                encoder.setFragmentTexture(skin.surface, index: 1)
                if part.slices.isEmpty {
                    model.mesh.draw(encoder, triangles: part.triangles)
                } else {
                    draw(encoder, part.slices, of: model.mesh, sides: sides.inside(item.now))
                }
            }
        }
    }

    /// Those slices of a part that may show, neighbours in one draw. `sides` are in the part's axes.
    private func draw(
        _ encoder: MTLRenderCommandEncoder, _ slices: [ModelSlice], of mesh: IndexedMesh, sides: ViewSides
    ) {
        var run = 0..<0
        for slice in slices where sides.sees(low: slice.low, high: slice.high) {
            if run.upperBound == slice.triangles.lowerBound {
                run = run.lowerBound..<slice.triangles.upperBound
            } else {
                mesh.draw(encoder, triangles: run)
                run = slice.triangles
            }
        }
        mesh.draw(encoder, triangles: run)
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder, _ objects: [Placed], view: ShadowMaps.View) {
        encoder.setRenderPipelineState(cast)
        encoder.setCullMode(.none)
        for object in objects {
            if object.relief || object.coverage < 0 { continue }
            // Beyond the widest shadow square nothing casts.
            let middle = simd_make_float3(object.now * V4(object.far.middle, 1))
            guard length(middle) - object.far.reach < ShadowMaps.widths.last! * 2.2 else { continue }
            // Nor does what stands beside the column of light that falls on this square.
            let aside = middle - simd_make_float3(view.centre)
            let room = view.centre.w + object.far.reach
            guard abs(dot(aside, simd_make_float3(view.right))) < room,
                abs(dot(aside, simd_make_float3(view.up))) < room
            else { continue }
            // A baked structure has a single transform. Depth needs no material changes.
            if object.far.dressing != nil, let first = object.far.parts.first {
                encoder.set(item(object, first), at: 2)
                object.far.mesh.draw(encoder)
                continue
            }
            for part in object.far.parts where part.isShown(object.gear) {
                encoder.set(item(object, part), at: 2)
                object.far.mesh.draw(encoder, triangles: part.triangles)
            }
        }
    }
}
