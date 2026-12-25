import EngineCore
import EngineMetal
import Foundation
import Metal
import simd

/// Metres to the kayak's shell on a small grid. The lake uses it to end at the boat, to show the hull under water and
/// to mirror it. Baked by Art/Models/hull_field.py.
struct HullField {
    static let slot = 17

    /// Mirrors `HullField` in Shaders/Water/HullField.h.
    struct Look {
        var low, span: V4
        var paint = V4.zero
        var ends = V4.zero
    }

    let grid: MTLTexture
    private(set) var look: Look

    init(_ device: MTLDevice, _ url: URL) throws {
        let data = try Data(contentsOf: url)
        let header = 36
        let count: SIMD3<Int32>
        let low, high: V3
        (count, low, high) = data.withUnsafeBytes { raw in
            func three<T>(_ at: Int, _: T.Type) -> SIMD3<T> {
                SIMD3((0..<3).map { raw.loadUnaligned(fromByteOffset: at + $0 * 4, as: T.self) })
            }
            return (three(0, Int32.self), three(12, Float.self), three(24, Float.self))
        }
        let (wide, tall, long) = (Int(count.x), Int(count.y), Int(count.z))
        guard data.count == header + wide * tall * long * 2 else {
            throw BuildError.resource("\(url.lastPathComponent) is damaged. Run make assets.")
        }
        let spec = MTLTextureDescriptor()
        spec.textureType = .type3D
        spec.pixelFormat = .r16Float
        (spec.width, spec.height, spec.depth) = (wide, tall, long)
        spec.usage = .shaderRead
        guard let grid = device.makeTexture(descriptor: spec) else { throw MetalFailure.allocation("Hull field") }
        grid.label = "Hull field"
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            grid.replace(
                region: MTLRegionMake3D(0, 0, 0, wide, tall, long), mipmapLevel: 0, slice: 0,
                withBytes: base + header, bytesPerRow: wide * 2, bytesPerImage: wide * tall * 2)
        }
        self.grid = grid
        look = Look(low: V4(low, 0), span: V4(high - low, 0))
    }

    mutating func wear(_ outfit: Outfit) {
        look.paint = V4(outfit.hull.linear, 0)
        look.ends = V4(outfit.accent.linear, outfit.pattern == .bow ? 1 : 0)
    }
}
