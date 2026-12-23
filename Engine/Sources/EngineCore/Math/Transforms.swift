import Foundation
import simd

public typealias V3 = SIMD3<Float>
public typealias V4 = SIMD4<Float>
public typealias Matrix = simd_float4x4
public let identity = matrix_identity_float4x4
@inlinable public func translation(_ p: V3) -> Matrix {
    var result = identity
    result.columns.3 = V4(p, 1)
    return result
}

@inlinable public func rotation(_ angle: Float, _ axis: V3) -> Matrix {
    Matrix(simd_quatf(angle: angle, axis: axis))
}

@inlinable public func view(_ eye: V3, _ forward: V3, _ up: V3 = [0, 1, 0]) -> Matrix {
    let back = -normalize(forward)
    let verticalAxis: V3 = abs(dot(up, back)) > 0.9999 ? (abs(back.z) < 0.99 ? [0, 0, 1] : [1, 0, 0]) : up
    let right = normalize(cross(verticalAxis, back))
    let vertical = cross(back, right)
    return Matrix(
        V4(right, -dot(right, eye)), V4(vertical, -dot(vertical, eye)), V4(back, -dot(back, eye)), [0, 0, 0, 1]
    ).transpose
}

/// Right-handed Metal projection with a vertical field of view in degrees.
@inlinable public func perspective(_ fov: Float, _ aspect: Float, near: Float, far: Float) -> Matrix {
    precondition(near > 0 && far > near && aspect > 0 && fov > 0 && fov < 180)
    let f = 1 / tan(fov * .pi / 360)
    let z: Float = far / (near - far)
    return Matrix([f / aspect, 0, 0, 0], [0, f, 0, 0], [0, 0, z, -1], [0, 0, near * z, 0])
}

@inlinable public func ease(_ fraction: Float) -> Float {
    let t = min(1, max(0, fraction))
    return t * t * (3 - 2 * t)
}

@inlinable public func angleDelta(_ angle: Float) -> Float { atan2(sin(angle), cos(angle)) }

@inlinable public func mix(_ a: Float, _ b: Float, t: Float) -> Float { a + (b - a) * t }
