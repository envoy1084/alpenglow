import EngineMetal
import Foundation
import Metal

/// What the woods by the shore leave of the sky, by place and direction. Baked by Art/Light/woodlight.py and read by
/// Shaders/Forest/Woodlight.h.
final class WoodLight {
    /// Slots at which every surface that may stand under trees reads it.
    static let slots = 24..<27
    private let textures: [MTLTexture]

    init(_ device: MTLDevice, assets: URL) throws {
        let data = try Data(contentsOf: assets.appendingPathComponent("Light/Wood.bin"))
        guard data.prefix(4) == Data("AWDL".utf8) else {
            throw BuildError.resource("Wood.bin is not a light file. Run make woodlight.")
        }
        let head = (0..<5).map { index in
            Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4 + index * 4, as: UInt32.self) })
        }
        let (tiles, wide, high, layers) = (head[0], head[1] * head[3], head[2] * head[3], head[4])
        guard data.count == 24 + tiles * tiles * 2 + wide * high * 4 * (1 + layers) else {
            throw BuildError.resource("Wood.bin is not whole. Run make woodlight.")
        }
        var start = 24
        func read(
            _ format: MTLPixelFormat, _ width: Int, _ height: Int, _ depth: Int, bytes: Int, _ label: String
        ) throws -> MTLTexture {
            let form = MTLTextureDescriptor()
            form.textureType = depth > 1 ? .type3D : .type2D
            form.pixelFormat = format
            (form.width, form.height, form.depth) = (width, height, depth)
            form.usage = .shaderRead
            guard let texture = device.makeTexture(descriptor: form) else { throw MetalFailure.allocation(label) }
            texture.label = label
            data.withUnsafeBytes {
                texture.replace(
                    region: MTLRegionMake3D(0, 0, 0, width, height, depth), mipmapLevel: 0, slice: 0,
                    withBytes: $0.baseAddress! + start, bytesPerRow: width * bytes,
                    bytesPerImage: width * height * bytes)
            }
            start += width * height * depth * bytes
            return texture
        }
        textures = [
            try read(.r16Uint, tiles, tiles, 1, bytes: 2, "Woodlight tiles"),
            try read(.rg16Float, wide, high, 1, bytes: 4, "Woodlight floor"),
            try read(.rgba8Unorm, wide, high, layers, bytes: 4, "Woodlight"),
        ]
    }

    func bind(_ encoder: MTLRenderCommandEncoder) {
        encoder.setFragmentTextures(textures, range: Self.slots)
        encoder.setVertexTextures(textures, range: Self.slots)
    }
}
