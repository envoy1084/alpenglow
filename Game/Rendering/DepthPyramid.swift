import EngineMetal
import Metal

/// Farthest scene depth per square, starting at four pixels. Sky and out-of-view pixels never occlude.
final class DepthPyramid {
    private let first, reduce: MTLComputePipelineState
    /// What the last frame saw, which may have had another size.
    private(set) var map: MTLTexture
    private var maps = SizedPictures<MTLTexture>()

    init(_ library: MTLLibrary) throws {
        first = try library.kernel("depthSquares")
        reduce = try library.kernel("reduceDepth")
        // On a camera cut the culler skips the test, but Metal still requires a binding.
        map = try library.device.computeTarget(.r32Float, 1, 1, label: "No depth history")
    }

    /// Capture before water overwrites scene depth. The next frame uses its previous view to test bounds.
    func capture(_ command: MTLCommandBuffer, depth: MTLTexture) throws {
        let width = (depth.width + 3) / 4
        let height = (depth.height + 3) / 4
        try maps.select(width, height) {
            try depth.device.computeTarget(.r32Float, width, height, label: "Farthest depth", mipmaps: true)
        }
        if let next = maps.last { map = next }
        try command.compute("Depth pyramid") { encoder in
            encoder.setTextures([depth, map])
            encoder.run(first, over: map)
            for level in 1..<min(7, map.mipmapLevelCount) {
                encoder.memoryBarrier(scope: .textures)
                encoder.set(UInt32(level), at: 0)
                let size = MTLSize(width: max(1, width >> level), height: max(1, height >> level), depth: 1)
                encoder.run(reduce, over: map, size: size)
            }
        }
    }
}
