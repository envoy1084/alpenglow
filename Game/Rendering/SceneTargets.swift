import EngineCore
import EngineMetal
import Metal

/// The pictures the scene and the lake's mirror are drawn into, all for one size of the scene.
struct SceneTargets {
    let color, motion, depth, mirror, mirrorMotion, mirrorDepth: MTLTexture
    /// Notes on where the ground is, which last only for their pass.
    let ground, mirrorGround: [MTLTexture]

    init(_ device: MTLDevice, _ width: Int, _ height: Int, mirrorShare: Float) throws {
        color = try device.renderTarget(.rgba16Float, width, height, label: "Scene")
        motion = try device.renderTarget(.rg16Float, width, height, label: "Motion")
        depth = try device.renderTarget(.depth32Float, width, height, label: "Depth")
        let (wide, high) = (Int(Float(width) * mirrorShare), Int(Float(height) * mirrorShare))
        mirror = try device.renderTarget(.rgba16Float, wide, high, label: "Mirror", mipmaps: true)
        mirrorMotion = try device.renderTarget(
            .rg16Float, wide, high, label: "Mirror motion", transient: true)
        mirrorDepth = try device.renderTarget(.depth32Float, wide, high, label: "Mirror depth")
        func notes(_ width: Int, _ height: Int) throws -> [MTLTexture] {
            try MTLRenderPipelineColorAttachmentDescriptorArray.groundFormats.map {
                try device.renderTarget($0, width, height, label: "Ground place", transient: true)
            }
        }
        (ground, mirrorGround) = (try notes(width, height), try notes(wide, high))
    }
}

/// The lake's mirror as it was last drawn, and from where. It may be from a frame of another size.
struct MirrorPicture {
    let clip: Matrix
    let eye: V3
    let jitter: V4
    let color, depth: MTLTexture
}
