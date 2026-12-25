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
    static let berth = world([0.22, -0.95, 0])
    static let bearing = heading - 1.5 * .pi / 180

    static func world(_ p: V3) -> V3 { origin + right * p.x + forward * p.y + V3(0, p.z, 0) }

    static func local(_ p: V3) -> V3 {
        let d = p - origin
        return V3(dot(d, right), dot(d, forward), d.y)
    }

    enum Lamp: Int, CaseIterable { case table, boat, wall, bench }
    var tied = false
    var lamps = V4.zero
    /// Angle around the table in radians from its right edge, height in metres above its centre.
    var sunLamp: (angle: Float, height: Float)?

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

    struct Camera {
        let from, to: V3
        let fov: Float
        var shift = SIMD2<Float>.zero

        var eye: Eye {
            Eye(position: world(from), forward: normalize(world(to) - world(from)), fov: fov, shift: shift)
        }
    }

    enum View: String {
        case main, table, boat, wall, doors, set, seat, bench

        var camera: Camera {
            switch self {
            case .main: Camera(from: [-0.75, -7.3, 1.82], to: [-0.75, 1.5, 1.50], fov: 46, shift: [-0.10, 0])
            case .table:
                Camera(from: [-2.57, -3.55, 2.24], to: [-2.59, -1.77, 1.20], fov: 44, shift: [0, -0.085])
            case .boat: Camera(from: [2.05, 1, 1.75], to: [-0.30, -1.35, 0.20], fov: 48, shift: [-0.07, 0])
            case .wall: Camera(from: [-2.45, -0.75, 1.95], to: [-2.75, 1.6, 1.98], fov: 44, shift: [-0.02, 0])
            case .doors: Camera(from: [0, -5.2, 1.6], to: [0, 1.5, 1.62], fov: 46)
            case .set: Camera(from: [-1.35, -3.3, 1.72], to: [-1, 1.5, 1.62], fov: 46, shift: [-0.15, 0])
            case .seat: Camera(from: [0.19, -1.28, 0.92], to: [0.12, 3, 0.62], fov: 58)
            case .bench: Camera(from: [2.36, -0.96, 1.73], to: [2.77, 1.28, 1.60], fov: 46)
            }
        }
    }
}
