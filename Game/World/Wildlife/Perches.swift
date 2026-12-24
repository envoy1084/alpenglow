import EngineCore
import Foundation
import simd

extension Settler {
    /// The contact points are local to the timber deck and pile caps in Art/Waterfront.
    func perches(_ assets: URL) throws -> [Band] {
        struct Structure: Decodable {
            let model: String
            let position: [Float]
            let heading: Float

            func point(_ x: Float, _ y: Float, _ z: Float) -> V3 {
                V3(position[0], position[1], position[2])
                    + bodyAttitude(yaw: heading * .pi / 180).act(V3(x, y, z))
            }
        }

        let file = assets.appendingPathComponent("Structures/waterfront.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let places = try JSONDecoder().decode([Structure].self, from: Data(contentsOf: file))
        var birds: [Band] = []
        for place in places {
            switch place.model {
            case "LandingIseltwald":
                let caps = [-10.95, 10.95, -3.65, 7.30].map { place.point(Float($0), 3.21, -0.42) }
                birds.append(
                    BankBird(
                        .cormorant, model: "Cormorant", .dry, .cormorant, stand: 0.229, wary: 6,
                        perches: caps, range: 240, seed: Seed(value: 392)))
            case "JettyRental":
                let deck = [place.point(-0.45, 0.95, -16.6), place.point(0, 0.95, -6.0)]
                birds.append(
                    BankBird(
                        .wagtail, model: "Wagtail", .jetty, .wagtail, stand: 0.0545, wary: 4,
                        perches: deck, range: 65, seed: Seed(value: 71)))
            default: continue
            }
        }
        return birds
    }
}
