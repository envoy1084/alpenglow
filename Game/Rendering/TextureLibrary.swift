import CoreGraphics
import EngineMetal
import Foundation
import ImageIO
import Metal
import MetalKit

/// Reads baked maps from the bundle.
struct TextureLibrary {
    /// Halvings of every map before it is kept, from the settings. Set once, before anything is loaded.
    nonisolated(unsafe) static var halvings = 0
    /// Maps are not made smaller than this.
    private static let least = 128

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
        return try halved(texture)
    }

    /// The same map without its finest levels, so that they take no memory.
    private func halved(_ texture: MTLTexture) throws -> MTLTexture {
        var skip = min(Self.halvings, texture.mipmapLevelCount - 1)
        while skip > 0, min(texture.width, texture.height) >> skip < Self.least { skip -= 1 }
        guard skip > 0, texture.textureType == .type2D else { return texture }
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: texture.pixelFormat, width: texture.width >> skip, height: texture.height >> skip,
            mipmapped: true)
        spec.mipmapLevelCount = texture.mipmapLevelCount - skip
        spec.usage = .shaderRead
        spec.storageMode = .private
        guard let small = device.makeTexture(descriptor: spec) else { throw MetalFailure.allocation("small map") }
        guard let command = device.makeCommandQueue()?.makeCommandBuffer(),
            let encoder = command.makeBlitCommandEncoder()
        else { throw MetalFailure.encoding("small map") }
        encoder.copy(
            from: texture, sourceSlice: 0, sourceLevel: skip, to: small, destinationSlice: 0,
            destinationLevel: 0, sliceCount: 1, levelCount: spec.mipmapLevelCount)
        encoder.endEncoding()
        command.commit()
        // Another queue draws with it, and queues do not wait for each other.
        command.waitUntilCompleted()
        small.label = texture.label
        return small
    }

    /// Files `<name>.0.ktx`, `<name>.1.ktx` and so on become the layers of one array.
    func layers(_ name: URL, color: Bool, queue: MTLCommandQueue) throws -> MTLTexture {
        var layers: [MTLTexture] = []
        while true {
            let file = name.appendingPathExtension("\(layers.count).ktx")
            guard layers.isEmpty || FileManager.default.fileExists(atPath: file.path) else { break }
            layers.append(try load(file, color: color))
        }
        let first = layers[0]
        let spec = MTLTextureDescriptor()
        spec.textureType = .type2DArray
        spec.pixelFormat = first.pixelFormat
        spec.width = first.width
        spec.height = first.height
        spec.mipmapLevelCount = first.mipmapLevelCount
        spec.arrayLength = layers.count
        spec.usage = .shaderRead
        spec.storageMode = .private
        guard let texture = device.makeTexture(descriptor: spec) else {
            throw MetalFailure.allocation(name.lastPathComponent)
        }
        texture.label = name.lastPathComponent
        guard let command = queue.makeCommandBuffer(), let encoder = command.makeBlitCommandEncoder() else {
            throw MetalFailure.encoding(name.lastPathComponent)
        }
        for (index, layer) in layers.enumerated() {
            encoder.copy(
                from: layer, sourceSlice: 0, sourceLevel: 0, to: texture, destinationSlice: index,
                destinationLevel: 0, sliceCount: 1, levelCount: first.mipmapLevelCount)
        }
        encoder.endEncoding()
        command.commit()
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
