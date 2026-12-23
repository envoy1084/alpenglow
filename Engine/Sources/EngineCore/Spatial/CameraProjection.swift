import Foundation
import simd

/// Rendering, mouse input and projected labels share a right-handed camera.
/// Normalized device coordinates have +Y up and the screen centre at zero.
public struct CameraProjection {
    public let eye: V3
    public let forward: V3
    public let right: V3
    public let up: V3
    public let fov: Float
    public let aspect: Float
    private let halfSize: SIMD2<Float>

    public init(eye: V3, forward: V3, up: V3, fov: Float, aspect: Float) {
        precondition(fov > 0 && fov < 180 && aspect > 0)
        self.eye = eye
        self.forward = normalize(forward)
        let frame = view(.zero, self.forward, up).transpose
        let axis = frame.columns.0
        right = V3(axis.x, axis.y, axis.z)
        self.up = cross(right, self.forward)
        self.fov = fov
        self.aspect = aspect
        halfSize = SIMD2(aspect, 1) * tan(fov * .pi / 360)
    }

    public func matrix(near: Float, far: Float) -> Matrix {
        perspective(fov, aspect, near: near, far: far) * view(eye, forward, up)
    }

    public func ray(at ndc: SIMD2<Float>) -> ViewingRay {
        let offset = ndc * halfSize
        return ViewingRay(origin: eye, direction: forward + right * offset.x + up * offset.y)
    }

    public func project(_ world: V3) -> SIMD2<Float>? {
        let offset = world - eye
        let depth = dot(offset, forward)
        guard depth > 0.00001 else { return nil }
        return SIMD2(dot(offset, right), dot(offset, up)) / (halfSize * depth)
    }
}
