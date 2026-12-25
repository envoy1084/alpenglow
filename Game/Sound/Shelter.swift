import EngineCore
import Foundation
import simd

/// The boathouses of the waterfront, as rooms open towards the lake.
struct Shelter {
    private struct Placed: Decodable {
        let model: String
        let position: [Float]
        let heading: Float
    }
    private struct Room {
        let door: SIMD2<Float>
        let heading: Float
        let half: Float
        let deep: Float
    }

    private var rooms: [Room] = []

    init(_ assets: URL) throws {
        func read<T: Decodable>(_ path: String, as type: T.Type) throws -> T {
            try JSONDecoder().decode(type, from: Data(contentsOf: assets.appendingPathComponent(path)))
        }
        for place in try read("Structures/waterfront.json", as: [Placed].self)
        where place.model.hasPrefix("Boathouse") {
            // The back wall is the box that spans the house: its width and distance from the door give the room.
            let boxes = try read("Solids/\(place.model).json", as: [[Float]].self)
            guard let back = boxes.filter({ $0[0] == 0 && $0[4] > 1.5 }).max(by: { $0[2] < $1[2] }) else {
                continue
            }
            rooms.append(
                Room(
                    door: [place.position[0], place.position[2]], heading: place.heading * .pi / 180,
                    half: back[3],
                    deep: back[2]))
        }
    }

    /// 0 in the open, rising to 1 a few steps in from the door.
    func cover(_ eye: V3) -> Float {
        guard eye.y < 3.2 else { return 0 }
        // The playable house is built separately from the surveyed waterfront.
        let home = Boathouse.local(eye)
        if abs(home.x) < 3.7, home.y >= -8, home.y < 2.5 {
            return 1 - simd_smoothstep(-1.2, 2.5, home.y)
        }
        return rooms.map { room in
            let offset = SIMD2(eye.x, eye.z) - room.door
            let c = cos(room.heading)
            let s = sin(room.heading)
            let across = abs(offset.x * c + offset.y * s)
            let inward = offset.y * c - offset.x * s
            guard across < room.half, inward < room.deep else { return 0 }
            return simd_smoothstep(-0.6, 2.4, inward)
        }.max() ?? 0
    }
}
