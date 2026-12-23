import EngineCore
import Foundation
import simd

/// Paddle held or sculled against moving water, right side. Angles in radians, trunk turn in degrees.
enum Hold {
    typealias Shape = (paddle: PaddlePose, trunk: Float)

    /// Shaft along the keel in a vertical plane, blade trailing on edge. `pitch` 1 pries it off the hull and turns
    /// the bow to the paddle side, -1 pushes the top hand out and turns it away.
    static func sternRudder(_ pitch: Float) -> Shape {
        let slant = -0.42 * pitch
        return (
            PaddlePose(
                blade: [0.46 - 0.12 * slant, -0.19, 0.84], up: [slant, 0.45, -0.88], face: [-0.88, 0, -slant],
                side: .right), 46
        )
    }

    /// Blade upright beside the feet. `pitch` opens or closes it by up to 26 degrees.
    static func bowRudder(_ pitch: Float) -> Shape {
        let a = 0.12 + pitch * 0.45
        return (
            PaddlePose(
                blade: [0.52, -0.24, -0.66], up: [-0.34, 0.90, 0.28], face: [-cos(a), 0, sin(a)], side: .right), 30
        )
    }

    /// Back face down, knuckles down, elbows over the shaft, leading edge up 14 degrees so it skims. `press` pushes the blade from the surface to 0.4 m.
    static func lowBrace(_ press: Float) -> Shape {
        (
            PaddlePose(
                blade: [1.04, 0.01 - 0.38 * press, 0.16], up: [-0.97, 0.22 + 0.3 * press, -0.12],
                face: [0, cos(0.25), sin(0.25)],
                side: .right), 16
        )
    }

    /// Power face down, elbows low and in, hands under chin height.
    static func highBrace(_ press: Float) -> Shape {
        (
            PaddlePose(
                blade: [1.04, 0.00 - 0.44 * press, -0.12], up: [-0.92, 0.38 + 0.3 * press, 0.02],
                face: [0, -1, 0.05], side: .right), 10
        )
    }

    /// Back of the blade skims beside the hip with its leading edge up 14 degrees, so the boat's own way carries it.
    static let lowBraceTurn: Shape = (
        PaddlePose(
            blade: [0.98, -0.03, 0.42], up: [-0.88, 0.26, -0.38], face: [0, cos(0.25), sin(0.25)], side: .right),
        30
    )

    /// Figure of eight along the hull. The leading edge opens away from the boat, so lift pulls the boat over.
    static func scullingDraw(_ turn: Float) -> Shape {
        let a = 0.42 * cos(turn)
        return (
            PaddlePose(
                blade: [0.66, -0.28, -0.06 + 0.26 * sin(turn)], up: [-0.12, 0.99, 0.06 * sin(turn)],
                face: [-cos(a), 0, sin(a)], side: .right), 40
        )
    }

    /// The same eight laid flat on the water far out: steady support for a boat held on its side.
    static func scullingBrace(_ turn: Float) -> Shape {
        let a = 0.34 * cos(turn)
        return (
            PaddlePose(
                blade: [1.08, -0.10, -0.10 + 0.36 * sin(turn)], up: [-0.93, 0.36, 0.20 * sin(turn)],
                face: [0, -cos(a), sin(a)], side: .right), 14
        )
    }

    /// Paddle across the lap, ready.
    static let rest: Shape = (
        PaddlePose(centre: [0, 0.37, -0.40], axis: [1, -0.03, 0.02], face: [0, 0.25, 1]), 0
    )
    /// Shaft laid on the coaming, hands loose, one blade dipping.
    static let idle: Shape = (
        PaddlePose(centre: [0.05, 0.31, -0.34], axis: [1, -0.09, 0.05], face: [0, 0.75, 0.66]), 3
    )
    /// Upside down: paddle hugged along the deck.
    static let hugged: Shape = (
        PaddlePose(centre: [0.26, 0.20, -0.42], axis: [0.35, 0.05, -0.94], face: [0, -1, 0]), -20
    )
}
