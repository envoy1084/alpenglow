import EngineMetal
import Metal
import simd

/// Pictures of each kind of tree from all around, drawn from the finest mesh when the game starts.
struct TreePictures {
    /// Mirror `turns` and `tilts` in Shaders/Forest/Forest.h.
    private static let turns = 16
    private static let tilts = 4
    private static let tile = SIMD2(160, 320)
    /// Drawn this much larger, then averaged down, so that cut-outs become smooth coverage.
    private static let finer = 2
    private static let levels = 4

    let colors, reliefs, views: MTLTexture

    init(
        _ device: MTLDevice, _ library: MTLLibrary, meshes: TreeMeshes, leaves: MTLTexture, surfaces: MTLTexture,
        cover: [Float],
        queue: MTLCommandQueue
    ) throws {
        let width = Self.turns * Self.tile.x
        // The two elevated rows share one strip. The lake is below most crowns.
        let height = (Self.tilts - 1) * Self.tile.y
        func map(_ format: MTLPixelFormat, _ label: String, fine: Bool) throws -> MTLTexture {
            let scale = fine ? Self.finer : 1
            let spec = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width * scale, height: height * scale, mipmapped: true)
            spec.mipmapLevelCount = fine ? Self.levels + Self.finer.trailingZeroBitCount : Self.levels
            spec.textureType = fine ? .type2D : .type2DArray
            spec.arrayLength = fine ? 1 : Forest.photographed.count
            spec.usage = fine ? [.renderTarget, .shaderRead] : .shaderRead
            spec.storageMode = .private
            // The atlas competes with the landscape for unified memory.
            if !fine, device.supportsFamily(.apple8) { spec.compressionType = .lossy }
            guard let texture = device.makeTexture(descriptor: spec) else { throw MetalFailure.allocation(label) }
            texture.label = label
            return texture
        }
        colors = try map(.rgba8Unorm_srgb, "Tree pictures", fine: false)
        reliefs = try map(.rgba8Unorm, "Tree picture relief", fine: false)
        let color = try map(.rgba8Unorm_srgb, "Tree picture, large", fine: true)
        let relief = try map(.rgba8Unorm, "Tree picture relief, large", fine: true)
        views = try map(.rgba8Unorm, "Tree picture openness", fine: false)
        let view = try map(.rgba8Unorm, "Tree picture openness, large", fine: true)
        let depth = try device.renderTarget(
            .depth32Float, color.width, color.height, label: "Tree picture depth", transient: true)
        let paint = try library.pipeline("sit", "paintSitter", color: .rgba8Unorm_srgb) {
            $0.colorAttachments[1].pixelFormat = .rgba8Unorm
            $0.colorAttachments[2].pixelFormat = .rgba8Unorm
        }
        let test = try device.depthTest(write: true)
        for (slice, index) in Forest.photographed.enumerated() {
            guard let command = queue.makeCommandBuffer() else { throw MetalFailure.encoding("tree pictures") }
            // Zero coverage contributes no pigment, normal, thickness or light to a mip.
            let mean = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            let pass = MTLRenderPassDescriptor()
            let empty = MTLClearColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 0.5)
            let shut = MTLClearColor(red: 0.5, green: 0.5, blue: 0, alpha: 0)
            for (slot, texture, clear) in [(0, color, mean), (1, relief, empty), (2, view, shut)] {
                pass.colorAttachments[slot].texture = texture
                pass.colorAttachments[slot].loadAction = .clear
                pass.colorAttachments[slot].clearColor = clear
                pass.colorAttachments[slot].storeAction = .store
            }
            pass.depthAttachment.texture = depth
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.clearDepth = 0
            pass.depthAttachment.storeAction = .dontCare
            guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
                throw MetalFailure.encoding("tree pictures")
            }
            encoder.setRenderPipelineState(paint)
            encoder.setDepthStencilState(test)
            encoder.setCullMode(.none)
            encoder.setVertexBuffer(meshes.vertices, offset: 0, index: 1)
            encoder.set(meshes.kinds[index], at: 2)
            encoder.setFragmentTextures([leaves, surfaces])
            cover.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
            let part = meshes.part(index, 0)
            let side = SIMD2<Double>(Self.tile &* Self.finer)
            for tilt in 0..<Self.tilts {
                let count = tilt < 2 ? Self.turns : Self.turns / 2
                for turn in 0..<count {
                    let column = tilt == 3 ? count + turn : turn
                    encoder.setViewport(
                        MTLViewport(
                            originX: Double(column) * side.x, originY: Double(min(tilt, 2)) * side.y,
                            width: side.x,
                            height: side.y, znear: 0, zfar: 1))
                    encoder.set(SIMD2<Int32>(Int32(turn), Int32(tilt)), at: 3)
                    encoder.drawIndexedPrimitives(
                        type: .triangle, indexCount: part.indices, indexType: .uint32,
                        indexBuffer: meshes.indices, indexBufferOffset: part.first * 4, instanceCount: 1,
                        baseVertex: part.base, baseInstance: 0)
                }
            }
            encoder.endEncoding()
            try command.mipmaps(color, relief, view)
            guard let copy = command.makeBlitCommandEncoder() else { throw MetalFailure.encoding("tree pictures") }
            for (from, to) in [(color, colors), (relief, reliefs), (view, views)] {
                copy.copy(
                    from: from, sourceSlice: 0, sourceLevel: Self.finer.trailingZeroBitCount, to: to,
                    destinationSlice: slice, destinationLevel: 0, sliceCount: 1, levelCount: Self.levels)
            }
            copy.endEncoding()
            command.commit()
            // One at a time: the large maps are shared.
            command.waitUntilCompleted()
            if let error = command.error { throw error }
        }
    }
}
