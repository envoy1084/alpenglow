import CoreGraphics
import EngineMetal
import Foundation
import ImageIO
import Metal
import MetalKit

/// Reads baked maps from the bundle.
struct TextureLibrary {
    let device: MTLDevice
    private let loader: MTKTextureLoader

    init(_ device: MTLDevice) {
        self.device = device
        loader = MTKTextureLoader(device: device)
    }

    func load(_ url: URL, color: Bool) throws -> MTLTexture {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw BuildError.resource("\(url.lastPathComponent) is missing. Run make assets.")
        }
        let texture = try loader.newTexture(
            URL: url,
            options: [
                .SRGB: color, .generateMipmaps: url.pathExtension != "ktx",
                .allocateMipmaps: url.pathExtension != "ktx",
                .textureStorageMode: MTLStorageMode.private.rawValue,
                .textureUsage: MTLTextureUsage.shaderRead.rawValue,
            ])
        texture.label = url.lastPathComponent
        return texture
    }

    /// A tall strip of square layers becomes an array with a full mip chain.
    func layers(_ url: URL, color: Bool, queue: MTLCommandQueue) throws -> MTLTexture {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let bytes = image.dataProvider?.data as Data?
        else { throw BuildError.resource("\(url.lastPathComponent) is missing. Run make assets.") }
        let side = image.width
        let count = image.height / side
        let channels = image.bitsPerPixel / 8
        var texels = [UInt8](repeating: 255, count: side * image.height * 4)
        bytes.withUnsafeBytes { raw in
            for y in 0..<image.height {
                for x in 0..<side {
                    let from = y * image.bytesPerRow + x * channels
                    let to = (y * side + x) * 4
                    for c in 0..<min(4, channels) { texels[to + c] = raw[from + c] }
                }
            }
        }
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: color ? .rgba8Unorm_srgb : .rgba8Unorm, width: side, height: side, mipmapped: true)
        spec.textureType = .type2DArray
        spec.arrayLength = count
        spec.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: spec) else {
            throw MetalFailure.allocation(url.lastPathComponent)
        }
        texture.label = url.lastPathComponent
        for layer in 0..<count {
            texels.withUnsafeBytes {
                texture.replace(
                    region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: layer,
                    withBytes: $0.baseAddress! + layer * side * side * 4, bytesPerRow: side * 4,
                    bytesPerImage: side * side * 4)
            }
        }
        try mipmaps(texture, queue)
        return texture
    }

    func heights(_ grid: HeightGrid, float: Bool, queue: MTLCommandQueue) throws -> MTLTexture {
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: float ? .r32Float : .r16Unorm, width: grid.size, height: grid.size, mipmapped: true)
        spec.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: spec) else { throw MetalFailure.allocation("heights") }
        let region = MTLRegionMake2D(0, 0, grid.size, grid.size)
        if float {
            let metres = grid.samples.map { grid.low + Float($0) / 65535 * grid.range }
            texture.replace(region: region, mipmapLevel: 0, withBytes: metres, bytesPerRow: grid.size * 4)
        } else {
            texture.replace(region: region, mipmapLevel: 0, withBytes: grid.samples, bytesPerRow: grid.size * 2)
        }
        try mipmaps(texture, queue)
        return texture
    }

    private func mipmaps(_ texture: MTLTexture, _ queue: MTLCommandQueue) throws {
        guard let command = queue.makeCommandBuffer() else { throw MetalFailure.encoding("mipmaps") }
        try command.mipmaps(texture)
        command.commit()
    }
}
