import CoreGraphics
import EngineCore
import EngineMetal
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

/// Draws stills and measures frames without a window:
/// Alpenglow --capture out.png [--eye x,y,z] [--look x,y,z] [--fov 48] [--hour 17.4] [--size 3024x1964] [--frames 60]
enum Capture {
    private static func value(_ name: String) -> String? {
        let all = CommandLine.arguments
        guard let index = all.firstIndex(of: "--" + name), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    private static func vector(_ name: String) -> V3? {
        guard let parts = value(name)?.split(separator: ",").compactMap({ Float($0) }), parts.count == 3 else {
            return nil
        }
        return V3(parts[0], parts[1], parts[2])
    }

    static func runIfAsked(resources: URL) throws -> Bool {
        guard let path = value("capture") else { return false }
        guard let device = MTLCreateSystemDefaultDevice() else { throw BuildError.resource("No Metal GPU.") }
        let size = (value("size") ?? "3024x1964").split(separator: "x").compactMap { Int($0) }
        let lake = try LakeSurvey(assets: resources.appendingPathComponent("Assets"))
        let scene = Scene(lake)
        if let hour = value("hour").flatMap(Float.init) { scene.weather.hour = hour }
        if let wind = value("wind").flatMap(Float.init) { scene.weather.windSpeed = wind }
        if let clouds = value("clouds").flatMap(Float.init) { scene.weather.clouds = clouds }
        if let haze = value("haze").flatMap(Float.init) { scene.weather.haze = haze }
        if let eye = vector("eye") { scene.eye.position = eye }
        if let look = vector("look") { scene.eye.forward = look }
        if let fov = value("fov").flatMap(Float.init) { scene.eye.fov = fov }
        let renderer = try Renderer(
            device, resources: resources, lake: lake, output: .bgra8Unorm, scale: value("scale").flatMap(Float.init) ?? 0.5)
        let spec = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: size[0], height: size[1], mipmapped: false)
        spec.usage = [.renderTarget, .shaderRead]
        guard let output = device.makeTexture(descriptor: spec) else { throw MetalFailure.allocation("capture") }
        var times: [Double] = []
        let count = value("frames").flatMap(Int.init) ?? 48
        for index in 0..<count {
            scene.update(1.0 / 60)
            let command = try renderer.draw(scene, dt: 1.0 / 60, output: output, whole: index == 0)
            command.waitUntilCompleted()
            if let error = command.error { throw error }
            if index >= 8 { times.append((command.gpuEndTime - command.gpuStartTime) * 1000) }
        }
        times.sort()
        if !times.isEmpty {
            print(
                String(
                    format: "GPU ms at %dx%d: median %.2f, 95th percentile %.2f", size[0], size[1],
                    times[times.count / 2], times[min(times.count - 1, times.count * 95 / 100)]))
        }
        try write(output, to: URL(fileURLWithPath: path))
        return true
    }

    private static func write(_ texture: MTLTexture, to url: URL) throws {
        let row = texture.width * 4
        var pixels = [UInt8](repeating: 0, count: row * texture.height)
        texture.getBytes(
            &pixels, bytesPerRow: row, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
            let image = CGImage(
                width: texture.width, height: texture.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent),
            let sink = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw BuildError.resource("Could not write \(url.path).") }
        CGImageDestinationAddImage(sink, image, nil)
        guard CGImageDestinationFinalize(sink) else { throw BuildError.resource("Could not write \(url.path).") }
    }
}
