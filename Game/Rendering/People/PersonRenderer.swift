import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Draws somebody in a kayak: one skinned mesh whose parts each wear a look.
final class PersonRenderer {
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

    /// Mirrors `Expression` in Shaders/People/Person.metal.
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

    /// Mirrors `Folds` in Shaders/People/Person.metal.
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

    /// Mirrors `Cloth` in Shaders/People/Person.metal.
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
        [(
            name: String, level: Int, look: PersonLook, weave: MTLTexture, color: MTLTexture?,
            triangles: Range<Int>, reach: PartReach
        )]
    private let skins: PersonSkins
    /// The model is built smaller than its bones by this much about `middle`.
    private let build: Float
    private let middle: V3
    /// A guest has no level for the closest look.
    private let finest: Int
    private var level = 0
    /// The bones of this frame, from the built pose to metres from the eye.
    private var carried: [Matrix] = []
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
    /// How far the skin of each upper arm reaches from its bone, `Sleeve` in Shaders/People/Person.metal.
    private let sleeves: MTLBuffer
    private var folds, previousFolds: Folds

    init(_ device: MTLDevice, _ skins: PersonSkins, model: URL) throws {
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
            var build: Float?
            var middle: [Float]?
            /// Colours of their own for some parts, linear, and pictures of their own for some skins.
            var tones: [String: [Float]]?
            var pictures: [String: String]?
        }
        let file = try PersonFile(model)
        let head = try JSONDecoder().decode(Head.self, from: file.header)
        mesh = try file.data.withUnsafeBytes { raw in
            let middle = file.body + head.vertices * 48
            return try IndexedMesh(
                device: device, name: model.deletingPathExtension().lastPathComponent,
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
        self.skins = skins
        build = head.build ?? 1
        middle = head.middle.map { V3($0[0], $0[1], $0[2]) } ?? .zero
        finest = head.parts.map(\.level).min() ?? 0
        let reaches = file.data.withUnsafeBytes { raw in
            let points = UnsafeRawBufferPointer(rebasing: raw[file.body...])
            let indices = UnsafeRawBufferPointer(
                rebasing: points[(head.vertices * 48)...].prefix(head.indices * 4)
            )
            .bindMemory(to: UInt32.self)
            return PartReach.all(
                of: head.parts.map { indices[$0.start..<($0.start + $0.count)] }, points: points,
                folding: head.poses.start..<(head.poses.start + head.poses.vertices), fold: head.poses.reach)
        }
        parts = try zip(head.parts, reaches).map { part, reach in
            var (look, name) = PersonLook.made(part.look)
            if let tone = head.tones?[part.look] {
                look.color = V4(tone[0], tone[1], tone[2], look.color.w)
                look.trim = V4(tone[0], tone[1], tone[2], look.trim.w)
            }
            let color =
                try PersonSkins.painted.contains(part.look)
                ? skins.map(head.pictures?[part.look] ?? "Paddler_" + part.look, color: true) : nil
            return try (
                part.look, part.level, look, skins.map("Paddler_" + name, color: false), color,
                (part.start / 3)..<((part.start + part.count) / 3), reach
            )
        }
    }

    /// `bones` are in kayak axes and `boat` takes those to metres from the eye.
    func pose(_ body: Body, boat: ModelRenderer.Placed, time: Float, fov: Float, seated: Bool, moved: Bool) {
        let old = moved ? last ?? body.bones : body.bones
        let (small, tall) = scales
        carried = body.bones.map { boat.now * small * $0 * tall }
        now = carried.map(Joint.init)
        before = old.map { Joint(boat.before * small * $0 * tall) }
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

    /// From the bones to the size of the model and back. The bones stay stiff in between.
    private var scales: (Matrix, Matrix) {
        func about(_ share: Float) -> Matrix {
            translation(middle) * Matrix(diagonal: V4(share, share, share, 1)) * translation(-middle)
        }
        return (about(build), about(1 / build))
    }

    /// Takes the paddle to the size of the hands.
    var grip: Matrix { scales.0 }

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

    /// `view` is the picture's, to leave out what lies beside it.
    func draw(
        _ encoder: MTLRenderCommandEncoder, sky: SkyLight, shadows: ShadowMaps, ridges: MTLTexture,
        view: ViewSides,
        mirror: Bool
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
        encoder.setFragmentTexture(skins.pores, index: 6)
        encoder.setFragmentTexture(skins.diffusion, index: 7)
        let detail = max(finest, mirror ? max(1, level) : level)
        let headless = inside && !mirror
        for part in parts where part.level == detail && isShown(part.name) {
            guard headless ? !Self.head.contains(part.name) : !Self.floors.contains(part.name),
                part.reach.isSeen(in: view, bones: carried)
            else { continue }
            encoder.setRenderPipelineState(
                part.look.color.w == PersonLook.Kind.hair.rawValue ? skins.paintHair : skins.paint)
            let gloved = part.name == "Hands" && clothes.gloves
            encoder.set(gloved ? skins.glove.look : part.look.dressed(part.name, in: clothes), at: 2)
            encoder.set(
                Cloth(
                    sway: (sway[0], sway[1], sway[2], sway[3]),
                    kind: part.name == "Shirt" ? 1 : ["Jacket", "Cuff"].contains(part.name) ? 2 : 0), at: 15)
            encoder.setFragmentTexture(part.color, index: 0)
            encoder.setFragmentTexture(gloved ? skins.glove.weave : part.weave, index: 1)
            mesh.draw(encoder, triangles: part.triangles)
        }
    }

    func castShadows(_ encoder: MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(skins.cast)
        encoder.setCullMode(.none)
        bind(encoder, now, at: 5)
        encoder.set(folds, at: 8)
        encoder.setVertexBuffer(shapes, offset: creases, index: 13)
        for part in parts where part.level == max(1, level) && isShown(part.name) {
            mesh.draw(encoder, triangles: part.triangles)
        }
    }
}
