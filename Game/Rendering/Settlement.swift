import EngineCore
import EngineMetal
import Foundation
import simd

/// Everything built along the shore: houses, jetties, moored boats. Each file in Assets/Structures lists models and where
/// they stand, so a new building needs no code.
final class Settlement {
    private struct Place: Decodable {
        /// Name in Assets/Models. `<model>Far` is its distant version.
        let model: String
        let position: [Float]
        /// Degrees clockwise from north, for the model's -Z side.
        let heading: Float
        var wetLine: Float?
        /// What this one model stands for from afar, such as the houses of a hamlet.
        var members: [Place]?
        /// It never comes near enough to the water to need more than its distant version.
        var farOnly: Bool?
        /// Degrees its front is raised.
        var pitch: Float?
    }

    private struct Standing {
        /// Name of its close-up model. Missing for hamlets and for what is only seen from afar.
        let near: String?
        let far: Model
        let place: Matrix
        let middle: V3
        let wetLine: Float
        let members: [Standing]

        var reach: Float { far.reach }
        /// Its close-up model shows within this distance of its middle.
        func closeUp(_ share: Float) -> Float { (reach * 14 + 12) * share }
    }

    /// A hamlet breaks up into its houses when the eye comes this near to its edge.
    private static let mergeBeyond: Float = 170

    /// Close-up models are fetched this much further out than they show, and kept a little beyond that.
    private static let ahead: Float = 1.35
    private static let behind: Float = 1.6

    private var standing: [Standing] = []
    private let shelf: ModelShelf
    private var lastEye: V3?

    init(_ models: ModelRenderer, assets: URL) throws {
        shelf = ModelShelf(models)
        let folder = assets.appendingPathComponent("Structures")
        let lists =
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var loaded: [String: Model] = [:]
        func model(_ name: String) throws -> Model {
            if let known = loaded[name] { return known }
            let model = try models.load(name)
            loaded[name] = model
            return model
        }
        func stand(_ place: Place) throws -> Standing {
            let far = try model(place.model + "Far")
            let matrix =
                translation(V3(place.position[0], place.position[1], place.position[2]))
                * rotation(-place.heading * .pi / 180, [0, 1, 0])
                * rotation((place.pitch ?? 0) * .pi / 180, [1, 0, 0])
            return Standing(
                near: place.members == nil && place.farOnly != true ? place.model : nil, far: far,
                place: matrix,
                middle: simd_make_float3(matrix * V4(far.middle, 1)), wetLine: place.wetLine ?? -10,
                members: try (place.members ?? []).map(stand))
        }
        for list in lists.filter({ $0.pathExtension == "json" }).sorted(by: { $0.path < $1.path }) {
            standing += try JSONDecoder().decode([Place].self, from: Data(contentsOf: list)).map(stand)
        }
    }

    /// What is large enough to see from the eye, far models once their detail is under a pixel or two.
    /// `detail` is how far off close-up models show, against the usual.
    func objects(eye: V3, lamp: Float, detail: Float) throws -> [ModelRenderer.Placed] {
        // After a jump the picture waits for its models. While paddling they arrive before they are due.
        let jumped = lastEye.map { distance($0, eye) > 60 } ?? true
        lastEye = eye
        var wanted: Set<String> = []
        var result: [ModelRenderer.Placed] = []
        for item in standing {
            let close = distance(item.middle, eye) - item.reach < Self.mergeBeyond
            for shown in close && !item.members.isEmpty ? item.members : [item] {
                let range = distance(shown.middle, eye)
                guard shown.reach / max(range, 1) > 0.0012 else { continue }
                var near: Model?
                let closeUp = shown.closeUp(detail)
                if let name = shown.near, range < closeUp * Self.behind {
                    wanted.insert(name)
                    if range < closeUp * Self.ahead {
                        near = try shelf.model(name, waiting: jumped && range < closeUp)
                    }
                }
                let now = translation(-eye) * shown.place
                result.append(
                    ModelRenderer.Placed(
                        model: range < closeUp ? near ?? shown.far : shown.far, far: shown.far, now: now,
                        before: now, lamp: lamp, wetLine: shown.wetLine))
            }
        }
        try shelf.turn(keeping: wanted)
        return result
    }
}
