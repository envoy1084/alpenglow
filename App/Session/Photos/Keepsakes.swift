import CoreGraphics
import EngineCore
import Foundation
import simd

/// Pictures the game takes by itself on a trip. The best three go into the journal.
struct Keepsakes {
    struct Picture {
        let name: String
        let worth: Float
        let time: Float
    }

    private static let most = 12
    private static let kept = 3
    /// Seconds between two of them, and after which one is taken anyway.
    private static let pause: Float = 50
    private static let patience: Float = 300

    var taken: [Picture] = []
    private var asked = 0
    private var last: Float = -.infinity
    /// Something happened. The name on the screen and the turn of the head may pass first.
    private var due: Float?
    private var wasLow = false

    init() {}

    /// A place, a lantern or the first low sun is worth a picture a moment later.
    mutating func note(_ time: Float) { due = due ?? time + 5 }

    /// Whether this is the moment.
    mutating func wants(_ time: Float, sun: Float, calm: Bool) -> Bool {
        let isLow = sun > 0 && sun < 0.12
        if isLow, !wasLow { note(time) }
        wasLow = isLow
        let isFirst = asked == 0 && time > 35
        guard calm, asked < Self.most, time - last > Self.pause,
            isFirst || due.map({ time > $0 }) == true || (asked > 0 && time - last > Self.patience)
        else { return false }
        asked += 1
        last = time
        due = nil
        return true
    }

    /// The best ones, the best first, and the rest to throw away. Two of the same minute are one picture.
    func choice() -> (kept: [String], rest: [String]) {
        var best: [Picture] = []
        for picture in taken.sorted(by: { $0.worth > $1.worth }) where best.count < Self.kept {
            if best.allSatisfy({ abs($0.time - picture.time) > Self.pause * 0.8 }) { best.append(picture) }
        }
        let names = best.map(\.name)
        return (names, taken.map(\.name).filter { !names.contains($0) })
    }

    /// Light against dark and strong colours make a print one looks at. Fog and a dark lake do not.
    static func worth(_ image: CGImage) -> Float {
        let (width, height) = (48, 32)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard
            let paper = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return 0 }
        paper.interpolationQuality = .medium
        paper.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var (sum, squares, colour) = (Float(0), Float(0), Float(0))
        for at in stride(from: 0, to: pixels.count, by: 4) {
            let c = V3(Float(pixels[at]), Float(pixels[at + 1]), Float(pixels[at + 2])) / 255
            let light = dot(c, V3(0.3, 0.6, 0.1))
            sum += light
            squares += light * light
            colour += c.max() - c.min()
        }
        let count = Float(width * height)
        let mean = sum / count
        let spread = max(0, squares / count - mean * mean).squareRoot()
        return spread * 2 + colour / count - abs(mean - 0.45) * 0.8
    }
}
