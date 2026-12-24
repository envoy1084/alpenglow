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
        /// The kayak cannot approach within 30 metres, so omit the finest mesh.
        var farOnly: Bool?
        /// A second mesh with window reveals, balconies and small maps.
        var medium: Bool?
        /// A street cell can lose its outermost pieces or even all its fences in the distant mesh.
        var bounds: Model.Bounds?
        /// Degrees its front is raised.
        var pitch: Float?
    }

    private struct Standing {
        /// Name of its close-up model. Missing for hamlets and for what is only seen from afar.
        let near: String?
        let medium: String?
        let far: Model
        let place: Matrix
        let middle: V3
        let bounds: Model.Bounds
        let reach: Float
        let wetLine: Float
        let members: [Standing]

        /// A hamlet without members is itself a low-cost silhouette.
        var closeUp: Float { near?.hasPrefix("Hamlet") == true ? reach * 14 + 12 : 30 }
    }

    /// A hamlet breaks up into its houses when the eye comes this near to its edge.
    private static let mergeBeyond: Float = 170

    /// Close-up models are fetched this much further out than they show, and kept a little beyond that.
    private static let ahead: Float = 1.22
    private static let behind: Float = 1.4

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
            let model = try models.load(name, distant: true)
            loaded[name] = model
            return model
        }
        func stand(_ place: Place) throws -> Standing {
            let far = try model(place.model + "Far")
            let bounds = place.bounds ?? far.bounds
            let matrix =
                translation(V3(place.position[0], place.position[1], place.position[2]))
                * rotation(-place.heading * .pi / 180, [0, 1, 0])
                * rotation((place.pitch ?? 0) * .pi / 180, [1, 0, 0])
            return Standing(
                near: place.members == nil && place.farOnly != true ? place.model : nil,
                medium: place.medium == true ? place.model + "Mid" : nil, far: far,
                place: matrix,
                middle: simd_make_float3(matrix * V4((bounds.low + bounds.high) / 2, 1)),
                bounds: bounds, reach: length((bounds.high - bounds.low) / 2), wetLine: place.wetLine ?? -10,
                members: try (place.members ?? []).map(stand))
        }
        for list in lists.filter({ $0.pathExtension == "json" }).sorted(by: { $0.path < $1.path }) {
            standing += try JSONDecoder().decode([Place].self, from: Data(contentsOf: list)).map(stand)
        }
    }

    /// What is large enough to see from the eye, far models once their detail is under a pixel or two.
    func objects(eye: V3, sides: ViewSides, lamp: Float) throws -> [ModelRenderer.Placed] {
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
                let now = translation(-eye) * shown.place
                let localEye = -simd_make_float3(now.transpose * V4(simd_make_float3(now.columns.3), 0))
                let gap = shown.bounds.distance(to: localEye)
                func fetch(_ name: String?, within limit: Float, distant: Bool = false) throws -> Model? {
                    guard let name, gap < limit * Self.behind else { return nil }
                    wanted.insert(name)
                    guard gap < limit * Self.ahead else { return nil }
                    let model = try shelf.model(name, waiting: jumped && gap < limit, distant: distant)
                    return gap < limit ? model : nil
                }
                // Shadows and the lake use the distant shell. Give turns a margin before a close
                // mesh enters the view, without loading the entire street behind the camera.
                let ahead = sides.sees(shown.middle - eye, reach: shown.reach + 4 + range * 0.35)
                let near = ahead ? try fetch(shown.near, within: shown.closeUp) : nil
                let medium = try fetch(shown.medium, within: 150, distant: true)
                var placed = ModelRenderer.Placed(
                    model: near ?? medium ?? shown.far, far: shown.far, now: now,
                    before: now, lamp: lamp, wetLine: shown.wetLine)
                // The two shells have different baked shade. Exchange their coverage over the last six metres.
                if near != nil, shown.closeUp == 30, gap > 24 {
                    let fraction = (30 - gap) / 6
                    placed.coverage = fraction * fraction * (3 - 2 * fraction)
                    result.append(
                        .init(
                            model: medium ?? shown.far, far: shown.far, now: now, before: now, lamp: lamp,
                            wetLine: shown.wetLine, coverage: -placed.coverage))
                }
                result.append(placed)
                guard let near, !near.panels.isEmpty else { continue }
                for panel in near.panels {
                    let centre = simd_make_float3(now * V4((panel.low + panel.high) * 0.5, 1))
                    guard sides.sees(centre, reach: length(panel.high - panel.low) * 0.5 + 5) else { continue }
                    let gap = panel.distanceToFace(localEye)
                    guard gap < 17 else { continue }
                    wanted.insert(panel.name)
                    guard gap < 14, let model = try shelf.model(panel.name, waiting: jumped && gap < 11),
                        gap < 11
                    else { continue }
                    result.append(
                        .init(
                            model: model, far: model, now: now, before: now, wetLine: shown.wetLine, relief: true))
                }
            }
        }
        shelf.turn(keeping: wanted)
        return result
    }
}
