import Metal

extension MTLDevice {
    public func computeTarget(
        _ format: MTLPixelFormat, _ width: Int, _ height: Int, depth: Int = 1, label: String, mipmaps: Bool = false
    ) throws -> MTLTexture {
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: width, height: height, mipmapped: mipmaps)
        if depth > 1 {
            spec.textureType = .type3D
            spec.depth = depth
        }
        spec.storageMode = .private
        spec.usage = [.shaderRead, .shaderWrite]
        guard let texture = makeTexture(descriptor: spec) else { throw MetalFailure.allocation(label) }
        texture.label = label
        return texture
    }
}

extension MTLLibrary {
    public func kernel(_ name: String, constants: MTLFunctionConstantValues? = nil) throws
        -> MTLComputePipelineState
    {
        guard let constants else { return try device.makeComputePipelineState(function: requiredFunction(name)) }
        return try device.makeComputePipelineState(function: makeFunction(name: name, constantValues: constants))
    }
}

extension MTLCommandBuffer {
    /// `concurrently` lets dispatches run side by side. The caller sets a barrier before one that needs what an earlier
    /// one wrote.
    public func compute(
        _ label: String, concurrently: Bool = false, _ encode: (MTLComputeCommandEncoder) throws -> Void
    ) throws {
        let pass = MTLComputePassDescriptor()
        pass.dispatchType = concurrently ? .concurrent : .serial
        PassTimer.current?.watch(pass, label)
        guard let encoder = makeComputeCommandEncoder(descriptor: pass) else { throw MetalFailure.encoding(label) }
        encoder.label = label
        defer { encoder.endEncoding() }
        try encode(encoder)
    }

    public func mipmaps(_ textures: MTLTexture...) throws {
        guard let encoder = makeBlitCommandEncoder() else { throw MetalFailure.encoding("mipmaps") }
        for texture in textures { encoder.generateMipmaps(for: texture) }
        encoder.endEncoding()
    }

    public func clear(_ buffer: MTLBuffer) throws {
        guard let encoder = makeBlitCommandEncoder() else { throw MetalFailure.encoding("clear") }
        encoder.fill(buffer: buffer, range: 0..<buffer.length, value: 0)
        encoder.endEncoding()
    }
}

extension MTLComputeCommandEncoder {
    /// Run once per texel of `target`, or of `size` when only part of it changes.
    public func run(_ kernel: MTLComputePipelineState, over target: MTLTexture, size: MTLSize? = nil) {
        setComputePipelineState(kernel)
        let width = kernel.threadExecutionWidth
        dispatchThreads(
            size ?? MTLSize(width: target.width, height: target.height, depth: target.depth),
            threadsPerThreadgroup: MTLSize(
                width: width, height: target.depth > 1 ? 1 : kernel.maxTotalThreadsPerThreadgroup / width, depth: 1
            ))
    }

    public func once(_ kernel: MTLComputePipelineState) {
        setComputePipelineState(kernel)
        let one = MTLSize(width: 1, height: 1, depth: 1)
        dispatchThreads(one, threadsPerThreadgroup: one)
    }

    public func setTextures(_ textures: [MTLTexture?]) {
        for (index, texture) in textures.enumerated() { setTexture(texture, index: index) }
    }

    public func set<Value: BitwiseCopyable>(_ value: Value, at index: Int) {
        withPadded(value) { setBytes($0, length: $1, index: index) }
    }
}

extension MTLRenderCommandEncoder {
    /// The same value for both stages.
    public func set<Value: BitwiseCopyable>(_ value: Value, at index: Int) {
        withPadded(value) {
            setVertexBytes($0, length: $1, index: index)
            setFragmentBytes($0, length: $1, index: index)
        }
    }

    public func setFragmentTextures(_ textures: [MTLTexture?]) {
        for (index, texture) in textures.enumerated() { setFragmentTexture(texture, index: index) }
    }

    public func setVertexTextures(_ textures: [MTLTexture?]) {
        for (index, texture) in textures.enumerated() { setVertexTexture(texture, index: index) }
    }
}

/// A shader's struct ends on its own alignment, where Swift's size stops at the last field. Two in a row are padded.
private func withPadded<Value: BitwiseCopyable>(_ value: Value, _ body: (UnsafeRawPointer, Int) -> Void) {
    withUnsafeBytes(of: (value, value)) { body($0.baseAddress!, MemoryLayout<Value>.stride) }
}
