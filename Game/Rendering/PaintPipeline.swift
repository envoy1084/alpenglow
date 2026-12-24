import EngineMetal
import Metal

extension MTLLibrary {
    /// A pipeline of the scene for a shader that knows `cuts` in Shaders/Frame.h. Surfaces without holes ask for
    /// the copy that never leaves out a pixel, so that the GPU does not shade what they hide.
    func painted(_ vertex: String, _ fragment: String, cuts: Bool) throws -> MTLRenderPipelineState {
        let constants = MTLFunctionConstantValues()
        withUnsafePointer(to: cuts) { constants.setConstantValue($0, type: .bool, index: 8) }
        return try pipeline(vertex, fragment, constants: constants) {
            $0.colorAttachments[1].pixelFormat = .rg16Float
        }
    }
}
