import Metal

extension MTLDevice {
    public func renderTarget(
        _ format: MTLPixelFormat, _ width: Int, _ height: Int, label: String, layers: Int = 1,
        transient: Bool = false, mipmaps: Bool = false
    ) throws -> MTLTexture {
        guard width > 0, height > 0, layers > 0 else { throw MetalFailure.allocation(label) }
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: mipmaps)
        spec.textureType = layers > 1 ? .type2DArray : .type2D
        spec.arrayLength = layers
        spec.storageMode = transient ? .memoryless : .private
        spec.usage = transient ? [.renderTarget] : [.renderTarget, .shaderRead]
        guard let texture = makeTexture(descriptor: spec) else { throw MetalFailure.allocation(label) }
        texture.label = label
        return texture
    }
}

extension MTLCommandBuffer {
    /// Nil clear color assumes the pass writes every color pixel. Depth clears to zero, the far end of a reversed range.
    /// `layer` draws into one slice of an array instead of all of them.
    /// `keeping` draws over what an earlier pass left in color and depth.
    /// `notes` are transient targets from color 2 on, zero at first, for what draws of this pass tell each other.
    public func render(
        _ label: String, color: MTLTexture? = nil, depth: MTLTexture? = nil, clear: MTLClearColor? = nil,
        secondary: MTLTexture? = nil, notes: [MTLTexture] = [], keeping: Bool = false, layer: Int? = nil,
        _ encode: (MTLRenderCommandEncoder) throws -> Void
    ) throws {
        let pass = MTLRenderPassDescriptor()
        pass.renderTargetArrayLength = layer == nil ? color?.arrayLength ?? depth?.arrayLength ?? 1 : 1
        if let color {
            pass.colorAttachments[0].texture = color
            pass.colorAttachments[0].slice = layer ?? 0
            pass.colorAttachments[0].loadAction = keeping ? .load : clear == nil ? .dontCare : .clear
            if let clear { pass.colorAttachments[0].clearColor = clear }
            pass.colorAttachments[0].storeAction = color.storageMode == .memoryless ? .dontCare : .store
        }
        if let secondary {
            pass.colorAttachments[1].texture = secondary
            pass.colorAttachments[1].loadAction = keeping ? .load : .dontCare
            pass.colorAttachments[1].storeAction = secondary.storageMode == .memoryless ? .dontCare : .store
        }
        for (index, note) in notes.enumerated() {
            pass.colorAttachments[2 + index].texture = note
            pass.colorAttachments[2 + index].loadAction = .clear
            pass.colorAttachments[2 + index].clearColor = MTLClearColor()
            pass.colorAttachments[2 + index].storeAction = .dontCare
        }
        if let depth {
            pass.depthAttachment.texture = depth
            pass.depthAttachment.slice = layer ?? 0
            pass.depthAttachment.loadAction = keeping ? .load : .clear
            pass.depthAttachment.clearDepth = 0
            pass.depthAttachment.storeAction = depth.storageMode == .memoryless ? .dontCare : .store
        }
        PassTimer.current?.watch(pass, label)
        guard let encoder = makeRenderCommandEncoder(descriptor: pass) else {
            throw MetalFailure.encoding(label)
        }
        encoder.label = label
        defer { encoder.endEncoding() }
        try encode(encoder)
    }
}
