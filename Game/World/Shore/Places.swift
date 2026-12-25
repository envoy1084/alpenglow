import Foundation
import simd

/// A named place around the lake. See Art/Lake/places.py.
struct Place: Decodable, Equatable {
    let name: String
    let kind: String
    let x: Float
    let z: Float
    /// Its name is shown when the kayak comes this close, in metres. Peaks are 0: they only mark the horizon.
    let within: Float

    var spot: SIMD2<Float> { [x, z] }
    var isPeak: Bool { kind == "Peak" }

    static func load(_ resources: URL) throws -> [Place] {
        try JSONDecoder().decode(
            [Place].self, from: Data(contentsOf: resources.appendingPathComponent("Data/Places.json")))
    }
}

/// Where a trip can begin.
struct Start: Equatable {
    let name: String
    let note: String
    let place: SIMD2<Float>
    /// Compass heading in radians.
    let heading: Float
    /// The shore to follow from there, when that is what the trip is for.
    var way: [SIMD2<Float>] = []

    static let all = [
        Start(
            name: "The wooded bank", note: "Quiet water between the island and the forest", place: [-60, 30],
            heading: 4.1),
        Start(
            name: "Iseltwald", note: "Off the village, with the long lake ahead", place: [-960, 455], heading: 4.1),
        Start(
            name: "Giessbach", note: "Below the falls, looking back down the lake", place: [3300, -2090],
            heading: 4.25),
        Start(
            name: "Bönigen", note: "The western end of the lake, with the hotel ahead", place: [-5740, 3085],
            heading: 4.2),
        Start(
            name: "The long way",
            note: "Five kilometres along the wooded shore, with nobody to keep up with",
            place: [-690, 318], heading: 1.17,
            way: [
                [-690, 318], [-420, 170], [-60, -30], [256, 60], [640, -290], [1240, -700], [1950, -1130],
                [2330, -1330], [3300, -2090],
            ]),
    ]
}
