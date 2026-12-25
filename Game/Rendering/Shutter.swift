import EngineMetal
import Metal

/// A stroke can reach past the outline of the hand. Keep the fastest motion within reach of each pixel.
final class Shutter {
    private let maximum, spread: MTLComputePipelineState
    private var fields = SizedPictures<(tiles: MTLTexture, nearby: MTLTexture)>()

    init(_ library: MTLLibrary) throws {
        maximum = try library.kernel("tileTravel")
        spread = try library.kernel("nearbyTravel")
    }

    func travel(_ command: MTLCommandBuffer, _ frame: Frame, motion: MTLTexture) throws -> MTLTexture {
        let width = (motion.width + 15) / 16
        let height = (motion.height + 15) / 16
        try fields.select(width, height) {
            let tiles = try motion.device.computeTarget(.rg16Float, width, height, label: "Tile motion")
            let nearby = try motion.device.computeTarget(.rg16Float, width, height, label: "Nearby motion")
            return (tiles, nearby)
        }
        guard let field = fields.last else { throw MetalFailure.allocation("motion tiles") }
        try command.compute("Shutter") { encoder in
            encoder.set(frame, at: 0)
            encoder.setTextures([motion, field.tiles])
            encoder.setComputePipelineState(maximum)
            encoder.dispatchThreadgroups(
                MTLSize(width: width, height: height, depth: 1),
                threadsPerThreadgroup: MTLSize(width: maximum.threadExecutionWidth, height: 1, depth: 1))
            encoder.setTextures([field.tiles, field.nearby])
            encoder.run(spread, over: field.nearby)
        }
        return field.nearby
    }
}
