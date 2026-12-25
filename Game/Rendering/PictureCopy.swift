import EngineMetal
import Metal
import MetalPerformanceShaders
import simd

/// Takes a smaller copy of one finished frame while the game goes on.
final class PictureCopy {
    static let width = 1600

    private let shrink: MPSImageBilinearScale
    let texture: MTLTexture
    private let taken: (MTLTexture) -> Void

    /// `taken` runs on a thread of Metal once the copy is there.
    init(_ device: MTLDevice, of size: SIMD2<Int>, taken: @escaping (MTLTexture) -> Void) throws {
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: Self.width, height: max(2, Self.width * size.y / size.x),
            mipmapped: false)
        spec.usage = [.shaderRead, .shaderWrite]
        spec.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: spec) else {
            throw MetalFailure.allocation("picture of the day")
        }
        shrink = MPSImageBilinearScale(device: device)
        self.texture = texture
        self.taken = taken
    }

    func encode(_ command: MTLCommandBuffer, from picture: MTLTexture) {
        shrink.encode(commandBuffer: command, sourceTexture: picture, destinationTexture: texture)
        command.addCompletedHandler { [taken, texture] buffer in
            if buffer.error == nil { taken(texture) }
        }
    }
}
