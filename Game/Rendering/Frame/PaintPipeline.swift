import EngineMetal
import Metal

extension MTLLibrary {
    /// A pipeline of the scene for a shader that knows `cuts` in Shaders/Frame/Frame.h. Surfaces without holes ask for
    /// the copy that never leaves out a pixel, so that the GPU does not shade what they hide.
    func painted(_ vertex: String, _ fragment: String, cuts: Bool) throws -> MTLRenderPipelineState {
        let constants = MTLFunctionConstantValues()
        withUnsafePointer(to: cuts) { constants.setConstantValue($0, type: .bool, index: 8) }
        return try pipeline(vertex, fragment, constants: constants) {
            $0.colorAttachments.addSceneTargets()
        }
    }
}

extension MTLRenderPipelineColorAttachmentDescriptorArray {
    /// `GroundPlace` in Shaders/Land/Terrain.metal: kept in tile memory until the ground is painted.
    static let groundFormats: [MTLPixelFormat] = [.rgba32Float, .rg16Snorm]

    /// What every pipeline of the scene and of the mirror draws into, after the color.
    func addSceneTargets() {
        self[1].pixelFormat = .rg16Float
        for (index, format) in Self.groundFormats.enumerated() { self[2 + index].pixelFormat = format }
    }
}
