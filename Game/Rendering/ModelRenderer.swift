import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// A baked model: one vertex block and named parts, each with its own texture set. See Art/Models/export_model.py.
struct Model {
    struct Part {
        let name: String
        let skin: String
        let tint: V3
        let origin: V3
        let triangles: Range<Int>
    }

    let mesh: IndexedMesh
    let parts: [Part]
    /// Centre and radius of a sphere around it.
    let middle: V3
    let reach: Float

    private struct Head: Decodable {
        struct Part: Decodable {
            let name, skin: String
            let tint, origin: [Float]
            let start, count: Int
        }
        let vertices, indices: Int
        let parts: [Part]
    }

    init(_ device: MTLDevice, _ url: URL) throws {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped), data.prefix(4) == Data("AMDL".utf8)
        else {
            throw BuildError.resource("\(url.lastPathComponent) is missing. Run make assets.")
        }
        let length = Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: UInt32.self) })
        let head = try JSONDecoder().decode(Head.self, from: data[8..<(8 + length)])
        let start = 8 + length
        let middle = start + head.vertices * 24
        mesh = try data.withUnsafeBytes { raw in
            try IndexedMesh(
                device: device, name: url.lastPathComponent,
                vertices: UnsafeRawBufferPointer(rebasing: raw[start..<middle]),
                stride: 24,
                triangles: UnsafeRawBufferPointer(rebasing: raw[middle..<(middle + head.indices * 4)]).bindMemory(
                    to: UInt32.self))
        }
        var low = V3(repeating: .infinity)
        var high = -low
        data.withUnsafeBytes { raw in
            for vertex in 0..<head.vertices {
                let p = raw.loadUnaligned(fromByteOffset: start + vertex * 24, as: SIMD3<Float>.self)
                low = simd_min(low, p)
                high = simd_max(high, p)
            }
        }
        self.middle = (low + high) / 2
        reach = simd_length(high - low) / 2
        parts = head.parts.map {
            Part(
                name: $0.name, skin: $0.skin, tint: V3($0.tint[0], $0.tint[1], $0.tint[2]),
                origin: V3($0.origin[0], $0.origin[1], $0.origin[2]),
                triangles: ($0.start / 3)..<(($0.start + $0.count) / 3))
        }
    }
}

/// Draws the kayak, the paddle and other single objects.
final class ModelRenderer {
    /// Mirrors `Item` in Shaders/Models.metal.
    private struct Item {
        var now: Matrix
        var before: Matrix
        var tint: V4
        var finish: V4
        var glow: V4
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
    }

    private let paint, cast: MTLRenderPipelineState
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
        cast = try library.pipeline("castModel", nil)
    }

    func load(_ name: String) throws -> Model {
        let model = try Model(device, folder.appendingPathComponent("Models/\(name).model"))
        for part in model.parts where skins[part.skin] == nil {
            let base = folder.appendingPathComponent("Skins/\(part.skin)")
            skins[part.skin] = Skin(
                color: try textures.load(URL(fileURLWithPath: base.path + ".color.ktx"), color: true),
                surface: try textures.load(URL(fileURLWithPath: base.path + ".surface.ktx"), color: false))
        }
        return model
    }

    private static func finish(_ skin: String) -> (metal: Float, coat: Float) {
        // Zinc that has stood in the rain is dull and mostly grey.
        if skin.contains("Zinc") { return (0.3, 0) }
        if skin.contains("Window") || skin.contains("Survey") { return (0, 0.9) }
        if skin.contains("Steel") { return (1, 0) }
        if skin.contains("Shell.1001") { return (0, 0.32) }
        if skin.contains("Carbon") { return (0, 0.9) }
        return (0, 0.03)
    }

    private func item(_ placed: Placed, _ part: Model.Part) -> Item {
        let local = translation(part.origin) * (placed.moves[part.name] ?? identity)
        let earlier = placed.movesBefore[part.name].map { translation(part.origin) * $0 } ?? local
        let look = Self.finish(part.skin)
        return Item(
            now: placed.now * local, before: placed.before * earlier, tint: V4(part.tint, look.metal),
            finish: V4(look.coat, placed.wetLine, 1, 1),
            glow: V4(repeating: part.name == "Lamp" ? placed.lamp * 14 : 0))
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, _ objects: [Placed], sky: SkyLight, shadows: ShadowMaps,
        ridges: MTLTexture,
        far: Bool
    ) {
        encoder.setRenderPipelineState(paint)
        encoder.setCullMode(.none)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        for (index, texture) in [sky.sky, sky.air, ridges, shadows.map].enumerated() {
            encoder.setFragmentTexture(texture, index: 2 + index)
        }
        for object in objects {
            let model = far ? object.far : object.model
            for part in model.parts {
                guard let skin = skins[part.skin] else { continue }
                encoder.set(item(object, part), at: 2)
                encoder.setFragmentTexture(skin.color, index: 0)
                encoder.setFragmentTexture(skin.surface, index: 1)
                model.mesh.draw(encoder, triangles: part.triangles)
            }
        }
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder, _ objects: [Placed]) {
        encoder.setRenderPipelineState(cast)
        encoder.setCullMode(.none)
        for object in objects {
            for part in object.far.parts {
                encoder.set(item(object, part), at: 2)
                object.far.mesh.draw(encoder, triangles: part.triangles)
            }
        }
    }
}
