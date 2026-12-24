import EngineCore
import EngineMetal
import Metal
import MetalFX
import simd

/// Makes the picture halfway between two drawn frames.
protocol PictureInterpolating: AnyObject {
    /// `picture` is this frame before the film stage and `scaler` has just rebuilt it, so it still holds the depth
    /// and motion. `isCut` says that the frame before shows something else.
    func middle(
        _ command: MTLCommandBuffer, of picture: MTLTexture, _ scaler: any MTLFXTemporalScaler, eye: Eye,
        passed: Float, isCut: Bool
    ) throws -> MTLTexture
}

/// Lets the display show twice as many pictures as the scene is drawn.
@available(macOS 26, *)
final class MotionSmoother: PictureInterpolating {
    private var maker: (any MTLFXFrameInterpolator)?
    private weak var linked: (any MTLFXTemporalScaler)?
    private var before, middle: MTLTexture?
    private let mend: MTLComputePipelineState

    init(_ library: MTLLibrary) throws { mend = try library.kernel("mendBorders") }

    static func isSupported(_ device: MTLDevice) -> Bool {
        MTLFXFrameInterpolatorDescriptor.supportsDevice(device)
    }

    private func prepare(_ scaler: any MTLFXTemporalScaler, _ picture: MTLTexture) throws {
        let kind = MTLFXFrameInterpolatorDescriptor()
        kind.colorTextureFormat = picture.pixelFormat
        kind.outputTextureFormat = picture.pixelFormat
        kind.depthTextureFormat = scaler.depthTextureFormat
        kind.motionTextureFormat = scaler.motionTextureFormat
        kind.inputWidth = scaler.inputWidth
        kind.inputHeight = scaler.inputHeight
        kind.outputWidth = picture.width
        kind.outputHeight = picture.height
        // Linked, it reuses the scaler's motion. That only works at the scaler's own size: at any other it ignores
        // motion without an error, and things in the picture tear.
        if picture.width == scaler.outputWidth, picture.height == scaler.outputHeight { kind.scaler = scaler }
        guard let made = kind.makeFrameInterpolator(device: picture.device) else {
            throw MetalFailure.allocation("frame interpolator")
        }
        made.motionVectorScaleX = scaler.motionVectorScaleX
        made.motionVectorScaleY = scaler.motionVectorScaleY
        made.isDepthReversed = true
        made.nearPlane = Lens.near
        // The projection has no far plane. This is beyond the farthest summit.
        made.farPlane = 200_000
        let device = picture.device
        before = try device.computeTarget(
            picture.pixelFormat, picture.width, picture.height, label: "Frame before")
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: picture.pixelFormat, width: picture.width, height: picture.height, mipmapped: false)
        spec.storageMode = .private
        // Rain is drawn onto it.
        spec.usage = [.shaderRead, .shaderWrite, .renderTarget]
        middle = device.makeTexture(descriptor: spec)
        middle?.label = "Middle frame"
        (maker, linked) = (made, scaler)
    }

    func middle(
        _ command: MTLCommandBuffer, of picture: MTLTexture, _ scaler: any MTLFXTemporalScaler, eye: Eye,
        passed: Float, isCut: Bool
    ) throws -> MTLTexture {
        let isNew = linked !== scaler || before?.width != picture.width
        if isNew { try prepare(scaler, picture) }
        guard let maker, let before, let middle else { throw MetalFailure.encoding("frame interpolator") }
        let aspect = Float(picture.width) / Float(picture.height)
        maker.colorTexture = picture
        maker.prevColorTexture = before
        maker.depthTexture = scaler.depthTexture
        maker.motionTexture = scaler.motionTexture
        maker.outputTexture = middle
        maker.jitterOffsetX = scaler.jitterOffsetX
        maker.jitterOffsetY = scaler.jitterOffsetY
        maker.deltaTime = passed
        maker.fieldOfView = eye.fov
        maker.aspectRatio = aspect
        if #available(macOS 27, *) {
            maker.worldToViewMatrix = view(eye.position, eye.forward, eye.up)
            maker.viewToClipMatrix = Lens.projection(fov: eye.fov, aspect: aspect)
        }
        maker.shouldResetHistory = isNew || isCut
        maker.encode(commandBuffer: command)
        if !maker.shouldResetHistory {
            try command.compute("Mend borders") { encoder in
                encoder.setTextures([picture, before, scaler.motionTexture, scaler.depthTexture, middle])
                encoder.run(
                    mend, over: middle, size: MTLSize(width: middle.width / 2, height: middle.height / 2, depth: 1)
                )
            }
        }
        guard let blit = command.makeBlitCommandEncoder() else { throw MetalFailure.encoding("frame before") }
        blit.copy(from: picture, to: before)
        blit.endEncoding()
        return middle
    }
}
