import EngineCore
import Foundation
import simd

/// Room coordinates are metres right, towards the doors and up, as in the Blender scene.
final class Boathouse {
    static let origin = V3(-862, 0, 494)
    static let forward = V3(-0.96, 0, 0.28)
    static let right = V3(-0.28, 0, -0.96)
    static let heading = atan2(forward.x, -forward.z)
    static let axes = Matrix(V4(right, 0), V4(forward, 0), [0, 1, 0, 0], V4(origin, 1))
    /// Where the kayak lies in the room.
    static let slip = SIMD2<Float>(0.22, -0.95)
    static let berth = world(V3(slip.x, slip.y, 0))
    static let bearing = heading - 1.5 * .pi / 180

    static func world(_ p: V3) -> V3 { origin + right * p.x + forward * p.y + V3(0, p.z, 0) }

    static func local(_ p: V3) -> V3 {
        let d = p - origin
        return V3(dot(d, right), dot(d, forward), d.y)
    }

    /// The kayak as it waits in the slip, bow to the doors.
    static let start = Start(
        name: "The boathouse", note: "Out through the doors, and the whole lake lies ahead",
        place: SIMD2(berth.x, berth.z), heading: bearing)

    /// Keeps an eye that walks round the boat inside the walls, over the planks and clear of the table.
    static func inside(_ place: V3) -> V3 {
        var p = simd_clamp(local(place), V3(-3.4, -7.8, 0.45), V3(3.4, 1.25, 2.7))
        if abs(p.x) > 1.5 || p.y < -4.5 { p.z = max(p.z, 0.75) }
        if p.x < -1.35, p.y > -2.7, p.y < -0.8 { p.z = max(p.z, 1.85) }
        return world(p)
    }

    // MARK: The carved lake

    /// The middle of the carving in the room, and its size in metres. See Art/Boathouse/relief.py.
    private static let table = V3(-2.62, -1.75, 1.22)
    private static let tableSize = SIMD2<Float>(1.95, 1.95 * 8600 / 16600)
    private static let tableScale = tableSize.x / 16600
    /// Height of the pins over the table.
    static let pin: Float = 0.112

    private static func carved(_ place: SIMD2<Float>) -> SIMD2<Float> {
        let d = place - SIMD2(350, -1150)
        let turn = 33 * Float.pi / 180
        return SIMD2(d.x * cos(turn) - d.y * sin(turn), -d.x * sin(turn) - d.y * cos(turn)) * tableScale
    }

    static func isOnTable(_ place: SIMD2<Float>) -> Bool {
        let p = abs(carved(place))
        return p.x < tableSize.x * 0.49 && p.y < tableSize.y * 0.48
    }

    /// A place of the lake on the tilted table, in the world. `above` is in metres over the lake, `lift` over the table.
    static func onTable(_ place: SIMD2<Float>, above: Float = 0, lift: Float = 0) -> V3 {
        let p = carved(place)
        let height = above * tableScale * 1.25 + lift
        let tilt = 17 * Float.pi / 180
        return world(
            table + V3(p.x, p.y * cos(tilt) - height * sin(tilt), p.y * sin(tilt) + height * cos(tilt)))
    }

    /// Middles of the photographs on the wall by the doors, from the upper left to the lower right.
    static let prints: [V3] = [
        [-3.357, 1.568, 2.400], [-2.753, 1.568, 2.406], [-2.194, 1.568, 2.406], [-3.306, 1.568, 2.050],
        [-2.771, 1.568, 2.031], [-2.193, 1.568, 2.047], [-3.316, 1.568, 1.659], [-2.778, 1.568, 1.675],
        [-2.213, 1.568, 1.663],
    ]

    enum Lamp: Int, CaseIterable { case table, boat, wall, bench }
    var tied = false
    var lamps = V4.zero
    /// Angle around the table in radians from its right edge, height in metres above its centre.
    var sunLamp: (angle: Float, height: Float)?
    /// Mist, clouds, rain and autumn over the carved lake, each 0 to 1.
    private(set) var tableSky = V4.zero

    /// The weather of a trip gathers over the table within a second.
    func gather(_ weather: Weather?, _ dt: Float, atOnce: Bool) {
        let sky = weather.map { V4($0.mist, $0.clouds, $0.rain, $0.autumn) } ?? .zero
        tableSky += (sky - tableSky) * (atOnce ? 1 : 1 - exp(-dt * 3))
    }

    /// The four positions of the trial lamp, following its arc continuously through the west.
    func lightRelief(hour: Float) {
        let stops: [(hour: Float, angle: Float, height: Float)] = [
            (6 + 40 / 60, 0.095, 0.55), (12, -1.249, 1.55), (18 + 40 / 60, -3.022, 0.62),
            (21 + 20 / 60, -3.382, 0.36),
        ]
        for (a, b) in zip(stops, stops.dropFirst()) {
            let t = min(1, max(0, (hour - a.hour) / (b.hour - a.hour)))
            sunLamp = (a.angle + t * (b.angle - a.angle), a.height + t * (b.height - a.height))
            if hour <= b.hour { break }
        }
    }

    var doors: Float = 1 {
        didSet {
            doors = min(1, max(0, doors))
            leaves = Self.leaves(doors)
        }
    }
    private(set) var leaves = leaves(1)

    /// The leaves swing out over the water. Their render and contact transforms share the hinge.
    static func hinge(side: Float, doors: Float) -> Matrix {
        let pivot = V3(side * 1.53, 1.63, 0)
        let swing = rotation(-side * doors * 92 * .pi / 180, [0, 0, 1])
        return translation(pivot) * swing * translation(-pivot)
    }

    private static func leaves(_ doors: Float) -> [Obstacle] {
        [-1, 1].map { (side: Float) in
            let turn = hinge(side: side, doors: doors)
            let centre = simd_make_float3(turn * V4(side * 0.77, 1.615, 1.615, 1))
            return Obstacle(
                position: world(centre), halfExtents: [0.75, 1.515, 0.03],
                heading: heading + side * doors * 92 * .pi / 180)
        }
    }

    static let structure: [Obstacle] = {
        var boxes: [Obstacle] = []
        func add(_ p: V3, _ size: V3) {
            boxes.append(
                Obstacle(position: world(p), halfExtents: V3(size.x, size.z, size.y) / 2, heading: heading))
        }
        for side: Float in [-1, 1] {
            add([side * 3.72, -3.3, 1.45], [0.026, 9.8, 3.1])
            add([side * 2.635, 1.6, 1.45], [2.17, 0.026, 3.1])
            add([side * 2.595, -1.55, 0.30], [2.21, 6.30, 0.24])
            for y: Float in [-4.6, -2.6, -0.5, 1.5] {
                add([side * 1.57, y, -0.31], [0.17, 0.17, 1.38])
            }
            for y: Float in [-8.1, -5.7, -3.2, -0.8, 1.52] {
                add([side * 3.62, y, -0.31], [0.20, 0.20, 1.38])
            }
        }
        add([0, -8.2, 1.45], [7.4, 0.026, 3.1])
        add([0, -6.415, 0.30], [7.4, 3.57, 0.24])
        return boxes
    }()

    struct Camera: Equatable {
        let from, to: V3
        let fov: Float
        var shift = SIMD2<Float>.zero

        var eye: Eye {
            Eye(position: world(from), forward: normalize(world(to) - world(from)), fov: fov, shift: shift)
        }
    }

    enum View: String {
        case main, table, map, boat, wall, doors, set, seat, bench

        var camera: Camera {
            switch self {
            case .main: Camera(from: [-0.75, -7.3, 1.82], to: [-0.75, 1.5, 1.50], fov: 46, shift: [-0.10, 0])
            case .table:
                Camera(from: [-2.57, -3.55, 2.24], to: [-2.59, -1.77, 1.20], fov: 44, shift: [0, -0.085])
            case .map: Camera(from: [-2.6, -3.30, 2.42], to: [-2.61, -1.84, 1.34], fov: 41)
            case .boat: Camera(from: [2.05, 1, 1.75], to: [-0.30, -1.35, 0.20], fov: 48, shift: [-0.07, 0])
            case .wall: Camera(from: [-2.45, -0.75, 1.95], to: [-2.75, 1.6, 1.98], fov: 44, shift: [-0.17, 0])
            case .doors: Camera(from: [0, -5.2, 1.6], to: [0, 1.5, 1.62], fov: 46)
            case .set: Camera(from: [-1.35, -3.3, 1.72], to: [-1, 1.5, 1.62], fov: 46, shift: [-0.15, 0])
            case .seat: Camera(from: [0.19, -1.28, 0.92], to: [0.12, 3, 0.62], fov: 58)
            case .bench: Camera(from: [2.36, -0.96, 1.73], to: [2.77, 1.28, 1.60], fov: 46)
            }
        }
    }
}
