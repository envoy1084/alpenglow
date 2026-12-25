import EngineCore
import EngineMetal
import Metal
import MetalFX
import simd

/// Rebuilds the full picture from successive jittered frames with MetalFX. Every surface writes
/// its own motion. The rebuild costs more than the scene on a Retina panel, so it stops at
/// `GraphicsQuality.rebuiltWidth` and the film stage carries it to the panel with a bicubic step.
final class TemporalImage {
    private let device: MTLDevice
    private(set) var scaler: MTLFXTemporalScaler?
    private var phase = 0
    private var offset = SIMD2<Float>.zero
    private(set) var resolved: MTLTexture?

    init(_ device: MTLDevice) { self.device = device }

    // Halton points in bases 2 and 3 cover the pixel evenly at any prefix.
    private static func halton(_ index: Int, _ base: Int) -> Float {
        var i = index
        var fraction: Float = 1
        var value: Float = 0
        while i > 0 {
            fraction /= Float(base)
            value += fraction * Float(i % base)
            i /= base
        }
        return value
    }

    /// `largest` is the most that will be drawn for `output`. One scaler takes every size up to it, so its history
    /// lives on while the drawn share moves. True when a new one was needed and the history is gone.
    func prepare(largest: SIMD2<Int>, output: MTLTexture, rebuiltWidth: Int) throws -> Bool {
        let share = min(1, Float(max(rebuiltWidth, largest.x)) / Float(output.width))
        let full = SIMD2(
            max(largest.x, Int(Float(output.width) * share)), max(largest.y, Int(Float(output.height) * share)))
        if let scaler, scaler.inputWidth == largest.x, scaler.inputHeight == largest.y,
            scaler.outputWidth == full.x, scaler.outputHeight == full.y
        {
            return false
        }
        let spec = MTLFXTemporalScalerDescriptor()
        spec.colorTextureFormat = .rgba16Float
        spec.depthTextureFormat = .depth32Float
        spec.motionTextureFormat = .rg16Float
        spec.outputTextureFormat = .rgba16Float
        spec.inputWidth = largest.x
        spec.inputHeight = largest.y
        spec.outputWidth = full.x
        spec.outputHeight = full.y
        spec.isInputContentPropertiesEnabled = true
        spec.inputContentMinScale = MTLFXTemporalScalerDescriptor.supportedInputContentMinScale(device: device)
        spec.inputContentMaxScale = MTLFXTemporalScalerDescriptor.supportedInputContentMaxScale(device: device)
        spec.isAutoExposureEnabled = true
        spec.isReactiveMaskTextureEnabled = true
        spec.reactiveMaskTextureFormat = .r8Unorm
        guard let made = spec.makeTemporalScaler(device: device) else {
            throw MetalFailure.allocation("temporal upscaler \(largest.x)x\(largest.y)")
        }
        made.isDepthReversed = true
        scaler = made
        let target = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: full.x, height: full.y, mipmapped: false)
        target.storageMode = .private
        target.usage = [.renderTarget, .shaderRead, .shaderWrite]
        guard let texture = device.makeTexture(descriptor: target) else {
            throw MetalFailure.allocation("resolved image")
        }
        texture.label = "Resolved image"
        resolved = texture
        return true
    }

    /// Offset for this frame in clip space.
    func jitter(width: Int, height: Int) -> SIMD2<Float> {
        let ratio = Float(resolved?.width ?? width) / Float(width)
        // Each rebuilt pixel needs about eight samples from the smaller grid.
        phase = (phase + 1) % max(8, Int(8 * ratio * ratio))
        offset = SIMD2(Self.halton(phase + 1, 2) - 0.5, Self.halton(phase + 1, 3) - 0.5)
        return SIMD2(2 * offset.x / Float(width), -2 * offset.y / Float(height))
    }

    func resolve(
        _ command: MTLCommandBuffer, color: MTLTexture, depth: MTLTexture, motion: MTLTexture,
        restless: MTLTexture?,
        fresh: Bool
    ) {
        guard let scaler, let resolved else { return }
        scaler.colorTexture = color
        scaler.depthTexture = depth
        scaler.motionTexture = motion
        scaler.reactiveMaskTexture = restless
        scaler.outputTexture = resolved
        scaler.inputContentWidth = color.width
        scaler.inputContentHeight = color.height
        scaler.motionVectorScaleX = Float(color.width)
        scaler.motionVectorScaleY = Float(color.height)
        scaler.jitterOffsetX = offset.x
        scaler.jitterOffsetY = offset.y
        scaler.reset = fresh
        PassTimer.current?.bridge("Rebuild")
        scaler.encode(commandBuffer: command)
    }
}
