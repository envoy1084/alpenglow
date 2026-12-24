import Metal

extension MTLLibrary {
    public func requiredFunction(_ name: String) throws -> MTLFunction {
        guard let shader = makeFunction(name: name) else { throw MetalFailure.missingFunction(name) }
        return shader
    }

    /// Pass nil for the fragment stage when writing only depth. `constants` go to the fragment function.
    public func pipeline(
        _ vertex: String, _ fragment: String?, color: MTLPixelFormat = .rgba16Float,
        depth: MTLPixelFormat = .depth32Float, constants: MTLFunctionConstantValues? = nil,
        configure: (MTLRenderPipelineDescriptor) -> Void = { _ in }
    ) throws -> MTLRenderPipelineState {
        let spec = MTLRenderPipelineDescriptor()
        spec.label = fragment ?? vertex
        spec.vertexFunction = try requiredFunction(vertex)
        if let fragment {
            spec.fragmentFunction =
                try constants.map { try makeFunction(name: fragment, constantValues: $0) }
                ?? requiredFunction(fragment)
            spec.colorAttachments[0].pixelFormat = color
        }
        spec.depthAttachmentPixelFormat = depth
        configure(spec)
        return try device.makeRenderPipelineState(descriptor: spec)
    }
}

extension MTLDevice {
    public func depthTest(_ comparison: MTLCompareFunction = .greaterEqual, write: Bool) throws
        -> MTLDepthStencilState
    {
        let spec = MTLDepthStencilDescriptor()
        spec.depthCompareFunction = comparison
        spec.isDepthWriteEnabled = write
        guard let state = makeDepthStencilState(descriptor: spec) else {
            throw MetalFailure.allocation("depth stencil state")
        }
        return state
    }
}
