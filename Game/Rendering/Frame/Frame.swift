import EngineCore
import simd

/// Values every shader reads. Mirrors `Frame` in Shaders/Frame/Frame.h field for field.
struct Frame {
    var clip = identity
    var previous = identity
    var eye = V4.zero
    var right = V4.zero
    var up = V4.zero
    var forward = V4.zero
    var size = V4.zero
    var jitter = V4.zero
    var sun = V4.zero
    var sunlight = V4.zero
    var wind = V4.zero
    var air = V4.zero
    var cascade = (V4.zero, V4.zero, V4.zero, V4.zero)
    var sunRight = V4.zero
    var sunUp = V4.zero
    var wake = V4.zero
    var cloud = V4.zero
    var high = V4(repeating: 1)
    var night = V4.zero
    var day = V4.zero
    var boat = identity
    var steamer = V4.zero
    var wash = V4.zero
    var veil = V4.zero
    var mirror = identity
    var squall = V4.zero
    var lens = V4.zero
    var year = V4.zero
    var squareRight = (V4.zero, V4.zero, V4.zero, V4.zero)
    var squareUp = (V4.zero, V4.zero, V4.zero, V4.zero)
    var squareSun = (V4.zero, V4.zero, V4.zero, V4.zero)
}

/// Reversed depth with no far plane keeps the kayak and the far summits equally sharp.
enum Lens {
    static let near: Float = 0.05

    static func projection(fov: Float, aspect: Float) -> Matrix {
        let f = 1 / tan(fov * .pi / 360)
        return Matrix([f / aspect, 0, 0, 0], [0, f, 0, 0], [0, 0, 0, -1], [0, 0, near, 0])
    }
}
