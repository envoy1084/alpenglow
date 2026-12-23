import EngineCore
import Foundation
import simd

/// Paddle held or sculled against moving water, right side. Angles in radians, trunk turn in degrees.
enum Hold {
    typealias Shape = (paddle: PaddlePose, trunk: Float)

    /// The way up a shaft that rests just above the gunwale beside the seat, from a blade out on the water.
    private static func overGunwale(_ blade: V3, at z: Float, above: Float = 0) -> V3 {
        V3(0.33, 0.335 + above, z) - blade
    }

    /// Shaft in a vertical plane beside the hull, top hand out over the water at the shoulder, blade trailing on edge.
    /// `pitch` turns the blade up to 26 degrees: 1 pries off the hull and turns the bow to the paddle side,
    /// -1 draws and turns it away.
    static func sternRudder(_ pitch: Float) -> Shape {
        let slant = -0.10 * pitch
        let up = normalize(V3(slant, 0.62, -0.78))
        let a = 0.46 * pitch
        let rise = normalize(cross(up, [1, 0, 0]))
        return (
            PaddlePose(
                blade: [0.47, -0.17, 0.84], up: up,
                face: V3(-1, 0, 0) * cos(a) + (rise.z > 0 ? rise : -rise) * sin(a),
                side: .right), 50
        )
    }

    /// Blade upright beside the knee, top arm across the forehead. `pitch` opens or closes it by up to 26 degrees.
    static func bowRudder(_ pitch: Float) -> Shape {
        let a = 0.12 + pitch * 0.45
        return (
            PaddlePose(
                blade: [0.58, -0.27, -0.62], up: [-0.40, 0.87, 0.28], face: [-cos(a), 0, sin(a)], side: .right), 34
        )
    }

    /// Back face down, knuckles down, elbows over the shaft, leading edge up 14 degrees so it skims.
    /// `press` pushes the blade from the surface to 0.3 m, over the gunwale as a lever.
    static func lowBrace(_ press: Float) -> Shape {
        let blade = V3(1.10, 0.01 - 0.30 * press, 0.16)
        return (
            PaddlePose(
                blade: blade, up: overGunwale(blade, at: -0.10), face: [0, cos(0.25), sin(0.25)], side: .right), 16
        )
    }

    /// Power face down, elbows low and in, hands under chin height.
    static func highBrace(_ press: Float) -> Shape {
        let blade = V3(1.06, -0.36 * press, -0.12)
        return (
            PaddlePose(
                blade: blade, up: overGunwale(blade, at: -0.34, above: 0.05), face: [0, -1, 0.05], side: .right),
            10
        )
    }

    /// Back of the blade skims beside the hip with its leading edge up 37 degrees, so the boat's own way carries it.
    static let lowBraceTurn: Shape = (
        PaddlePose(
            blade: [1.00, -0.03, 0.42], up: overGunwale([1.00, -0.03, 0.42], at: 0.10),
            face: [0, cos(0.65), sin(0.65)],
            side: .right),
        30
    )

    /// Figure of eight along the hull. The leading edge opens away from the boat, so lift pulls the boat over.
    static func scullingDraw(_ turn: Float) -> Shape {
        let a = 0.42 * cos(turn)
        return (
            PaddlePose(
                blade: [0.70, -0.33, -0.06 + 0.26 * sin(turn)], up: [-0.24, 0.97, 0.06 * sin(turn)],
                face: [-cos(a), 0, sin(a)], side: .right), 40
        )
    }

    /// The same eight laid flat on the water far out: steady support for a boat held on its side.
    /// `press` pushes it down when the boat falls all the same.
    static func scullingBrace(_ turn: Float, _ press: Float) -> Shape {
        let a = 0.34 * cos(turn)
        let blade = V3(1.08, -0.10 - 0.26 * press, -0.10 + 0.36 * sin(turn))
        return (
            PaddlePose(
                blade: blade, up: overGunwale(blade, at: -0.28, above: 0.02), face: [0, -cos(a), sin(a)],
                side: .right),
            14
        )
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
        PaddlePose(centre: [0.44, 0.34, -0.38], axis: [0.06, 0.05, -0.99], face: [0, -1, 0]), -20
    )
}
