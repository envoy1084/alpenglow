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
        /// Degrees its front is raised.
        var pitch: Float?
    }

    private struct Standing {
        let near, far: Model
        let place: Matrix
        let middle: V3
        let wetLine: Float
    }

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
        for list in lists.filter({ $0.pathExtension == "json" }).sorted(by: { $0.path < $1.path }) {
            for place in try JSONDecoder().decode([Place].self, from: Data(contentsOf: list)) {
                let near = try model(place.model)
                let matrix =
                    translation(V3(place.position[0], place.position[1], place.position[2]))
                    * rotation(-place.heading * .pi / 180, [0, 1, 0])
                    * rotation((place.pitch ?? 0) * .pi / 180, [1, 0, 0])
                standing.append(
                    Standing(
                        near: near, far: try model(place.model + "Far"), place: matrix,
                        middle: simd_make_float3(matrix * V4(near.middle, 1)), wetLine: place.wetLine ?? -10))
            }
        }
    }

    /// What is large enough to see from the eye, far models once their detail is under a pixel or two.
    func objects(eye: V3, lamp: Float) -> [ModelRenderer.Placed] {
        let shift = translation(-eye)
        return standing.compactMap { item in
            let distance = length(item.middle - eye)
            guard item.near.reach / max(distance, 1) > 0.0012 else { return nil }
            let now = shift * item.place
            return ModelRenderer.Placed(
                model: distance > item.near.reach * 14 + 12 ? item.far : item.near, far: item.far, now: now,
                before: now,
                lamp: lamp, wetLine: item.wetLine)
        }
    }
}
