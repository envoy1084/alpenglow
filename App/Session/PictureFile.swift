import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

/// Turns a finished frame into an image and writes it as PNG, or as JPEG where the name asks for it.
enum PictureFile {
    /// Reads the texture back. The GPU must be done with it.
    static func image(_ texture: MTLTexture) throws -> CGImage {
        let row = texture.width * 4
        var pixels = [UInt8](repeating: 0, count: row * texture.height)
        texture.getBytes(
            &pixels, bytesPerRow: row, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let provider = CGDataProvider(data: Data(pixels) as CFData),
            let image = CGImage(
                width: texture.width, height: texture.height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: row, space: space, bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw BuildError.resource("Could not read the picture back.") }
        return image
    }

    static func write(_ image: CGImage, to url: URL) throws {
        let kind: UTType = url.pathExtension == "jpg" ? .jpeg : .png
        guard let sink = CGImageDestinationCreateWithURL(url as CFURL, kind.identifier as CFString, 1, nil)
        else { throw BuildError.resource("Could not write \(url.path).") }
        let fine = [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary
        CGImageDestinationAddImage(sink, image, fine)
        guard CGImageDestinationFinalize(sink) else { throw BuildError.resource("Could not write \(url.path).") }
    }

    /// A new file in Pictures/Alpenglow, named by the time it was taken.
    static func next(in folder: URL = URL.picturesDirectory.appendingPathComponent("Alpenglow")) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss.SSS"
        return folder.appendingPathComponent("Alpenglow \(clock.string(from: Date())).png")
    }
}
