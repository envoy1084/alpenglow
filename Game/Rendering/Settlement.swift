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
        /// Missing for hamlets and for what is only seen from afar.
        let near: Model?
        let far: Model
        let place: Matrix
        let middle: V3
        let wetLine: Float
        let members: [Standing]

        var reach: Float { far.reach }
    }

    /// A hamlet breaks up into its houses when the eye comes this near to its edge.
    private static let mergeBeyond: Float = 170

    private var standing: [Standing] = []

    init(_ models: ModelRenderer, assets: URL) throws {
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
                near: place.members == nil && place.farOnly != true ? try model(place.model) : nil, far: far,
                place: matrix,
                middle: simd_make_float3(matrix * V4(far.middle, 1)), wetLine: place.wetLine ?? -10,
                members: try (place.members ?? []).map(stand))
        }
        for list in lists.filter({ $0.pathExtension == "json" }).sorted(by: { $0.path < $1.path }) {
            standing += try JSONDecoder().decode([Place].self, from: Data(contentsOf: list)).map(stand)
        }
    }

    /// What is large enough to see from the eye, far models once their detail is under a pixel or two.
    func objects(eye: V3, lamp: Float) -> [ModelRenderer.Placed] {
        standing.flatMap { item -> [ModelRenderer.Placed] in
            let close = distance(item.middle, eye) - item.reach < Self.mergeBeyond
            guard close, !item.members.isEmpty else {
                return [Self.placed(item, eye: eye, lamp: lamp)].compactMap { $0 }
            }
            return item.members.compactMap { Self.placed($0, eye: eye, lamp: lamp) }
        }
    }

    private static func placed(_ item: Standing, eye: V3, lamp: Float) -> ModelRenderer.Placed? {
        let range = distance(item.middle, eye)
        guard item.reach / max(range, 1) > 0.0012 else { return nil }
        let now = translation(-eye) * item.place
        let near = range > item.reach * 14 + 12 ? nil : item.near
        return ModelRenderer.Placed(
            model: near ?? item.far, far: item.far, now: now, before: now, lamp: lamp,
            wetLine: item.wetLine)
    }
}
