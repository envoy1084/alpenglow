import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Draws the paddler: one skinned mesh whose parts each wear a look.
final class PersonRenderer {
    /// Mirrors `Look` in Shaders/Person.metal.
    private struct Look {
        /// Linear colour, w: which kind of surface.
        var color: V4
        /// Colour on the other side of a seam, w: strength of the weave.
        var trim: V4
        /// Roughness, repeats of the weave per metre, fuzz, height above the lake up to which it is wet.
        var finish: V4
    }

    private enum Kind: Float {
        case skin = 0
        case cloth, hard, hair, eye, steel, sheet
    }

    private struct Part: Decodable {
        let look: String
        let start, count: Int
    }

    private static let head: Set = ["Face", "Cap", "Peak", "Hair", "Brows", "Eye", "Teeth"]
    /// Seen from inside, the head would fill the view.
    private static let headRoom: Float = 0.30

    private let mesh: IndexedMesh
    private let parts: [(name: String, look: Look, weave: MTLTexture, color: MTLTexture, triangles: Range<Int>)]
    private let paint, cast: MTLRenderPipelineState
    private let device: MTLDevice
    private var now: [Matrix] = []
    private var before: [Matrix] = []
    private var inside = false
    /// Colours of jacket, vest and cap, and whether the spray deck is on.
    var clothes = Outfit()
    /// How wet all of them is, and the clock that moves the water.
    private var water = SIMD2<Float>.zero
    private var last: [Matrix]?

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        struct Head: Decodable {
            let vertices, indices: Int
            let parts: [Part]
        }
        self.device = device
        let file = try PersonFile(assets.appendingPathComponent("Models/Paddler.person"))
        let head = try JSONDecoder().decode(Head.self, from: file.header)
        mesh = try file.data.withUnsafeBytes { raw in
            let middle = file.body + head.vertices * 40
            return try IndexedMesh(
                device: device, name: "Paddler",
                vertices: UnsafeRawBufferPointer(rebasing: raw[file.body..<middle]),
                stride: 40,
                triangles: UnsafeRawBufferPointer(rebasing: raw[middle..<(middle + head.indices * 4)]).bindMemory(
                    to: UInt32.self))
        }
        let textures = TextureLibrary(device)
        func map(_ name: String, color: Bool) throws -> MTLTexture {
            try textures.load(
                assets.appendingPathComponent("Skins/Paddler_\(name).\(color ? "color" : "surface").ktx"),
                color: color)
        }
        let skin = try map("Skin", color: true)
        var maps: [String: MTLTexture] = [:]
        parts = try head.parts.map { part in
            let (look, name) = Self.look(part.look)
            let weave = try maps[name] ?? map(name, color: false)
            maps[name] = weave
            return (part.look, look, weave, skin, (part.start / 3)..<((part.start + part.count) / 3))
        }
        paint = try library.pipeline("placePerson", "paintPerson") {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
        cast = try library.pipeline("castPerson", nil)
    }

    private static func look(_ name: String) -> (Look, map: String) {
        func linear(_ hex: UInt32) -> V3 {
            let c = V3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
            return V3(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2))
        }
        func cloth(
            _ color: UInt32, _ trim: UInt32, _ map: String, repeats: Float, roughness: Float = 0.7,
            fuzz: Float = 0.1,
            weave: Float = 0.8, wet: Float = 0.24
        ) -> (Look, map: String) {
            (
                Look(
                    color: V4(linear(color), Kind.cloth.rawValue), trim: V4(linear(trim), weave),
                    finish: V4(roughness, repeats, fuzz, wet)), map
            )
        }
        func plain(_ kind: Kind, _ color: UInt32, _ roughness: Float, _ map: String) -> (Look, map: String) {
            (
                Look(
                    color: V4(linear(color), kind.rawValue), trim: V4(linear(color), 0.4),
                    finish: V4(roughness, 30, 0, 0.24)), map
            )
        }
        switch name {
        case "Face", "Hands": return plain(.skin, 0xFFFFFF, 0.46, "Skin")
        case "Jacket":
            return cloth(0x3E6C86, 0x25323D, "Ripstop", repeats: 9, roughness: 0.86, fuzz: 0.05, weave: 0.22)
        case "Vest": return cloth(0xD99A22, 0xD99A22, "Cordura", repeats: 16, roughness: 0.78)
        case "VestSide": return cloth(0x33373C, 0x33373C, "Cordura", repeats: 16, roughness: 0.8)
        case "Piping", "Webbing", "Zip": return cloth(0x1F2124, 0x1F2124, "Webbing", repeats: 40, roughness: 0.66)
        case "Loop": return cloth(0xC23A22, 0xC23A22, "Webbing", repeats: 40, roughness: 0.66)
        case "Neoprene":
            var (look, map) = cloth(
                0x282B30, 0x282B30, "Jersey", repeats: 20, roughness: 0.82, fuzz: 0.22, wet: 0.21)
            look.color.w = Kind.sheet.rawValue
            return (look, map)
        case "Cuff": return cloth(0x24272C, 0x24272C, "Jersey", repeats: 20, roughness: 0.8, fuzz: 0.2)
        case "Cap": return cloth(0xB9AE97, 0xB9AE97, "Twill", repeats: 26, roughness: 0.88, fuzz: 0.16)
        case "Peak": return cloth(0x3B4B5A, 0x3B4B5A, "Twill", repeats: 26, roughness: 0.88, fuzz: 0.16)
        case "Hair": return plain(.hair, 0x3A2C22, 0.42, "Hair")
        case "Brows": return plain(.hair, 0x54402F, 0.5, "Hair")
        case "Eye": return plain(.eye, 0xFFFFFF, 0.08, "Skin")
        case "Steel": return plain(.steel, 0xB8BABD, 0.32, "Jersey")
        case "Teeth": return plain(.hard, 0xDDD6C8, 0.3, "Jersey")
        default: return plain(.hard, 0x1C1E21, name == "Rubber" ? 0.5 : 0.42, "Jersey")
        }
    }

    /// `bones` are in kayak axes and `boat` takes those to metres from the eye.
    func pose(_ body: Body, boat: ModelRenderer.Placed, time: Float, moved: Bool) {
        let old = moved ? last ?? body.bones : body.bones
        now = body.bones.map { boat.now * $0 }
        before = old.map { boat.before * $0 }
        last = body.bones
        water = SIMD2(body.soaked, time)
        inside = length(simd_make_float3(boat.now * V4(body.eyes, 1))) < Self.headRoom
    }

    /// The colours the player chose in place of the ones the parts came with.
    private func dressed(_ look: Look, as name: String) -> Look {
        var look = look
        func dye(_ paint: Paint, _ usual: Paint) {
            guard paint != usual else { return }
            look.color = V4(paint.linear, look.color.w)
        }
        let usual = Outfit()
        switch name {
        case "Jacket": dye(clothes.jacket, usual.jacket)
        case "Vest": dye(clothes.vest, usual.vest)
        case "Cap": dye(clothes.cap, usual.cap)
        default: break
        }
        return look
    }

    private func bind(_ encoder: MTLRenderCommandEncoder, _ matrices: [Matrix], at slot: Int) {
        matrices.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: slot) }
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture, mirror: Bool
    ) {
        encoder.setRenderPipelineState(paint)
        encoder.setCullMode(.none)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        bind(encoder, now, at: 5)
        bind(encoder, before, at: 6)
        encoder.set(water, at: 7)
        for (index, texture) in [sky.sky, sky.air, ridges, shadows.map].enumerated() {
            encoder.setFragmentTexture(texture, index: 2 + index)
        }
        for part in parts where mirror || !inside || !Self.head.contains(part.name) {
            guard part.name != "Neoprene" || clothes.sprayDeck else { continue }
            encoder.set(dressed(part.look, as: part.name), at: 2)
            encoder.setFragmentTexture(part.color, index: 0)
            encoder.setFragmentTexture(part.weave, index: 1)
            mesh.draw(encoder, triangles: part.triangles)
        }
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(cast)
        encoder.setCullMode(.none)
        bind(encoder, now, at: 5)
        for part in parts where part.name != "Brows" { mesh.draw(encoder, triangles: part.triangles) }
    }
}
