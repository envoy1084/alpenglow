import EngineCore
import Foundation
import simd

/// Paddle held or sculled against moving water, right side. Angles in radians, trunk turn in degrees.
enum Hold {
    typealias Shape = (paddle: PaddlePose, trunk: Float)

    /// A working blade, the way up the shaft from it and the trunk's turn, where shoulders, elbows and wrists are at
    /// ease. Found by moving the poses of the manuals until no joint strained.
    private struct Place {
        var blade: V3
        var up: V3
        var trunk: Float

        func mixed(_ other: Place, _ share: Float) -> Place {
            Place(
                blade: mix(blade, other.blade, t: share), up: mix(up, other.up, t: share),
                trunk: mix(trunk, other.trunk, t: share))
        }

        func facing(_ face: V3) -> Shape { (PaddlePose(blade: blade, up: up, face: face, side: .right), trunk) }
    }

    /// Shaft in a vertical plane beside the hull, top hand out over the water at the shoulder, blade trailing on edge.
    /// `pitch` turns the blade up to 26 degrees: 1 pries off the hull and turns the bow to the paddle side,
    /// -1 draws and turns it away.
    static func sternRudder(_ pitch: Float) -> Shape {
        let place = Place(
            blade: [0.47, -0.17, 0.84], up: normalize([0.05 - 0.02 * pitch, 0.58, -0.82]), trunk: 54)
        let a = 0.46 * pitch
        let rise = normalize(cross(place.up, [1, 0, 0]))
        return place.facing(V3(-1, 0, 0) * cos(a) + (rise.z > 0 ? rise : -rise) * sin(a))
    }

    /// Blade upright beside the knee, top arm across the forehead. `pitch` opens its leading edge by up to 30 degrees,
    /// so the water it meets pulls the bow over to it, or closes it and pushes the bow away.
    static func bowRudder(_ pitch: Float) -> Shape {
        let a = 0.06 + pitch * 0.46
        return Place(blade: [0.56, -0.23, -0.56], up: [-0.43, 0.87, 0.24], trunk: 11).facing([-cos(a), 0, -sin(a)])
    }

    /// Blade upright beside the hip, still, while the boat runs on. An open blade pulls the whole boat sideways.
    static func hangingDraw(_ pitch: Float) -> Shape {
        let a = 0.26 + pitch * 0.30
        return Place(blade: [0.62, -0.30, -0.08], up: [-0.40, 0.91, -0.10], trunk: 38).facing([
            -cos(a), 0, -sin(a),
        ])
    }

    /// Blade square to the water beside the hip: the brake.
    static let holdWater = Place(blade: [0.79, -0.17, 0.08], up: [-0.62, 0.70, -0.36], trunk: 24).facing([0, 0, 1])

    /// Back face down, knuckles down, elbows over the shaft, leading edge up 14 degrees so it skims.
    /// `press` pushes the blade from the surface to 0.27 m, over the gunwale as a lever.
    static func lowBrace(_ press: Float) -> Shape {
        Place(blade: [1.06, 0.02, 0.16], up: [-0.78, 0.43, -0.45], trunk: 20)
            .mixed(Place(blade: [0.94, -0.24, 0.16], up: [-0.62, 0.65, -0.44], trunk: 23), press)
            .facing([0, cos(0.25), sin(0.25)])
    }

    /// Power face down, elbows low and in, hands under chin height.
    static func highBrace(_ press: Float) -> Shape {
        Place(blade: [1.02, 0.01, -0.11], up: [-0.84, 0.48, -0.24], trunk: 12)
            .mixed(Place(blade: [0.88, -0.29, -0.09], up: [-0.54, 0.81, -0.21], trunk: 14), press)
            .facing([0, -1, 0.05])
    }

    /// Back of the blade skims beside the hip with its leading edge up 37 degrees, so the boat's own way carries it.
    static let lowBraceTurn = Place(blade: [0.98, -0.03, 0.41], up: [-0.64, 0.45, -0.62], trunk: 34)
        .facing([0, cos(0.65), sin(0.65)])

    /// Figure of eight along the hull. The leading edge opens away from the boat, so lift pulls the boat over.
    static func scullingDraw(_ turn: Float) -> Shape {
        let a = 0.42 * cos(turn)
        return Place(blade: [0.65, -0.30, -0.28], up: [-0.44, 0.90, -0.01], trunk: 26)
            .mixed(Place(blade: [0.70, -0.32, 0.20], up: [-0.30, 0.95, 0.12], trunk: 43), 0.5 + 0.5 * sin(turn))
            .facing([-cos(a), 0, sin(a)])
    }

    /// The eight with its leading edge turned in, so lift pushes the boat away.
    static func scullingPry(_ turn: Float) -> Shape {
        let a = 0.42 * cos(turn)
        return Place(blade: [0.60, -0.30, -0.27], up: [-0.39, 0.92, 0.03], trunk: 28)
            .mixed(Place(blade: [0.64, -0.32, 0.20], up: [-0.28, 0.95, 0.12], trunk: 43), 0.5 + 0.5 * sin(turn))
            .facing([-cos(a), 0, -sin(a)])
    }

    /// The same eight laid flat on the water far out: steady support for a boat held on its side.
    /// `press` pushes it down when the boat falls all the same.
    static func scullingBrace(_ turn: Float, _ press: Float) -> Shape {
        let a = 0.34 * cos(turn)
        var place = Place(blade: [0.94, -0.06, -0.40], up: [-0.77, 0.63, 0.03], trunk: 7)
            .mixed(Place(blade: [1.00, -0.08, 0.25], up: [-0.64, 0.55, -0.53], trunk: 22), 0.5 + 0.5 * sin(turn))
        place.blade.y -= 0.24 * press
        place.up.y += 0.20 * press
        return place.facing([0, -cos(a), sin(a)])
    }

    /// Paddle across the lap, ready.
    static let rest: Shape = (
        PaddlePose(centre: [0, 0.42, -0.36], axis: [1, -0.03, 0.02], face: [0, 0.25, 1]), 0
    )
    /// Shaft laid on the coaming, hands loose, one blade dipping.
    static let idle: Shape = (
        PaddlePose(centre: [0.05, 0.38, -0.32], axis: [1, -0.09, 0.05], face: [0, 0.75, 0.66]), 3
    )
    /// Upside down: paddle hugged along the deck.
    static let hugged: Shape = (
        PaddlePose(centre: [0.40, 0.36, -0.44], axis: [0.16, 0.05, -0.98], face: [0, -1, 0]), -14
    )
}
