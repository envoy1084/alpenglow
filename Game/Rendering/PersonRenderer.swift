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
        case cloth, hard, hair, eye, steel, sheet, knit, dial
    }

    /// The two quaternions encode one rigid transform. Even with helpers the palette fits in setVertexBytes.
    private struct Joint {
        var real: V4
        var dual: V4

        init(_ matrix: Matrix) {
            let rotation = simd_quatf(matrix).normalized
            let offset = simd_quatf(real: 0, imag: simd_make_float3(matrix.columns.3))
            real = rotation.vector
            dual = (offset * rotation).vector * 0.5
        }
    }

    /// Mirrors `Expression` in Shaders/Person.metal.
    private struct Expression {
        var shapes: (V4, V4, V4) = (.zero, .zero, .zero)
        /// Middle and radius of each eyeball, which the lids slide over.
        var globes: (V4, V4)
        /// Vertices that have shapes, and the farthest that a shape reaches in metres.
        var vertices: UInt32
        var reach: Float
        /// The shader's struct ends on a whole float4.
        private let rest = SIMD2<Float>.zero

        mutating func set(_ values: [Float]) {
            withUnsafeMutableBytes(of: &shapes) { slot in values.withUnsafeBytes { slot.copyMemory(from: $0) } }
        }
    }

    /// Mirrors `Folds` in Shaders/Person.metal.
    private struct Folds {
        var near: (V4, V4, V4, V4, V4, V4, V4, V4, V4, V4, V4, V4) = (
            .zero, .zero, .zero, .zero, .zero, .zero,
            .zero, .zero, .zero, .zero, .zero, .zero
        )
        /// Vertices that have folds, and the farthest that one moves in metres.
        var start, count: UInt32
        var reach: Float
        private let rest: Float = 0

        mutating func set(_ values: [Float]) {
            withUnsafeMutableBytes(of: &near) { slot in values.withUnsafeBytes { slot.copyMemory(from: $0) } }
        }
    }

    /// Mirrors `Cloth` in Shaders/Person.metal.
    private struct Cloth {
        /// How far the loose cloth of the left and the right sleeve swings, now and in the frame before.
        var sway: (V3, V3, V3, V3)
        /// 1 a short sleeve that an arm pushes out, 2 a long one that hangs loose, 0 neither.
        var kind: UInt32
    }

    private struct Part: Decodable {
        let look: String
        let start, count, level: Int
    }

    private static let head: Set = [
        "Face", "Scalp", "Cap", "Peak", "Hair", "Brows", "Lashes", "Eye", "Teeth", "Gums", "Beard", "Tear",
        "Lens", "Frame",
    ]
    /// Seen from inside, the head would fill the view.
    private static let headRoom: Float = 0.30
    /// Close the collar when there is no head in it.
    private static let floors: Set = ["ShirtFloor", "JacketFloor"]
    /// What only shows with the one top or with the other.
    private static let onlyShirt: Set = ["Shirt", "ShirtFloor", "Arms", "ArmHair"]
    private static let onlyJacket: Set = [
        "Jacket", "Cuff", "JacketFloor", "Strap", "Case", "Bezel", "Dial", "Lume",
    ]

    private let mesh: IndexedMesh
    private let parts:
        [(name: String, level: Int, look: Look, weave: MTLTexture, color: MTLTexture?, triangles: Range<Int>)]
    private let paint, paintHair, cast: MTLRenderPipelineState
    private let pores, diffusion: MTLTexture
    /// Stands in for the skin of the hands.
    private let glove: (look: Look, weave: MTLTexture)
    private var level = 0
    private var now: [Joint] = []
    private var before: [Joint] = []
    /// Whether the picture is seen through the paddler's own eyes.
    private(set) var inside = false
    /// The legs are in the boat, where a closed spray deck hides them.
    private var isSeated = true
    /// Colours of shirt, vest and cap, and whether the sunglasses and the spray deck are on.
    var clothes = Outfit()
    /// How wet all of them is, the clock that moves the water, and how far up the sleeves are wet.
    private var water = V4.zero
    private var sway = [V3](repeating: .zero, count: 4)
    private var last: [Matrix]?
    /// What the watch shows.
    var hour: Float = 0
    private let shapes: MTLBuffer
    private var expression, previousExpression: Expression
    private let keys: PoseKeys
    private let creases: Int
    /// How far the skin of each upper arm reaches from its bone, `Sleeve` in Shaders/Person.metal.
    private let sleeves: MTLBuffer
    private var folds, previousFolds: Folds

    init(_ device: MTLDevice, _ library: MTLLibrary, assets: URL) throws {
        struct Shapes: Decodable {
            let names: [String]
            let vertices: Int
            let reach: Float
        }
        struct Poses: Decodable {
            let start, vertices: Int
            let reach: Float
            let drivers: PoseKeys
        }
        struct Sleeve: Decodable {
            let root, along, first, second, reach: [Float]
        }
        struct Head: Decodable {
            let sleeves: [Sleeve]
            let poses: Poses
            let vertices, indices: Int
            let parts: [Part]
            let shapes: Shapes
            let globes: [[Float]]
        }
        let file = try PersonFile(assets.appendingPathComponent("Models/Paddler.person"))
        let head = try JSONDecoder().decode(Head.self, from: file.header)
        mesh = try file.data.withUnsafeBytes { raw in
            let middle = file.body + head.vertices * 48
            return try IndexedMesh(
                device: device, name: "Paddler",
                vertices: UnsafeRawBufferPointer(rebasing: raw[file.body..<middle]),
                stride: 48,
                triangles: UnsafeRawBufferPointer(rebasing: raw[middle..<(middle + head.indices * 4)]).bindMemory(
                    to: UInt32.self))
        }
        let globes = head.globes.map { V4($0[0], $0[1], $0[2], $0[3]) }
        expression = Expression(
            globes: (globes[0], globes[1]), vertices: UInt32(head.shapes.vertices), reach: head.shapes.reach)
        previousExpression = expression
        keys = head.poses.drivers
        folds = Folds(
            start: UInt32(head.poses.start), count: UInt32(head.poses.vertices), reach: head.poses.reach)
        previousFolds = folds
        let faces = head.shapes.vertices * head.shapes.names.count * 10
        creases = faces
        shapes = try file.data.withUnsafeBytes { raw in
            let start = file.body + head.vertices * 48 + head.indices * 4
            let length = faces + head.poses.vertices * PoseKeys.count * 10
            guard let buffer = device.makeBuffer(bytes: raw.baseAddress! + start, length: length) else {
                throw BuildError.resource("There is no memory for the paddler's shapes.")
            }
            buffer.label = "Paddler shapes"
            return buffer
        }
        var arms: [Float] = []
        for (side, sleeve) in zip(Side.allCases, head.sleeves) {
            arms += sleeve.root + [Float(Skeleton.index(side, .upper))] + sleeve.along
            arms += sleeve.first + [0] + sleeve.second + [0] + sleeve.reach
        }
        guard let buffer = device.makeBuffer(bytes: arms, length: arms.count * 4) else {
            throw BuildError.resource("There is no memory for the paddler's sleeves.")
        }
        buffer.label = "Paddler sleeves"
        sleeves = buffer
        let textures = TextureLibrary(device)
        func map(_ name: String, color: Bool) throws -> MTLTexture {
            try textures.load(
                assets.appendingPathComponent("Skins/Paddler_\(name).\(color ? "color" : "surface").ktx"),
                color: color)
        }
        pores = try map("Pores", color: false)
        diffusion = try map("Diffusion", color: false)
        var skins: [String: MTLTexture] = [:]
        for name in ["Face", "Scalp", "Hands", "Arms"] { skins[name] = try map(name, color: true) }
        var maps: [String: MTLTexture] = [:]
        parts = try head.parts.map { part in
            let (look, name) = Self.look(part.look)
            let weave = try maps[name] ?? map(name, color: false)
            maps[name] = weave
            return (
                part.look, part.level, look, weave, skins[part.look],
                (part.start / 3)..<((part.start + part.count) / 3)
            )
        }
        var (gloveLook, gloveMap) = Self.look("Glove")
        gloveLook.trim.w = 1.1
        gloveLook.finish.z = 0.18
        glove = try (gloveLook, maps[gloveMap] ?? map(gloveMap, color: false))
        paint = try library.painted("placePerson", "paintPerson", cuts: false)
        paintHair = try library.painted("placePerson", "paintPerson", cuts: true)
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
        func plain(
            _ kind: Kind, _ color: UInt32, _ roughness: Float, _ map: String, painted: Bool = false
        ) -> (Look, map: String) {
            (
                Look(
                    color: V4(linear(color), kind.rawValue),
                    trim: V4(linear(color), kind == .hair ? (painted ? 1 : 0) : 0.4),
                    finish: V4(roughness, 30, 0, 0.24)), map
            )
        }
        switch name {
        case "Face", "Scalp", "Hands", "Arms": return plain(.skin, 0xFFFFFF, 0.46, name)
        case "Shirt":
            var (look, map) = cloth(
                0xA3A8A6, 0x8E9593, "Jersey", repeats: 24, roughness: 0.9, fuzz: 0.24, weave: 0.5, wet: 0.27)
            look.color.w = Kind.knit.rawValue
            return (look, map)
        case "Jacket":
            return cloth(
                0x23525C, 0x1B424B, "Shell", repeats: 7, roughness: 0.7, fuzz: 0.05, weave: 0.9, wet: 0.27)
        case "Cuff": return cloth(0x1B1D20, 0x1B1D20, "Jersey", repeats: 26, roughness: 0.84, fuzz: 0.2)
        case "Vest": return cloth(0x253F51, 0x1C3044, "Cordura", repeats: 16, roughness: 0.78)
        case "VestSide": return cloth(0x15232B, 0x15232B, "Cordura", repeats: 16, roughness: 0.8)
        case "Piping", "Webbing", "Zip": return cloth(0x1F2124, 0x1F2124, "Webbing", repeats: 40, roughness: 0.66)
        case "Glove": return plain(.hard, 0x1E2124, 0.8, "Jersey")
        case "Trousers": return cloth(0x273338, 0x141B22, "Ripstop", repeats: 12)
        case "Shoe": return cloth(0x24282A, 0x141718, "Jersey", repeats: 22)
        case "Reflector": return cloth(0xC9CEC3, 0x858E94, "Webbing", repeats: 32, roughness: 0.38)
        case "Loop": return cloth(0xC23A22, 0xC23A22, "Webbing", repeats: 40, roughness: 0.66)
        case "Neoprene":
            var (look, map) = cloth(
                0x282B30, 0x282B30, "Jersey", repeats: 20, roughness: 0.82, fuzz: 0.22, wet: 0.21)
            look.color.w = Kind.sheet.rawValue
            return (look, map)
        case "ShirtFloor", "JacketFloor":
            return cloth(0x4A4D4C, 0x4A4D4C, "Jersey", repeats: 20, roughness: 0.9, fuzz: 0.1)
        case "Cap": return cloth(0x4A595C, 0x4A595C, "Twill", repeats: 26, roughness: 0.88, fuzz: 0.16)
        case "Peak": return cloth(0x28393E, 0x28393E, "Twill", repeats: 26, roughness: 0.88, fuzz: 0.16)
        case "Tear": return plain(.hard, 0x9A7466, 0.22, "Jersey")
        case "Gums": return plain(.hard, 0x6E2A26, 0.3, "Jersey")
        case "Down", "ArmHair": return plain(.hair, 0x5A4532, 0.5, "Hair", painted: true)
        case "Beard": return plain(.hair, 0x43372C, 0.6, "Hair", painted: true)
        case "Hair": return plain(.hair, 0x302923, 0.42, "Hair")
        case "Brows": return plain(.hair, 0x46362A, 0.5, "Hair")
        case "Lashes": return plain(.hair, 0x1E1712, 0.5, "Hair")
        case "Eye": return plain(.eye, 0xFFFFFF, 0.08, "Jersey")
        // A mirror coating over dark glass.
        case "Lens": return plain(.steel, 0x5E5648, 0.055, "Jersey")
        case "Frame": return plain(.hard, 0x15171A, 0.36, "Jersey")
        case "Strap": return plain(.hard, 0x16181B, 0.55, "Jersey")
        case "Case": return plain(.steel, 0xA9ACB0, 0.24, "Jersey")
        case "Bezel": return plain(.hard, 0x0C1420, 0.16, "Jersey")
        // Under glass, so it shines like it.
        case "Dial": return plain(.dial, 0x0A0D12, 0.06, "Jersey")
        case "Lume": return plain(.hard, 0xC9D6C4, 0.5, "Jersey")
        case "Steel": return plain(.steel, 0xB8BABD, 0.32, "Jersey")
        case "Teeth": return plain(.hard, 0x8C7865, 0.45, "Jersey")
        default: return plain(.hard, 0x1C1E21, name == "Rubber" ? 0.5 : 0.42, "Jersey")
        }
    }

    /// `bones` are in kayak axes and `boat` takes those to metres from the eye.
    func pose(_ body: Body, boat: ModelRenderer.Placed, time: Float, fov: Float, seated: Bool, moved: Bool) {
        let old = moved ? last ?? body.bones : body.bones
        now = body.bones.map { Joint(boat.now * $0) }
        before = old.map { Joint(boat.before * $0) }
        previousFolds = folds
        folds.set(Side.allCases.flatMap { keys.shares($0, body) })
        if !moved || last == nil { previousFolds = folds }
        previousExpression = expression
        expression.set(body.face.shapes)
        if !moved || last == nil { previousExpression = expression }
        water = V4(body.soaked, time, body.sleeves.soaked, 0)
        sway = body.sleeves.sway + (moved && last != nil ? Array(sway.prefix(2)) : body.sleeves.sway)
        last = body.bones
        isSeated = seated
        let distance = length(simd_make_float3(boat.now * V4(body.eyes, 1)))
        inside = distance < Self.headRoom
        // Choose by projected size so a long lens can still see the eyes. Leave a band at each
        // threshold so the rise and fall of the kayak alone cannot switch levels every wave.
        let halfHeight = distance * tan(fov * .pi / 360)
        let near: Float = level == 0 ? 1.1 : 0.98
        let far: Float = level == 2 ? 5.8 : 6.4
        level = halfHeight < near ? 0 : (halfHeight < far ? 1 : 2)
    }

    /// The colours the player chose in place of the ones the parts came with. Seams stay darker than the cloth.
    private func dressed(_ look: Look, as name: String) -> Look {
        let paints: [String: (Paint, Float)] = [
            "Shirt": (clothes.shirt, 1), "Jacket": (clothes.shirt, 1), "Vest": (clothes.vest, 1),
            "Cap": (clothes.cap, 1),
            "Peak": (clothes.cap, 0.55),
        ]
        guard let (paint, share) = paints[name], paint != .asMade else { return look }
        // Cloth swallows more light than varnish of the same colour.
        let color = paint.linear * 0.68 * share
        var look = look
        look.color = V4(color, look.color.w)
        look.trim = V4(color * 0.5, look.trim.w)
        return look
    }

    private func isShown(_ name: String) -> Bool {
        switch name {
        case "Neoprene": clothes.sprayDeck
        case "Lens", "Frame": clothes.sunglasses
        case "Trousers", "Shoe": !(isSeated && clothes.sprayDeck)
        default: !(clothes.top == .jacket ? Self.onlyShirt : Self.onlyJacket).contains(name)
        }
    }

    private func bind(_ encoder: MTLRenderCommandEncoder, _ joints: [Joint], at slot: Int) {
        joints.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: slot) }
    }

    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture, mirror: Bool
    ) {
        encoder.setCullMode(.none)
        encoder.setFragmentBuffer(sky.ambient, offset: 0, index: 3)
        bind(encoder, now, at: 5)
        encoder.set(folds, at: 8)
        bind(encoder, before, at: 6)
        encoder.set(previousFolds, at: 9)
        encoder.set(water, at: 7)
        encoder.set(V4(clothes.deck.linear, hour), at: 16)
        encoder.setVertexBuffer(shapes, offset: 0, index: 10)
        encoder.setVertexBuffer(shapes, offset: creases, index: 13)
        encoder.setVertexBuffer(sleeves, offset: 0, index: 14)
        encoder.set(expression, at: 11)
        encoder.set(previousExpression, at: 12)
        for (index, texture) in [sky.sky, sky.air, ridges, shadows.map].enumerated() {
            encoder.setFragmentTexture(texture, index: 2 + index)
        }
        encoder.setFragmentTexture(pores, index: 6)
        encoder.setFragmentTexture(diffusion, index: 7)
        let detail = mirror ? max(1, level) : level
        let headless = inside && !mirror
        for part in parts where part.level == detail && isShown(part.name) {
            guard headless ? !Self.head.contains(part.name) : !Self.floors.contains(part.name) else { continue }
            encoder.setRenderPipelineState(part.look.color.w == Kind.hair.rawValue ? paintHair : paint)
            let gloved = part.name == "Hands" && clothes.gloves
            encoder.set(gloved ? glove.look : dressed(part.look, as: part.name), at: 2)
            encoder.set(
                Cloth(
                    sway: (sway[0], sway[1], sway[2], sway[3]),
                    kind: part.name == "Shirt" ? 1 : ["Jacket", "Cuff"].contains(part.name) ? 2 : 0), at: 15)
            encoder.setFragmentTexture(part.color, index: 0)
            encoder.setFragmentTexture(gloved ? glove.weave : part.weave, index: 1)
            mesh.draw(encoder, triangles: part.triangles)
        }
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(cast)
        encoder.setCullMode(.none)
        bind(encoder, now, at: 5)
        encoder.set(folds, at: 8)
        encoder.setVertexBuffer(shapes, offset: creases, index: 13)
        for part in parts where part.level == max(1, level) && isShown(part.name) {
            mesh.draw(encoder, triangles: part.triangles)
        }
    }
}
