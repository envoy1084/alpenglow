import EngineCore
import Foundation
import simd

/// A place that looks its best at one time of the day. Nothing on the lake or the map tells of it.
struct PhotoSpot: Decodable {
    let at: SIMD2<Float>
    let within: Float
    let hours: [Float]

    func isRight(at place: SIMD2<Float>, _ weather: Weather) -> Bool {
        hours.count == 2 && weather.hour >= hours[0] && weather.hour <= hours[1] && weather.rain < 0.1
            && weather.clouds < 0.8 && distance(place, at) < within
    }

    static func load(_ resources: URL) throws -> [PhotoSpot] {
        try JSONDecoder().decode(
            [PhotoSpot].self, from: Data(contentsOf: resources.appendingPathComponent("Data/Spots.json")))
    }
}
