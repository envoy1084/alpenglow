import EngineMetal
import Metal

/// Sunlight focused by the ripples and the wake around the eye. See Shaders/Caustics.metal.
final class CausticMap {
    /// Mirrors `causticCells` in Shaders/Caustics.h.
    private static let cells = 768
    /// Fragment slot at which every lit surface reads it.
    static let slot = 20
    private let bend, keep: MTLComputePipelineState
    private let light: MTLBuffer
    let map: MTLTexture

    init(_ device: MTLDevice, _ library: MTLLibrary) throws {
        bend = try library.kernel("bendSunlight")
        keep = try library.kernel("storeCaustics")
        map = try device.computeTarget(.rgba16Float, Self.cells, Self.cells, label: "Caustics", mipmaps: true)
        guard let buffer = device.makeBuffer(length: Self.cells * Self.cells * 12, options: .storageModePrivate)
        else { throw MetalFailure.allocation("caustic light") }
        light = buffer
    }

    func update(_ command: MTLCommandBuffer, _ frame: Frame, waves: [MTLTexture]) throws {
        try command.compute("Caustics") { encoder in
            encoder.set(frame, at: 0)
            encoder.setBuffer(light, offset: 0, index: 1)
            encoder.setTextures(waves)
            encoder.run(bend, over: map)
            encoder.setTexture(map, index: 0)
            encoder.run(keep, over: map)
        }
        try command.mipmaps(map)
    }
}
